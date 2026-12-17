/**
 * backend/services/formatService.js
 * Analyzes, categorizes, and enriches raw yt-dlp format streams.
 */

import { calculateFormatSize, formatDuration, formatBytes } from '../utils/sizeFormatter.js';

const languageDisplay = typeof Intl !== 'undefined' && Intl.DisplayNames
  ? new Intl.DisplayNames(['en'], { type: 'language' })
  : null;

function normalizeLanguageCode(lang) {
  if (!lang || typeof lang !== 'string') return null;
  const trimmed = lang.trim();
  if (!trimmed || trimmed === 'und' || trimmed === 'none') return null;
  return trimmed;
}

function formatLanguageLabel(code) {
  const normalized = normalizeLanguageCode(code);
  if (!normalized) return null;
  if (languageDisplay) {
    try {
      return languageDisplay.of(normalized) || normalized.toUpperCase();
    } catch {
      return normalized.toUpperCase();
    }
  }
  return normalized.toUpperCase();
}

const AUDIO_ONLY_EXTS = new Set(['m4a', 'mp3', 'aac', 'opus', 'ogg', 'wav', 'flac', 'weba']);

function getResolutionRank(height, qualityLabel) {
  if (typeof height === 'number' && height > 0) return height;
  if (/^hd$/i.test(qualityLabel || '')) return 720;
  if (/^sd$/i.test(qualityLabel || '')) return 360;
  return 0;
}

