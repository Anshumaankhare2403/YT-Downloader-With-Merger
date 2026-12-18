import { describe, it, expect } from 'vitest';
import { FFmpegService } from '../../backend/services/ffmpegService.js';

describe('FFmpegService.parseFfmpegProgress', () => {
  it('computes accurate conversion percentage from out_time_us', () => {
    expect(FFmpegService.parseFfmpegProgress('out_time_us=50000000\nprogress=continue', 100)).toBe(50);
    expect(FFmpegService.parseFfmpegProgress('out_time_us=99500000\nprogress=continue', 100)).toBe(99);
    expect(FFmpegService.parseFfmpegProgress('progress=end', 100)).toBe(100);
  });

  it('returns null on invalid input or missing duration', () => {
    expect(FFmpegService.parseFfmpegProgress('bitrate=256kbits/s', 100)).toBeNull();
    expect(FFmpegService.parseFfmpegProgress('out_time_us=1000000', 0)).toBeNull();
  });
});
