/**
 * electron/services/updateService.js
 * Checks GitHub Releases for newer desktop app versions, downloads the
 * Windows installer with progress reporting, and launches installation.
 */

import fs from 'fs';
import os from 'os';
import path from 'path';
import { spawn } from 'child_process';

const GITHUB_OWNER = 'Anshumaankhare2403';
const GITHUB_REPO = 'YT-Downloader-With-Merger';
const LATEST_RELEASE_API = `https://api.github.com/repos/${GITHUB_OWNER}/${GITHUB_REPO}/releases/latest`;
const RAW_PACKAGE_URL = `https://raw.githubusercontent.com/${GITHUB_OWNER}/${GITHUB_REPO}/main/package.json`;
const RELEASES_PAGE_URL = `https://github.com/${GITHUB_OWNER}/${GITHUB_REPO}/releases`;

export function getUpdateTempDir() {
  const dir = path.join(os.tmpdir(), 'yt-downloader-updates');
  if (!fs.existsSync(dir)) {
    fs.mkdirSync(dir, { recursive: true });
  }
  return dir;
}

export function compareVersions(vA, vB) {
  const parse = (v) =>
    String(v || '0.0.0')
      .trim()
      .replace(/^v/i, '')
      .split('-')[0]
      .split('.')
      .map((n) => parseInt(n, 10) || 0);

  const a = parse(vA);
  const b = parse(vB);
  const len = Math.max(a.length, b.length, 3);

  for (let i = 0; i < len; i++) {
    const numA = a[i] || 0;
    const numB = b[i] || 0;
    if (numA > numB) return 1;
    if (numA < numB) return -1;
  }
  return 0;
}

export function isAllowedUpdateUrl(urlStr) {
  if (!urlStr || typeof urlStr !== 'string') return false;
  try {
    const parsed = new URL(urlStr);
    if (parsed.protocol !== 'https:') return false;
    const host = parsed.hostname.toLowerCase();
    return (
      host === 'github.com' ||
      host === 'api.github.com' ||
      host.endsWith('.githubusercontent.com')
    );
  } catch {
    return false;
  }
}

export function selectWindowsInstallerAsset(assets = []) {
  if (!Array.isArray(assets) || assets.length === 0) return null;
  const exeAssets = assets.filter(
    (a) => a && typeof a.name === 'string' && /\.exe$/i.test(a.name) && isAllowedUpdateUrl(a.browser_download_url)
  );
  if (exeAssets.length === 0) return null;

  // Prefer NSIS Setup installer over Portable executable for smooth in-place upgrades
  const setupAsset = exeAssets.find((a) => /setup/i.test(a.name));
  return setupAsset || exeAssets[0];
}

export async function checkForUpdates(currentVersion) {
  const cleanCurrent = String(currentVersion || '1.0.0').replace(/^v/i, '');
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), 10000);

  try {
    const res = await fetch(LATEST_RELEASE_API, {
      headers: {
        'User-Agent': `YT-Downloader/${cleanCurrent}`,
        Accept: 'application/vnd.github+json',
      },
      signal: controller.signal,
    });

    if (res.ok) {
      const release = await res.json();
      const latestVersion = String(release.tag_name || '').replace(/^v/i, '');
      const hasNewer = latestVersion && compareVersions(latestVersion, cleanCurrent) > 0;
      const asset = selectWindowsInstallerAsset(release.assets);

      return {
        success: true,
        updateAvailable: Boolean(hasNewer),
        currentVersion: cleanCurrent,
        latestVersion: latestVersion || cleanCurrent,
        releaseName: release.name || `v${latestVersion}`,
        releaseNotes: release.body || '',
        releaseUrl: release.html_url || RELEASES_PAGE_URL,
        assetName: asset?.name || null,
        downloadUrl: asset?.browser_download_url || null,
        assetSize: asset?.size || 0,
      };
    }

    // Fallback when no GitHub Release exists yet (404): compare against main branch package.json
    if (res.status === 404) {
      const pkgRes = await fetch(RAW_PACKAGE_URL, {
        headers: { 'User-Agent': `YT-Downloader/${cleanCurrent}` },
        signal: controller.signal,
      });

      if (pkgRes.ok) {
        const pkg = await pkgRes.json();
        const latestVersion = String(pkg.version || '').replace(/^v/i, '');
        const hasNewer = latestVersion && compareVersions(latestVersion, cleanCurrent) > 0;

        return {
          success: true,
          updateAvailable: Boolean(hasNewer),
          currentVersion: cleanCurrent,
          latestVersion: latestVersion || cleanCurrent,
          releaseName: `v${latestVersion || cleanCurrent}`,
          releaseNotes: hasNewer
            ? 'A newer version is available on GitHub, but no Windows installer (.exe) has been published under GitHub Releases yet.'
            : '',
          releaseUrl: RELEASES_PAGE_URL,
          assetName: null,
          downloadUrl: null,
          assetSize: 0,
        };
      }
    }

    return {
      success: false,
      updateAvailable: false,
      currentVersion: cleanCurrent,
      error: `GitHub update check failed (HTTP ${res.status}).`,
    };
  } catch (err) {
    return {
      success: false,
      updateAvailable: false,
      currentVersion: cleanCurrent,
      error: err.name === 'AbortError' ? 'Update check timed out.' : err.message,
    };
  } finally {
    clearTimeout(timer);
  }
}