export class FormatService {
  /**
   * Transforms raw yt-dlp JSON dump into a clean, structured metadata model.
   */
  static parseMetadata(rawInfo) {
    if (!rawInfo) {
      throw new Error('Metadata output is empty or invalid.');
    }

    const rawFormats = Array.isArray(rawInfo.formats) ? rawInfo.formats : [];
    const duration =
      (typeof rawInfo.duration === 'number' && rawInfo.duration > 0)
        ? rawInfo.duration
        : (rawFormats.find(f => typeof f.duration === 'number' && f.duration > 0)?.duration || null);

    // Determine the video's original language (preferring explicit original audio track markers)
    let originalLanguage = normalizeLanguageCode(rawInfo.language);
    for (const f of rawFormats) {
      const hasAudio = f.acodec && f.acodec !== 'none';
      const fLang = normalizeLanguageCode(f.language);
      if (
        hasAudio &&
        fLang &&
        ((typeof f.language_preference === 'number' && f.language_preference >= 10) ||
          /\boriginal\b/i.test(f.format_note || ''))
      ) {
        originalLanguage = fLang;
        break;
      }
    }

    const parsedFormats = [];

    for (const f of rawFormats) {
      const vExplicitNone = f.vcodec === 'none';
      const aExplicitNone = f.acodec === 'none';
      const isStoryboard =
        (vExplicitNone && aExplicitNone) ||
        f.ext === 'mhtml' ||
        /mhtml/i.test(f.protocol || '') ||
        /storyboard/i.test(`${f.format_note || ''} ${f.resolution || ''}`);

      // Skip storyboards and non-media manifest entries
      if (isStoryboard) continue;

      const hasExplicitV = typeof f.vcodec === 'string' && !vExplicitNone && f.vcodec.trim() !== '';
      const hasExplicitA = typeof f.acodec === 'string' && !aExplicitNone && f.acodec.trim() !== '';
      const isAudioOnlyHint =
        AUDIO_ONLY_EXTS.has((f.ext || '').toLowerCase()) ||
        /^audio only$/i.test(f.resolution || '');

      let hasVideo;
      let hasAudio;
      if (!vExplicitNone && !aExplicitNone && !hasExplicitV && !hasExplicitA) {
        // Extractors like Facebook omit vcodec/acodec on progressive mp4 formats (sd/hd)
        hasVideo = !isAudioOnlyHint;
        hasAudio = true;
      } else {
        hasVideo = hasExplicitV || (!vExplicitNone && !isAudioOnlyHint && Boolean(f.height || f.width));
        hasAudio = hasExplicitA || (!aExplicitNone && isAudioOnlyHint);
      }

      if (!hasVideo && !hasAudio) continue;

      let type = 'muxed';
      if (hasVideo && !hasAudio) type = 'video_only';
      if (!hasVideo && hasAudio) type = 'audio_only';

      // Calculate exact or defensible estimated size
      const sizeInfo = calculateFormatSize(f, duration);

      // Language metadata
      const language = normalizeLanguageCode(f.language);
      const languageLabel = formatLanguageLabel(language);
      const languagePreference = typeof f.language_preference === 'number' ? f.language_preference : null;
      const isOriginalAudio = Boolean(
        hasAudio && (
          (languagePreference !== null && languagePreference >= 10) ||
          /\boriginal\b/i.test(f.format_note || '') ||
          (originalLanguage && language === originalLanguage)
        )
      );

      // Clean resolution and quality labels
      let qualityLabel = 'Unknown';
      let resolutionStr = 'Unknown';

      if (hasVideo) {
        if (f.height) {
          qualityLabel = `${f.height}p`;
          resolutionStr = f.width ? `${f.width}x${f.height}` : `${f.height}p`;
        } else if (f.resolution && !/^unknown$/i.test(f.resolution)) {
          resolutionStr = f.resolution;
          qualityLabel = f.resolution;
        } else if (f.format_note && !/^(dash|progressive)$/i.test(f.format_note)) {
          qualityLabel = f.format_note;
          resolutionStr = f.format_note;
        } else if (f.format_id) {
          const idLabel = String(f.format_id).toUpperCase();
          qualityLabel = idLabel;
          resolutionStr = idLabel;
        }
      } else {
        qualityLabel = f.abr ? `${Math.round(f.abr)} kbps` : 'Audio';
        resolutionStr = 'Audio only';
      }

      parsedFormats.push({
        format_id: String(f.format_id),
        ext: f.ext || 'unknown',
        qualityLabel,
        resolution: resolutionStr,
        width: f.width || null,
        height: f.height || null,
        fps: f.fps ? Math.round(f.fps) : null,
        vcodec: hasVideo ? (f.vcodec || 'h264') : 'none',
        acodec: hasAudio ? (f.acodec || 'aac') : 'none',
        vbr: f.vbr ? Math.round(f.vbr) : null,
        abr: f.abr ? Math.round(f.abr) : null,
        tbr: f.tbr ? Math.round(f.tbr) : null,
        filesize: sizeInfo.bytes,
        sizeFormatted: sizeInfo.formatted,
        isEstimate: sizeInfo.isEstimate,
        type,
        hasVideo,
        hasAudio,
        language,
        languageLabel,
        languagePreference,
        isOriginalAudio,
        note: f.format_note || '',
        container: f.container || f.ext,
        protocol: f.protocol || '',
      });
    }

    // Best thumbnail
    let thumbnail = rawInfo.thumbnail || '';
    if (Array.isArray(rawInfo.thumbnails) && rawInfo.thumbnails.length > 0) {
      const sortedThumbs = [...rawInfo.thumbnails].sort((a, b) => (b.width || 0) - (a.width || 0));
      thumbnail = sortedThumbs[0].url || thumbnail;
    }

    // Separate lists
    const videoFormats = parsedFormats
      .filter(f => f.hasVideo)
      .sort((a, b) => {
        const hDiff =
          getResolutionRank(b.height, b.qualityLabel) -
          getResolutionRank(a.height, a.qualityLabel);
        if (hDiff !== 0) return hDiff;
        const fpsDiff = (b.fps || 0) - (a.fps || 0);
        if (fpsDiff !== 0) return fpsDiff;
        return (b.filesize || 0) - (a.filesize || 0);
      });

    const audioFormats = parsedFormats
      .filter(f => f.hasAudio && !f.hasVideo)
      .sort((a, b) => {
        if (a.isOriginalAudio !== b.isOriginalAudio) return a.isOriginalAudio ? -1 : 1;
        const prefDiff = (b.languagePreference ?? -999) - (a.languagePreference ?? -999);
        if (prefDiff !== 0) return prefDiff;
        const aDrc = String(a.format_id).endsWith('-drc') ? 1 : 0;
        const bDrc = String(b.format_id).endsWith('-drc') ? 1 : 0;
        if (aDrc !== bDrc) return aDrc - bDrc;
        return (b.abr || b.tbr || 0) - (a.abr || a.tbr || 0);
      });

    // Build distinct available audio languages (original language first)
    const langMap = new Map();
    for (const a of audioFormats) {
      if (!a.language) continue;
      const existing = langMap.get(a.language);
      if (!existing) {
        langMap.set(a.language, {
          code: a.language,
          label: a.languageLabel || a.language.toUpperCase(),
          isOriginal: a.isOriginalAudio,
          preference: a.languagePreference ?? -999,
        });
      } else if (a.isOriginalAudio && !existing.isOriginal) {
        existing.isOriginal = true;
      }
    }

    const audioLanguages = Array.from(langMap.values()).sort((a, b) => {
      if (a.isOriginal !== b.isOriginal) return a.isOriginal ? -1 : 1;
      if (b.preference !== a.preference) return b.preference - a.preference;
      return a.label.localeCompare(b.label);
    });

    const defaultAudioLanguage =
      audioLanguages.find(l => l.isOriginal)?.code ||
      originalLanguage ||
      audioLanguages[0]?.code ||
      null;

    const muxedFormats = parsedFormats
      .filter(f => f.type === 'muxed')
      .sort((a, b) => (b.height || 0) - (a.height || 0));

    return {
      id: rawInfo.id,
      title: rawInfo.title || 'Untitled Media',
      thumbnail,
      duration,
      durationFormatted: formatDuration(duration),
      uploader: rawInfo.uploader || rawInfo.channel || 'Unknown creator',
      webpage_url: rawInfo.webpage_url || rawInfo.original_url || '',
      description: rawInfo.description ? rawInfo.description.substring(0, 300) : '',
      originalLanguage,
      originalLanguageLabel: formatLanguageLabel(originalLanguage),
      defaultAudioLanguage,
      audioLanguages,
      formats: parsedFormats,
      videoFormats,
      audioFormats,
      muxedFormats,
    };
  }

