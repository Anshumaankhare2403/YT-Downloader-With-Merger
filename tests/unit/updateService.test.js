import { describe, it, expect } from 'vitest';
import {
  compareVersions,
  isAllowedUpdateUrl,
  selectWindowsInstallerAsset,
  installUpdate,
} from '../../electron/services/updateService.js';

describe('updateService Unit Tests', () => {
  it('compares semantic versions accurately', () => {
    expect(compareVersions('1.3.0', '1.2.4')).toBe(1);
    expect(compareVersions('v1.10.0', 'v1.2.9')).toBe(1);
    expect(compareVersions('1.2.4', '1.2.4')).toBe(0);
    expect(compareVersions('1.2.3', '1.2.4')).toBe(-1);
  });

  it('validates GitHub HTTPS update URLs strictly', () => {
    expect(isAllowedUpdateUrl('https://github.com/Anshumaankhare2403/YT-Downloader-With-Merger/releases/download/v1.3.0/Setup.exe')).toBe(true);
    expect(isAllowedUpdateUrl('https://objects.githubusercontent.com/github-production-release-asset/foo.exe')).toBe(true);
    expect(isAllowedUpdateUrl('http://github.com/evil.exe')).toBe(false);
    expect(isAllowedUpdateUrl('https://evil.example.com/Setup.exe')).toBe(false);
    expect(isAllowedUpdateUrl('')).toBe(false);
  });

  it('prefers Setup NSIS installer over portable executable', () => {
    const assets = [
      {
        name: 'YT Downloader-Portable-1.3.0.exe',
        browser_download_url: 'https://github.com/Anshumaankhare2403/YT-Downloader-With-Merger/releases/download/v1.3.0/portable.exe',
      },
      {
        name: 'YT Downloader Setup 1.3.0.exe',
        browser_download_url: 'https://github.com/Anshumaankhare2403/YT-Downloader-With-Merger/releases/download/v1.3.0/setup.exe',
      },
      {
        name: 'latest.yml',
        browser_download_url: 'https://github.com/Anshumaankhare2403/YT-Downloader-With-Merger/releases/download/v1.3.0/latest.yml',
      },
    ];

    const selected = selectWindowsInstallerAsset(assets);
    expect(selected.name).toBe('YT Downloader Setup 1.3.0.exe');
  });

  it('rejects installUpdate for paths outside update temp directory', () => {
    const res = installUpdate('C:\\Windows\\System32\\cmd.exe');
    expect(res.success).toBe(false);
    expect(res.error).toContain('Invalid installer location');
  });
});
