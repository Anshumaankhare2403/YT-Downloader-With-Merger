/**
 * backend/services/ytDlpService.js
 * Invokes yt-dlp binary with safe argument arrays, progress capture,
 * parallel fragment downloads (-N 5), and single-pass stream merging.
 */

import { spawn } from 'child_process';
import path from 'path';
import { getBinaryPaths } from '../utils/fileManager.js';
import { processManager } from '../utils/processManager.js';
import { FormatService } from './formatService.js';
import { metadataCache } from './metadataCache.js';

const PROGRESS_PREFIX = 'YTDLP_PROGRESS:';
const POSTPROCESS_PREFIX = 'YTDLP_POSTPROCESS:';
const PROGRESS_TEMPLATE = `download:${PROGRESS_PREFIX}{"status":%(progress.status)j,"downloaded_bytes":%(progress.downloaded_bytes)j,"total_bytes":%(progress.total_bytes)j,"total_bytes_estimate":%(progress.total_bytes_estimate)j,"speed":%(progress.speed)j,"eta":%(progress.eta)j,"format_id":%(info.format_id)j}`;
const POSTPROCESS_TEMPLATE = `postprocess:${POSTPROCESS_PREFIX}{"status":%(progress.status)j,"postprocessor":%(progress.postprocessor)j}`;

export class YtDlpService {
  /**
   * Parses a single stdout line emitted by yt-dlp's --progress-template.
   * Sanitizes unquoted `NA` literals produced by yt-dlp when fields are missing.
   */
  static parseProgressLine(line) {
    if (!line) return null;

    if (line.startsWith(PROGRESS_PREFIX)) {
      try {
        const jsonStr = line
          .slice(PROGRESS_PREFIX.length)
          .trim()
          .replace(/:\s*NA\b/g, ':null');
        const p = JSON.parse(jsonStr);

        const downloadedBytes = Number(p.downloaded_bytes) || 0;
        const totalBytes = Number(p.total_bytes) || Number(p.total_bytes_estimate) || 0;
        let percentage = 0;

        if (totalBytes > 0) {
          percentage = Math.min(100, Math.max(0, (downloadedBytes / totalBytes) * 100));
        } else if (p.status === 'finished') {
          percentage = 100;
        }

        const etaVal = p.eta !== null && p.eta !== undefined && !isNaN(Number(p.eta))
          ? Number(p.eta)
          : null;

        return {
          type: 'download',
          status: p.status || 'downloading',
          downloadedBytes,
          totalBytes,
          percentage,
          speed: Number(p.speed) || 0,
          eta: etaVal,
          formatId: p.format_id ? String(p.format_id) : null,
        };
      } catch {
        return null;
      }
    }

    if (line.startsWith(POSTPROCESS_PREFIX)) {
      try {
        const jsonStr = line
          .slice(POSTPROCESS_PREFIX.length)
          .trim()
          .replace(/:\s*NA\b/g, ':null');
        const p = JSON.parse(jsonStr);

        return {
          type: 'postprocess',
          status: p.status || 'started',
          postprocessor: p.postprocessor || '',
        };
      } catch {
        return null;
      }
    }

    return null;
  }

