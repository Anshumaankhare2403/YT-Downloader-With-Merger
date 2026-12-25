/**
 * extension/utils/api-client.js
 * Pure ESM client for discovering and talking to the YT Downloader
 * Electron/Express backend over loopback HTTP.
 */

export const DISCOVERY_URL = 'http://127.0.0.1:48921/discover';
export const DEFAULT_LOCAL_URL = 'http://127.0.0.1:5000';
export const NATIVE_HOST_NAME = 'com.ytdownloader.host';

/**
 * Starts (or reuses) the local Node.js/yt-dlp/FFmpeg backend invisibly via
 * Chrome/Edge Native Messaging without opening a Desktop UI window or terminal.
 */
export async function startLocalBackendViaNativeHost() {
  if (typeof chrome === 'undefined' || !chrome.runtime?.sendNativeMessage) {
    throw new Error('Native Messaging API unavailable.');
  }

  const response = await new Promise((resolve, reject) => {
    try {
      chrome.runtime.sendNativeMessage(
        NATIVE_HOST_NAME,
        { action: 'ensure_backend' },
        (res) => {
          const err = chrome.runtime.lastError;
          if (err) {
            reject(new Error(err.message || 'Native messaging error'));
            return;
          }
          resolve(res);
        }
      );
    } catch (syncErr) {
      reject(syncErr);
    }
  });

  if (!response?.ok || !response?.port) {
    throw new Error(response?.error || 'Native host failed to start backend.');
  }

  const baseUrl = `http://127.0.0.1:${response.port}`;
  const healthy = await checkHealth(baseUrl, 4000);
  if (!healthy) {
    throw new Error('Backend started, but health check did not respond.');
  }

  return {
    online: true,
    baseUrl,
    sessionToken: response.sessionToken || '',
    source: 'native-host',
    reused: Boolean(response.reused),
  };
}

export function isMediaPageUrl(urlStr) {
  if (!urlStr || typeof urlStr !== 'string') return false;
  try {
    const parsed = new URL(urlStr);
    if (parsed.protocol !== 'http:' && parsed.protocol !== 'https:') return false;
    const host = parsed.hostname.toLowerCase();
    return (
      host.includes('youtube.com') ||
      host === 'youtu.be' ||
      host.includes('instagram.com') ||
      host.includes('facebook.com') ||
      host === 'fb.watch'
    );
  } catch {
    return false;
  }
}

export function formatBytes(bytes, decimals = 2) {
  if (bytes === null || bytes === undefined || Number.isNaN(bytes) || bytes < 0) {
    return 'Unknown';
  }
  if (bytes === 0) return '0 B';
  const k = 1024;
  const sizes = ['B', 'KB', 'MB', 'GB', 'TB'];
  const i = Math.floor(Math.log(bytes) / Math.log(k));
  const idx = Math.min(i, sizes.length - 1);
  return `${parseFloat((bytes / Math.pow(k, idx)).toFixed(decimals))} ${sizes[idx]}`;
}

export function pickMatchingAudio(videoFormat, audioFormats = [], preferredLanguage = null) {
  if (!audioFormats || audioFormats.length === 0) return null;

  let candidates = audioFormats;
  if (preferredLanguage) {
    const langMatches = audioFormats.filter((a) => a.language === preferredLanguage);
    if (langMatches.length > 0) candidates = langMatches;
  } else {
    const origMatches = audioFormats.filter((a) => a.isOriginalAudio);
    if (origMatches.length > 0) candidates = origMatches;
  }

  const nonDrc = candidates.filter((a) => !String(a.format_id).endsWith('-drc'));
  if (nonDrc.length > 0) candidates = nonDrc;

  const isMp4 =
    videoFormat?.ext === 'mp4' || (videoFormat?.vcodec && videoFormat.vcodec.startsWith('avc'));
  if (isMp4) {
    const m4a = candidates.find((a) => a.ext === 'm4a' || (a.acodec && a.acodec.includes('mp4a')));
    if (m4a) return m4a;
  } else {
    const opus = candidates.find((a) => a.ext === 'webm' || (a.acodec && a.acodec.includes('opus')));
    if (opus) return opus;
  }
  return candidates[0];
}

export function getDisplayVideoSize(video, mode, metadata, selectedLanguage) {
  if (!video) return 'Unknown';
  if (mode !== 'merged' || video.type === 'muxed') {
    return video.sizeFormatted || 'Unknown';
  }
  const audio = pickMatchingAudio(video, metadata?.audioFormats || [], selectedLanguage);
  if (video.filesize > 0 && audio?.filesize > 0) {
    const sum = video.filesize + audio.filesize;
    const isEst = Boolean(video.isEstimate || audio.isEstimate);
    return isEst ? `~${formatBytes(sum)}` : formatBytes(sum);
  }
  return video.sizeFormatted || 'Unknown';
}

