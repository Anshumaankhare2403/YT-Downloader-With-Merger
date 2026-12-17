import { describe, it, expect } from 'vitest';
import { YtDlpService } from '../../backend/services/ytDlpService.js';

describe('YtDlpService.parseProgressLine', () => {
  it('parses valid progress line with NA fields sanitized to null', () => {
    const line =
      'YTDLP_PROGRESS:{"status":"downloading","downloaded_bytes":524288,"total_bytes":NA,"total_bytes_estimate":2097152,"speed":1048576.5,"eta":NA,"format_id":"602"}';
    const parsed = YtDlpService.parseProgressLine(line);

    expect(parsed).toEqual({
      type: 'download',
      status: 'downloading',
      downloadedBytes: 524288,
      totalBytes: 2097152,
      percentage: 25,
      speed: 1048576.5,
      eta: null,
      formatId: '602',
    });
  });

  it('prefers total_bytes over total_bytes_estimate and parses numeric eta', () => {
    const line =
      'YTDLP_PROGRESS:{"status":"downloading","downloaded_bytes":1000,"total_bytes":4000,"total_bytes_estimate":5000,"speed":500,"eta":6,"format_id":"140"}';
    const parsed = YtDlpService.parseProgressLine(line);

    expect(parsed).toEqual({
      type: 'download',
      status: 'downloading',
      downloadedBytes: 1000,
      totalBytes: 4000,
      percentage: 25,
      speed: 500,
      eta: 6,
      formatId: '140',
    });
  });

  it('reports 100% when status is finished even without total_bytes', () => {
    const line =
      'YTDLP_PROGRESS:{"status":"finished","downloaded_bytes":1024,"total_bytes":NA,"total_bytes_estimate":NA,"speed":NA,"eta":NA,"format_id":"233"}';
    const parsed = YtDlpService.parseProgressLine(line);

    expect(parsed.percentage).toBe(100);
    expect(parsed.status).toBe('finished');
    expect(parsed.speed).toBe(0);
    expect(parsed.eta).toBeNull();
  });

  it('parses postprocess lines for Merger phase', () => {
    const line = 'YTDLP_POSTPROCESS:{"status":"started","postprocessor":"Merger"}';
    const parsed = YtDlpService.parseProgressLine(line);

    expect(parsed).toEqual({
      type: 'postprocess',
      status: 'started',
      postprocessor: 'Merger',
    });
  });

  it('ignores non-progress stdout lines', () => {
    expect(YtDlpService.parseProgressLine('[download] Destination: out.mp4')).toBeNull();
    expect(YtDlpService.parseProgressLine('')).toBeNull();
  });
});

describe('YtDlpService.enrichFormatSizes', () => {
  it('probes direct CDN URLs missing filesize and skips storyboards, manifests, and known sizes', async () => {
    const probedUrls = [];
    const mockProbe = async (url) => {
      probedUrls.push(url);
      if (url.includes('hd.mp4')) return 5388007;
      if (url.includes('audio.m4a')) return 512000;
      return null;
    };

    const rawInfo = {
      http_headers: { 'User-Agent': 'TestAgent' },
      formats: [
        { format_id: 'sb0', ext: 'mhtml', vcodec: 'none', acodec: 'none', url: 'https://example.com/sb.mhtml' },
        { format_id: 'hls', ext: 'mp4', protocol: 'm3u8_native', url: 'https://example.com/index.m3u8' },
        { format_id: 'already', ext: 'mp4', filesize: 12345, url: 'https://example.com/known.mp4' },
        { format_id: 'hd', ext: 'mp4', protocol: 'https', url: 'https://cdn.example.com/hd.mp4' },
        { format_id: 'aud', ext: 'm4a', protocol: 'https', url: 'https://cdn.example.com/audio.m4a' },
      ],
    };

    await YtDlpService.enrichFormatSizes(rawInfo, mockProbe, 2);

    expect(probedUrls).toEqual([
      'https://cdn.example.com/hd.mp4',
      'https://cdn.example.com/audio.m4a',
    ]);
    expect(rawInfo.formats.find((f) => f.format_id === 'hd').filesize).toBe(5388007);
    expect(rawInfo.formats.find((f) => f.format_id === 'aud').filesize).toBe(512000);
    expect(rawInfo.formats.find((f) => f.format_id === 'already').filesize).toBe(12345);
  });
});
