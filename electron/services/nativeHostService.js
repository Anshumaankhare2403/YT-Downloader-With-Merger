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

export function resolveLauncherPath() {
  if (process.resourcesPath) {
    const packagedLauncher = path.join(process.resourcesPath, 'native-host', 'host-launcher.cmd');
    if (fs.existsSync(packagedLauncher)) {
      return packagedLauncher;
    }
  }
  return path.resolve(__dirname, '..', '..', 'extension', 'native-host', 'host-launcher.cmd');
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
    if (!fs.existsSync(launcherPath)) {
      return { success: false, reason: `Launcher missing: ${launcherPath}` };
    }

    const baseAppData =
      process.env.LOCALAPPDATA || path.join(os.homedir(), 'AppData', 'Local');
    const hostConfigDir = path.join(baseAppData, 'YTDownloader', 'native-host');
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
