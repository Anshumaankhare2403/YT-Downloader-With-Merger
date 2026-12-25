/**
 * electron/services/nativeHostService.js
 * Registers Chrome, Edge, and Brave Native Messaging Host manifests so the
 * YT Downloader Web Extension can auto-launch the local yt-dlp/FFmpeg backend.
 */

import fs from 'fs';
import os from 'os';
import path from 'path';
import { execFile } from 'child_process';
import { promisify } from 'util';
import { fileURLToPath } from 'url';

const execFileAsync = promisify(execFile);
const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);

export const EXTENSION_ID = 'hmafldmkheicfepbdkfmpnbecbpjiahk';
export const NATIVE_HOST_NAME = 'com.ytdownloader.host';

const BROWSER_REG_KEYS = [
  `HKCU\\Software\\Google\\Chrome\\NativeMessagingHosts\\${NATIVE_HOST_NAME}`,
  `HKCU\\Software\\Microsoft\\Edge\\NativeMessagingHosts\\${NATIVE_HOST_NAME}`,
  `HKCU\\Software\\BraveSoftware\\Brave-Browser\\NativeMessagingHosts\\${NATIVE_HOST_NAME}`,
];

export function isVolatileTempPath(targetPath) {
  if (!targetPath || typeof targetPath !== 'string') return false;
  const normalized = path.resolve(targetPath).toLowerCase();
  const tempRoot = path.resolve(os.tmpdir()).toLowerCase();
  return normalized.startsWith(tempRoot) || normalized.includes('\\appdata\\local\\temp\\');
}

function getPersistentHostDir() {
  const baseAppData =
    process.env.LOCALAPPDATA || path.join(os.homedir(), 'AppData', 'Local');
  return path.join(baseAppData, 'YTDownloader', 'native-host');
}

export function resolveLauncherPath() {
  const hostConfigDir = getPersistentHostDir();
  const manifestPath = path.join(hostConfigDir, `${NATIVE_HOST_NAME}.json`);

  // 1. Packaged permanent installation (e.g. NSIS setup), never a Portable %TEMP% extraction
  if (process.resourcesPath && !isVolatileTempPath(process.resourcesPath)) {
    const packagedLauncher = path.join(process.resourcesPath, 'native-host', 'host-launcher.cmd');
    if (fs.existsSync(packagedLauncher)) {
      return packagedLauncher;
    }
  }

  // 2. Developer workspace extension/native-host launcher
  const devLauncher = path.resolve(__dirname, '..', '..', 'extension', 'native-host', 'host-launcher.cmd');
  if (!isVolatileTempPath(devLauncher) && fs.existsSync(devLauncher)) {
    return devLauncher;
  }

  // 3. Preserve an existing permanent registered launcher instead of overwriting with %TEMP%
  if (fs.existsSync(manifestPath)) {
    try {
      const existing = JSON.parse(fs.readFileSync(manifestPath, 'utf-8'));
      if (existing?.path && !isVolatileTempPath(existing.path) && fs.existsSync(existing.path)) {
        return existing.path;
      }
    } catch (_) {}
  }

  // 4. Fallback for standalone Portable EXE: materialize permanent launcher outside %TEMP%
  if (process.resourcesPath) {
    const tempHost = path.join(process.resourcesPath, 'native-host', 'host.cjs');
    if (fs.existsSync(tempHost)) {
      if (!fs.existsSync(hostConfigDir)) {
        fs.mkdirSync(hostConfigDir, { recursive: true });
      }
      const permHost = path.join(hostConfigDir, 'host.cjs');
      const permLauncher = path.join(hostConfigDir, 'host-launcher.cmd');
      fs.copyFileSync(tempHost, permHost);

      const portableExe = process.env.PORTABLE_EXECUTABLE_FILE || '';
      const cmdBody = [
        '@echo off',
        'setlocal',
        'set "ELECTRON_RUN_AS_NODE=1"',
        ...(portableExe
          ? [
              `if exist "${portableExe}" (`,
              `  "${portableExe}" "%~dp0host.cjs"`,
              '  exit /b %ERRORLEVEL%',
              ')',
            ]
          : []),
        'if exist "%ProgramFiles%\\nodejs\\node.exe" (',
        '  "%ProgramFiles%\\nodejs\\node.exe" "%~dp0host.cjs"',
        '  exit /b %ERRORLEVEL%',
        ')',
        'node "%~dp0host.cjs"',
      ].join('\r\n');
      fs.writeFileSync(permLauncher, `${cmdBody}\r\n`, 'utf-8');
      return permLauncher;
    }
  }

  return devLauncher;
}

export function buildNativeHostManifest(launcherPath) {
  return {
    name: NATIVE_HOST_NAME,
    description: 'YT Downloader local yt-dlp + FFmpeg backend launcher',
    path: launcherPath,
    type: 'stdio',
    allowed_origins: [`chrome-extension://${EXTENSION_ID}/`],
  };
}

export async function registerNativeMessagingHost() {
  if (process.platform !== 'win32') return { success: false, reason: 'Windows only' };

  try {
    const launcherPath = resolveLauncherPath();
    if (!fs.existsSync(launcherPath) || isVolatileTempPath(launcherPath)) {
      return { success: false, reason: `Permanent launcher unavailable: ${launcherPath}` };
    }

    const hostConfigDir = getPersistentHostDir();
    if (!fs.existsSync(hostConfigDir)) {
      fs.mkdirSync(hostConfigDir, { recursive: true });
    }

    const manifestPath = path.join(hostConfigDir, `${NATIVE_HOST_NAME}.json`);
    const manifest = buildNativeHostManifest(launcherPath);
    fs.writeFileSync(manifestPath, JSON.stringify(manifest, null, 2), 'utf-8');

    for (const regKey of BROWSER_REG_KEYS) {
      await execFileAsync('reg', ['add', regKey, '/ve', '/t', 'REG_SZ', '/d', manifestPath, '/f'], {
        windowsHide: true,
      });
    }

    console.log(`[NativeHost] Registered ${NATIVE_HOST_NAME} -> ${manifestPath}`);
    return { success: true, manifestPath, launcherPath };
  } catch (err) {
    console.warn('[NativeHost] Registration skipped/failed:', err.message);
    return { success: false, reason: err.message };
  }
}
