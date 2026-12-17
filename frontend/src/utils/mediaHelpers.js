export function formatBytes(bytes, decimals = 2) {
  if (bytes === null || bytes === undefined || Number.isNaN(bytes) || bytes < 0) {
    return 'Unknown size';
  }
  if (bytes === 0) return '0 B';
  const k = 1024;
  const dm = decimals < 0 ? 0 : decimals;
  const sizes = ['B', 'KB', 'MB', 'GB', 'TB'];
  const i = Math.floor(Math.log(bytes) / Math.log(k));
  const idx = Math.min(i, sizes.length - 1);
  return `${parseFloat((bytes / Math.pow(k, idx)).toFixed(dm))} ${sizes[idx]}`;
}

export function pickMatchingAudio(videoFormat, audioFormats = [], preferredLanguage = null) {
  if (!audioFormats || audioFormats.length === 0) return null;

  let candidates = audioFormats;
  if (preferredLanguage) {
    const langMatches = audioFormats.filter((a) => a.language === preferredLanguage);
    if (langMatches.length > 0) {
      candidates = langMatches;
    }
  } else {
    const originalMatches = audioFormats.filter((a) => a.isOriginalAudio);
    if (originalMatches.length > 0) {
      candidates = originalMatches;
    }
  }

  const nonDrc = candidates.filter((a) => !String(a.format_id).endsWith('-drc'));
  if (nonDrc.length > 0) {
    candidates = nonDrc;
  }

  const isMp4Video =
    videoFormat?.ext === 'mp4' || (videoFormat?.vcodec && videoFormat.vcodec.startsWith('avc'));

  if (isMp4Video) {
    const m4aAudio = candidates.find((a) => a.ext === 'm4a' || (a.acodec && a.acodec.includes('mp4a')));
    if (m4aAudio) return m4aAudio;
  } else {
    const webmAudio = candidates.find((a) => a.ext === 'webm' || (a.acodec && a.acodec.includes('opus')));
    if (webmAudio) return webmAudio;
  }

  return candidates[0];
}

export function getDisplayVideoSize(video, mode, metadata, selectedAudioLanguage) {
  if (!video) return 'Unknown';
  if (mode !== 'merged' || video.type === 'muxed') {
    return video.sizeFormatted || 'Unknown';
  }

  const audio = pickMatchingAudio(video, metadata?.audioFormats || [], selectedAudioLanguage);
  if (video.filesize > 0 && audio?.filesize > 0) {
    const sum = video.filesize + audio.filesize;
    const isEst = Boolean(video.isEstimate || audio.isEstimate);
    return isEst ? `~${formatBytes(sum)}` : formatBytes(sum);
  }

  return video.sizeFormatted || 'Unknown';
}
