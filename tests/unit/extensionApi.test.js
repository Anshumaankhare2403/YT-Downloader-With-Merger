import { describe, it, expect, vi, afterEach } from 'vitest';
import { isAllowedLocalOrigin } from '../../backend/app.js';
import {
  buildNativeHostManifest,
  EXTENSION_ID,
  isVolatileTempPath,
  NATIVE_HOST_NAME,
} from '../../electron/services/nativeHostService.js';
import {
  isMediaPageUrl,
  getDisplayVideoSize,
  pickMatchingAudio,
  discoverBackend,
} from '../../extension/utils/api-client.js';

describe('Web Extension & Backend Origin Support', () => {
  afterEach(() => {
    vi.restoreAllMocks();
  });

  it('allows localhost and browser extension origins while rejecting external sites', () => {
    expect(isAllowedLocalOrigin('chrome-extension://abcdefghijklmnop')).toBe(true);
    expect(isAllowedLocalOrigin('moz-extension://1234-5678')).toBe(true);
    expect(isAllowedLocalOrigin('http://127.0.0.1:5173')).toBe(true);
    expect(isAllowedLocalOrigin('http://localhost:5173')).toBe(true);
    expect(isAllowedLocalOrigin('https://evil.example.com')).toBe(false);
  });

  it('detects supported YouTube, Instagram, and Facebook URLs', () => {
    expect(isMediaPageUrl('https://www.youtube.com/watch?v=dQw4w9WgXcQ')).toBe(true);
    expect(isMediaPageUrl('https://youtu.be/bxuYDT-BWaI')).toBe(true);
    expect(isMediaPageUrl('https://www.instagram.com/reel/abc123/')).toBe(true);
    expect(isMediaPageUrl('https://www.facebook.com/watch/?v=10153231379946729')).toBe(true);
    expect(isMediaPageUrl('https://example.com/article')).toBe(false);
    expect(isMediaPageUrl('chrome://extensions')).toBe(false);
  });

  it('computes combined Video + Audio size for extension quality cards', () => {
    const metadata = {
      audioFormats: [
        { format_id: '140', ext: 'm4a', acodec: 'mp4a.40.2', filesize: 1048576, isOriginalAudio: true },
      ],
    };
    const videoOnly = {
      format_id: '137',
      ext: 'mp4',
      vcodec: 'avc1.640028',
      type: 'video_only',
      filesize: 2097152,
      sizeFormatted: '2 MB',
    };
    expect(pickMatchingAudio(videoOnly, metadata.audioFormats)?.format_id).toBe('140');
    expect(getDisplayVideoSize(videoOnly, 'merged', metadata, null)).toBe('3 MB');
    expect(getDisplayVideoSize(videoOnly, 'video', metadata, null)).toBe('2 MB');
  });

  it('auto-discovers Electron desktop backend port and session token via discovery bridge', async () => {
    vi.stubGlobal('fetch', vi.fn(async (url) => {
      if (url === 'http://127.0.0.1:48921/discover') {
        return {
          ok: true,
          json: async () => ({ port: 54321, sessionToken: 'tok_abc' }),
        };
      }
      if (url === 'http://127.0.0.1:54321/api/health') {
        return {
          ok: true,
          json: async () => ({ status: 'ok' }),
        };
      }
      throw new Error('unexpected URL');
    }));

    const conn = await discoverBackend({ autoDiscover: true });
    expect(conn).toEqual({
      online: true,
      baseUrl: 'http://127.0.0.1:54321',
      sessionToken: 'tok_abc',
      source: 'desktop',
    });
  });

  it('builds valid Chrome/Edge Native Messaging host manifest pinned to extension ID', () => {
    const manifest = buildNativeHostManifest('C:\\App\\native-host\\host-launcher.cmd');
    expect(manifest.name).toBe(NATIVE_HOST_NAME);
    expect(manifest.type).toBe('stdio');
    expect(manifest.allowed_origins).toEqual([`chrome-extension://${EXTENSION_ID}/`]);
    expect(isVolatileTempPath('C:\\Users\\demo\\AppData\\Local\\Temp\\abc123\\resources')).toBe(true);
    expect(isVolatileTempPath('D:\\YT-Downloader-With-Merger\\extension\\native-host\\host-launcher.cmd')).toBe(false);
  });
});