  /**
   * Given a selected video format, finds the most compatible highest-quality audio stream,
   * prioritizing the requested language or the video's original language.
   */
  static selectBestMatchingAudio(videoFormat, audioFormats, preferredLanguage = null) {
    if (!audioFormats || audioFormats.length === 0) return null;

    let candidates = audioFormats;
    if (preferredLanguage) {
      const langMatches = audioFormats.filter(a => a.language === preferredLanguage);
      if (langMatches.length > 0) {
        candidates = langMatches;
      }
    } else {
      const originalMatches = audioFormats.filter(a => a.isOriginalAudio);
      if (originalMatches.length > 0) {
        candidates = originalMatches;
      }
    }

    const nonDrc = candidates.filter(a => !String(a.format_id).endsWith('-drc'));
    if (nonDrc.length > 0) {
      candidates = nonDrc;
    }

    const isMp4Video = videoFormat.ext === 'mp4' || (videoFormat.vcodec && videoFormat.vcodec.startsWith('avc'));

    if (isMp4Video) {
      // Prefer m4a / aac
      const m4aAudio = candidates.find(a => a.ext === 'm4a' || (a.acodec && a.acodec.includes('mp4a')));
      if (m4aAudio) return m4aAudio;
    } else {
      // Prefer opus / webm
      const webmAudio = candidates.find(a => a.ext === 'webm' || (a.acodec && a.acodec.includes('opus')));
      if (webmAudio) return webmAudio;
    }

    // Fallback to highest bitrate audio
    return candidates[0];
  }

  /**
   * Calculates combined estimated size for video + audio merged download.
   */
  static getCombinedSize(videoFormat, audioFormat) {
    if (!videoFormat) return { bytes: null, formatted: 'Unknown', isEstimate: false };

    if (!audioFormat || videoFormat.type === 'muxed') {
      return {
        bytes: videoFormat.filesize,
        formatted: videoFormat.sizeFormatted,
        isEstimate: videoFormat.isEstimate,
      };
    }

    if (videoFormat.filesize && audioFormat.filesize) {
      const sum = videoFormat.filesize + audioFormat.filesize;
      const isEst = videoFormat.isEstimate || audioFormat.isEstimate;
      return {
        bytes: sum,
        formatted: isEst ? `~${formatBytes(sum)}` : formatBytes(sum),
        isEstimate: isEst,
      };
    }

    return {
      bytes: null,
      formatted: 'Estimated on download',
      isEstimate: true,
    };
  }
}