async function fetchJsonWithTimeout(url, options = {}, timeoutMs = 4500) {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), timeoutMs);
  try {
    const res = await fetch(url, { ...options, signal: controller.signal });
    const data = await res.json().catch(() => null);
    if (!res.ok) {
      throw new Error(data?.error || `HTTP ${res.status}`);
    }
    return data;
  } finally {
    clearTimeout(timer);
  }
}

export async function checkHealth(baseUrl, timeoutMs = 2500) {
  try {
    const clean = String(baseUrl || '').replace(/\/+$/, '');
    const data = await fetchJsonWithTimeout(`${clean}/api/health`, {}, timeoutMs);
    return data?.status === 'ok';
  } catch {
    return false;
  }
}

/**
 * Discovers the active YT Downloader desktop/local backend:
 * 1. Custom URL if user overrode auto-discovery
 * 2. Desktop Electron discovery bridge (127.0.0.1:48921/discover)
 * 3. Default standalone Node backend (127.0.0.1:5000)
 */
export async function discoverBackend({ autoDiscover = true, customUrl = '', customToken = '' } = {}) {
  if (!autoDiscover && customUrl) {
    const clean = customUrl.replace(/\/+$/, '');
    const ok = await checkHealth(clean);
    if (ok) {
      return { online: true, baseUrl: clean, sessionToken: customToken || '', source: 'custom' };
    }
    return { online: false, baseUrl: clean, sessionToken: customToken || '', source: 'custom' };
  }

  try {
    const disc = await fetchJsonWithTimeout(DISCOVERY_URL, {}, 1800);
    if (disc?.port) {
      const desktopUrl = `http://127.0.0.1:${disc.port}`;
      if (await checkHealth(desktopUrl)) {
        return {
          online: true,
          baseUrl: desktopUrl,
          sessionToken: disc.sessionToken || '',
          source: 'desktop',
        };
      }
    }
  } catch {
    // Desktop discovery unavailable; try default port 5000
  }

  if (await checkHealth(DEFAULT_LOCAL_URL)) {
    return {
      online: true,
      baseUrl: DEFAULT_LOCAL_URL,
      sessionToken: customToken || '',
      source: 'local',
    };
  }

  if (customUrl) {
    const clean = customUrl.replace(/\/+$/, '');
    if (await checkHealth(clean)) {
      return {
        online: true,
        baseUrl: clean,
        sessionToken: customToken || '',
        source: 'custom',
      };
    }
  }

  return { online: false, baseUrl: DEFAULT_LOCAL_URL, sessionToken: '', source: 'offline' };
}

export class ExtensionApiClient {
  constructor({ baseUrl, sessionToken = '' }) {
    this.baseUrl = String(baseUrl || DEFAULT_LOCAL_URL).replace(/\/+$/, '');
    this.sessionToken = sessionToken;
  }

  get headers() {
    const h = { 'Content-Type': 'application/json' };
    if (this.sessionToken) {
      h['x-session-token'] = this.sessionToken;
    }
    return h;
  }

  async inspectMedia(url) {
    const res = await fetchJsonWithTimeout(
      `${this.baseUrl}/api/metadata?url=${encodeURIComponent(url)}`,
      { headers: this.headers },
      45000
    );
    if (!res?.success) throw new Error(res?.error || 'Failed to inspect URL.');
    return res.data;
  }

  async startDownload(payload) {
    const res = await fetchJsonWithTimeout(
      `${this.baseUrl}/api/downloads`,
      {
        method: 'POST',
        headers: this.headers,
        body: JSON.stringify(payload),
      },
      15000
    );
    if (!res?.success) throw new Error(res?.error || 'Failed to start download.');
    return res.data;
  }

  async getActiveTasks() {
    const res = await fetchJsonWithTimeout(
      `${this.baseUrl}/api/downloads`,
      { headers: this.headers },
      5000
    );
    return res?.data || [];
  }

  async cancelTask(taskId) {
    return fetchJsonWithTimeout(
      `${this.baseUrl}/api/downloads/${encodeURIComponent(taskId)}`,
      { method: 'DELETE', headers: this.headers },
      5000
    );
  }

  async openFile(filePath) {
    return fetchJsonWithTimeout(
      `${this.baseUrl}/api/downloads/open-file`,
      {
        method: 'POST',
        headers: this.headers,
        body: JSON.stringify({ filePath }),
      },
      5000
    );
  }

  async showInFolder(filePath) {
    return fetchJsonWithTimeout(
      `${this.baseUrl}/api/downloads/open-folder`,
      {
        method: 'POST',
        headers: this.headers,
        body: JSON.stringify({ filePath }),
      },
      5000
    );
  }
}