export async function downloadUpdate(downloadUrl, assetName, onProgress) {
  if (!isAllowedUpdateUrl(downloadUrl)) {
    throw new Error('Blocked untrusted update download URL.');
  }

  const safeName = path
    .basename(assetName || 'YT-Downloader-Setup.exe')
    .replace(/[^a-zA-Z0-9._ -]/g, '_');
  const destPath = path.join(getUpdateTempDir(), safeName.endsWith('.exe') ? safeName : `${safeName}.exe`);

  const response = await fetch(downloadUrl, {
    headers: { 'User-Agent': 'YT-Downloader-Updater' },
    redirect: 'follow',
  });

  if (!response.ok) {
    throw new Error(`Failed to download update (HTTP ${response.status}).`);
  }

  if (response.url && !isAllowedUpdateUrl(response.url)) {
    throw new Error('Redirected to an untrusted download host.');
  }

  const totalBytes = parseInt(response.headers.get('content-length') || '0', 10) || 0;
  let downloadedBytes = 0;
  let lastEmit = 0;

  if (!response.body) {
    throw new Error('Empty response body while downloading update.');
  }

  const writer = fs.createWriteStream(destPath);
  const reader = response.body.getReader();

  try {
    while (true) {
      const { done, value } = await reader.read();
      if (done) break;

      downloadedBytes += value.byteLength;
      if (!writer.write(value)) {
        await new Promise((resolve) => writer.once('drain', resolve));
      }

      const now = Date.now();
      if (onProgress && (now - lastEmit >= 120 || downloadedBytes === totalBytes)) {
        lastEmit = now;
        const percentage = totalBytes > 0 ? Math.min(100, Math.round((downloadedBytes / totalBytes) * 100)) : 0;
        onProgress({ downloadedBytes, totalBytes, percentage });
      }
    }

    await new Promise((resolve, reject) => {
      writer.on('finish', resolve);
      writer.on('error', reject);
      writer.end();
    });

    if (onProgress) {
      onProgress({ downloadedBytes, totalBytes: totalBytes || downloadedBytes, percentage: 100 });
    }

    return { success: true, installerPath: destPath };
  } catch (err) {
    writer.destroy();
    try {
      if (fs.existsSync(destPath)) fs.unlinkSync(destPath);
    } catch {}
    throw err;
  }
}

export function installUpdate(installerPath, onBeforeQuit) {
  if (!installerPath || typeof installerPath !== 'string') {
    return { success: false, error: 'Missing installer path.' };
  }

  const resolved = path.resolve(installerPath);
  const allowedDir = path.resolve(getUpdateTempDir());
  const rel = path.relative(allowedDir, resolved);

  if (!rel || rel.startsWith('..') || path.isAbsolute(rel) || !/\.exe$/i.test(resolved)) {
    return { success: false, error: 'Invalid installer location.' };
  }

  if (!fs.existsSync(resolved)) {
    return { success: false, error: 'Downloaded installer file not found.' };
  }

  const child = spawn(resolved, [], {
    detached: true,
    stdio: 'ignore',
    windowsHide: false,
    shell: false,
  });
  child.unref();

  if (typeof onBeforeQuit === 'function') {
    setTimeout(() => {
      onBeforeQuit();
    }, 250);
  }

  return { success: true };
}
