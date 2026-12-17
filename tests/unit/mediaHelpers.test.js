import { describe, it, expect } from 'vitest';
import { getDisplayVideoSize, pickMatchingAudio } from '../../frontend/src/utils/mediaHelpers.js';

describe('frontend mediaHelpers', () => {
  const metadata = {
    audioFormats: [
      { format_id: 'aud-en', ext: 'm4a', acodec: 'mp4a.40.2', filesize: 1048576, isEstimate: false, isOriginalAudio: true },
    ],
  };

  it('shows combined video + audio filesize in merged mode for video-only streams', () => {
    const videoOnly = {
      format_id: '1920',
      ext: 'mp4',
      vcodec: 'vp09',
      type: 'video_only',
      filesize: 4194304,
      sizeFormatted: '4 MB',
      isEstimate: false,
    };

    expect(getDisplayVideoSize(videoOnly, 'merged', metadata, null)).toBe('5 MB');
    expect(getDisplayVideoSize(videoOnly, 'video', metadata, null)).toBe('4 MB');
  });

  it('keeps muxed format size unchanged in merged mode', () => {
    const muxed = {
      format_id: 'hd',
      ext: 'mp4',
      type: 'muxed',
      filesize: 5388007,
      sizeFormatted: '5.14 MB',
    };

    expect(getDisplayVideoSize(muxed, 'merged', metadata, null)).toBe('5.14 MB');
    expect(pickMatchingAudio(muxed, metadata.audioFormats)?.format_id).toBe('aud-en');
  });
});