  /**
   * Spawns a yt-dlp download process, parses real-time progress/postprocess lines,
   * and throttles progress callbacks to ~6-7 Hz while preserving state transitions.
   */
  static _runDownloadProcess({ args, outputPath, taskId, processType, defaultError, onProgress }) {
    const { ytdlp } = getBinaryPaths();

    return new Promise((resolve, reject) => {
      const proc = spawn(ytdlp, args, { windowsHide: true });
      processManager.register(taskId, proc, processType);

      let stderrOutput = '';
      let remainder = '';
      let lastEmitTime = 0;
      let lastFormatId = null;

      const handleLine = (line) => {
        const parsed = YtDlpService.parseProgressLine(line);
        if (!parsed || !onProgress) return;

        const now = Date.now();
        const isCritical =
          parsed.type === 'postprocess' ||
          parsed.status === 'finished' ||
          (parsed.formatId && parsed.formatId !== lastFormatId);

        if (isCritical || now - lastEmitTime >= 150) {
          lastEmitTime = now;
          if (parsed.formatId) {
            lastFormatId = parsed.formatId;
          }
          onProgress(parsed);
        }
      };

      proc.stdout.on('data', chunk => {
        const text = remainder + chunk.toString('utf-8');
        const lines = text.split(/\r?\n/);
        remainder = lines.pop() || '';
        for (const line of lines) {
          handleLine(line);
        }
      });

      proc.stderr.on('data', chunk => {
        stderrOutput += chunk.toString('utf-8');
      });

      proc.on('close', code => {
        if (remainder) {
          handleLine(remainder);
          remainder = '';
        }

        if (processManager.isCanceled(taskId)) {
          return reject(new Error('Download task was canceled by user.'));
        }

        if (code === 0) {
          resolve(outputPath);
        } else {
          let errDetail = defaultError;
          if (stderrOutput) {
            const errLine = stderrOutput.split('\n').find(l => l.includes('ERROR:'));
            if (errLine) {
              errDetail = errLine.replace(/ERROR:\s*(\[[^\]]+\]\s*)?/i, '').trim();
            }
          }
          reject(new Error(errDetail));
        }
      });

      proc.on('error', err => {
        reject(new Error(`Download process error: ${err.message}`));
      });
    });
  }

  /**
   * Probes exact byte length for a direct HTTP(S) media URL using HEAD with a
   * 1-byte Range GET fallback (never downloads the media body).
   */
  static async probeUrlSize(url, rawHeaders = {}, timeoutMs = 4000) {
    if (!url || typeof url !== 'string' || !/^https?:\/\//i.test(url)) {
      return null;
    }

    const sanitizedHeaders = {};
    if (rawHeaders && typeof rawHeaders === 'object') {
      for (const [k, v] of Object.entries(rawHeaders)) {
        if (!v || /^(host|connection|content-length|transfer-encoding)$/i.test(k)) continue;
        sanitizedHeaders[k] = String(v);
      }
    }

    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), timeoutMs);

    try {
      const headRes = await fetch(url, {
        method: 'HEAD',
        headers: sanitizedHeaders,
        redirect: 'follow',
        signal: controller.signal,
      });
      await headRes.body?.cancel?.();

      if (headRes.ok) {
        const len = Number(headRes.headers.get('content-length'));
        if (Number.isFinite(len) && len > 0) {
          return Math.round(len);
        }
      }

      const rangeRes = await fetch(url, {
        method: 'GET',
        headers: { ...sanitizedHeaders, Range: 'bytes=0-0' },
        redirect: 'follow',
        signal: controller.signal,
      });
      await rangeRes.body?.cancel?.();

      if (rangeRes.status === 206) {
        const contentRange = rangeRes.headers.get('content-range') || '';
        const match = contentRange.match(/\/(\d+)$/);
        if (match) {
          const total = Number(match[1]);
          if (Number.isFinite(total) && total > 0) {
            return Math.round(total);
          }
        }
      } else if (rangeRes.ok) {
        const len = Number(rangeRes.headers.get('content-length'));
        if (Number.isFinite(len) && len > 0) {
          return Math.round(len);
        }
      }

      return null;
    } catch {
      return null;
    } finally {
      clearTimeout(timer);
    }
  }

  /**
   * Populates missing `filesize` entries on direct CDN formats (e.g. Instagram /
   * Facebook progressive & DASH streams) concurrently without delaying YouTube.
   */
  static async enrichFormatSizes(rawInfo, probeFn = YtDlpService.probeUrlSize, concurrency = 6) {
    const formats = Array.isArray(rawInfo?.formats) ? rawInfo.formats : [];
    const targets = formats.filter((f) => {
      if (!f || (typeof f.filesize === 'number' && f.filesize > 0)) return false;
      if (!f.url || !/^https?:\/\//i.test(f.url)) return false;
      if (f.ext === 'mhtml' || (f.vcodec === 'none' && f.acodec === 'none')) return false;
      if (/^(m3u8|mpd|f4m|ism)/i.test(f.protocol || '')) return false;
      if (/\.(m3u8|mpd)(\?|$)/i.test(f.url)) return false;
      return true;
    });

    if (targets.length === 0) return rawInfo;

    const baseHeaders = rawInfo?.http_headers || {};
    let idx = 0;

    const workers = Array.from({ length: Math.min(concurrency, targets.length) }, async () => {
      while (idx < targets.length) {
        const format = targets[idx++];
        const headers = { ...baseHeaders, ...(format.http_headers || {}) };
        const bytes = await probeFn(format.url, headers);
        if (typeof bytes === 'number' && bytes > 0) {
          format.filesize = bytes;
        }
      }
    });

    await Promise.all(workers);
    return rawInfo;
  }

  /**
   * Fetches full structured JSON metadata for a media URL with caching.
   */
  static async fetchMetadata(url, timeoutMs = 45000) {
    // 1. Check cache first to avoid repeating multi-second network extraction
    const cached = metadataCache.get(url);
    if (cached) {
      console.log(`[YtDlpService] Using cached metadata for: ${url}`);
      return cached;
    }

    const { ytdlp } = getBinaryPaths();
    const taskId = processManager.generateTaskId();

    const args = [
      '--dump-single-json',
      '--no-warnings',
      '--no-playlist',
      '--no-check-certificates',
      '--js-runtimes', 'node',
      url,
    ];

    return new Promise((resolve, reject) => {
      let stdoutBuffer = '';
      let stderrBuffer = '';
      let timedOut = false;

      const proc = spawn(ytdlp, args, {
        windowsHide: true,
      });

      processManager.register(taskId, proc, 'metadata');

      const timer = setTimeout(() => {
        timedOut = true;
        processManager.cancelTask(taskId);
        reject(new Error(`Metadata request timed out after ${Math.round(timeoutMs / 1000)} seconds.`));
      }, timeoutMs);

      proc.stdout.on('data', chunk => {
        stdoutBuffer += chunk.toString('utf-8');
      });

      proc.stderr.on('data', chunk => {
        stderrBuffer += chunk.toString('utf-8');
      });

      proc.on('close', async code => {
        clearTimeout(timer);
        if (timedOut) return;

        if (code === 0) {
          try {
            const raw = JSON.parse(stdoutBuffer);
            await YtDlpService.enrichFormatSizes(raw);
            const parsed = FormatService.parseMetadata(raw);
            metadataCache.set(url, parsed);
            resolve(parsed);
          } catch (err) {
            reject(new Error(`Failed to parse metadata JSON: ${err.message}`));
          }
        } else {
          let errorMsg = 'Failed to retrieve media metadata.';
          if (/private video|sign in|restricted|login/i.test(stderrBuffer)) {
            errorMsg = 'This video is private, restricted, or requires authentication.';
          } else if (/unavailable|removed|not available|does not exist/i.test(stderrBuffer)) {
            errorMsg = 'The requested video is unavailable or has been removed.';
          } else if (/unsupported url/i.test(stderrBuffer)) {
            errorMsg = 'Unsupported URL. Please provide a supported media link.';
          } else if (stderrBuffer) {
            const lines = stderrBuffer.split('\n').filter(l => l.includes('ERROR:'));
            if (lines.length > 0) {
              errorMsg = lines[0].replace(/ERROR:\s*(\[[^\]]+\]\s*)?/i, '').trim();
            }
          }
          reject(new Error(errorMsg));
        }
      });

      proc.on('error', err => {
        clearTimeout(timer);
        if (!timedOut) {
          reject(new Error(`Failed to execute yt-dlp binary: ${err.message}`));
        }
      });
    });
  }

  /**
   * Fast high-throughput single-pass download and merge for Video + Audio.
   * Downloads both streams in parallel with -N 5 concurrent connections,
   * invokes bundled FFmpeg for stream copy merging, and reports progress.
   */
  static downloadAndMerge({ url, formatSpecification, outputPath, container = 'mp4', onProgress, taskId }) {
    const { baseDir } = getBinaryPaths();

    const args = [
      '-f', formatSpecification,
      '-o', outputPath,
      '--ffmpeg-location', baseDir,
      '--merge-output-format', container,
      '-N', '5', // 5 parallel fragment download streams
      '--buffer-size', '1024k',
      '--newline',
      '--no-playlist',
      '--no-check-certificates',
      '--progress-template', PROGRESS_TEMPLATE,
      '--progress-template', POSTPROCESS_TEMPLATE,
      '--js-runtimes', 'node',
      url,
    ];

    return YtDlpService._runDownloadProcess({
      args,
      outputPath,
      taskId,
      processType: 'download-and-merge',
      defaultError: 'Download and merge failed.',
      onProgress,
    });
  }

  /**
   * Downloads an individual format/stream with parallel chunk acceleration (-N 5).
   */
  static downloadStream({ url, formatId, outputPath, onProgress, taskId }) {
    const args = [
      '--format', formatId,
      '-o', outputPath,
      '-N', '5', // 5 parallel fragment download streams
      '--buffer-size', '1024k',
      '--newline',
      '--no-playlist',
      '--no-part',
      '--no-check-certificates',
      '--progress-template', PROGRESS_TEMPLATE,
      '--js-runtimes', 'node',
      url,
    ];

    return YtDlpService._runDownloadProcess({
      args,
      outputPath,
      taskId,
      processType: 'download',
      defaultError: 'Stream download failed.',
      onProgress,
    });
  }
}
