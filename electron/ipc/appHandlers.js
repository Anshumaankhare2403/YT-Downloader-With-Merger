/**
 * electron/ipc/appHandlers.js
 * IPC handlers for native dialogs, shell operations, and app info.
 */

import { ipcMain, dialog, shell, app } from 'electron';
import { spawn } from 'child_process';
import fs from 'fs';
import path from 'path';
import {
  checkForUpdates,
  downloadUpdate,
  installUpdate,
  isAllowedUpdateUrl,
} from '../services/updateService.js';

export function registerAppHandlers(backendLifecycle, { getMainWindow, onInstallQuit } = {}) {
  // Returns local backend port and session token
  ipcMain.handle('get-backend-info', () => {
    return backendLifecycle.getBackendInfo();
  });

  // Native folder selection dialog
  ipcMain.handle('select-folder', async (event) => {
    const focusedWindow = event.sender.getOwnerBrowserWindow();
    const result = await dialog.showOpenDialog(focusedWindow, {
      title: 'Select Download Folder',
      properties: ['openDirectory', 'createDirectory'],
    });

    if (result.canceled || result.filePaths.length === 0) {
      return null;
    }
    return result.filePaths[0];
  });

  // Open file with default system application
  ipcMain.handle('open-file', async (event, filePath) => {
    if (!filePath || typeof filePath !== 'string') {
      return { success: false, error: 'Invalid file path.' };
    }
    const resolved = path.resolve(filePath);
    if (!fs.existsSync(resolved)) {
      return { success: false, error: 'File no longer exists on disk.' };
    }

    const errStr = await shell.openPath(resolved);
    if (errStr) {
      return { success: false, error: errStr };
    }
    return { success: true };
  });

  // Open containing folder in Windows Explorer
  ipcMain.handle('open-folder', async (event, filePath) => {
    if (!filePath || typeof filePath !== 'string') {
      return { success: false, error: 'Invalid file path.' };
    }
    const resolved = path.resolve(filePath);
    if (fs.existsSync(resolved)) {
      if (process.platform === 'win32' && !resolved.includes('"')) {
        const child = spawn('explorer.exe', [`/select,"${resolved}"`], {
          detached: true,
          stdio: 'ignore',
          windowsVerbatimArguments: true,
          windowsHide: false,
          shell: false,
        });
        child.unref();
      } else {
        shell.showItemInFolder(resolved);
      }
      return { success: true };
    }

    const parentDir = path.dirname(resolved);
    if (fs.existsSync(parentDir)) {
      const errStr = await shell.openPath(parentDir);
      if (errStr) {
        return { success: false, error: errStr };
      }
      return { success: true };
    }

    return { success: false, error: 'Containing folder not found.' };
  });

  // App version
  ipcMain.handle('get-app-version', () => {
    return app.getVersion();
  });

  // Check GitHub Releases for newer desktop versions
  ipcMain.handle('check-for-updates', async () => {
    return checkForUpdates(app.getVersion());
  });

  // Download Windows installer update with progress events
  ipcMain.handle('download-update', async (_event, { downloadUrl, assetName } = {}) => {
    try {
      return await downloadUpdate(downloadUrl, assetName, (progress) => {
        const win = typeof getMainWindow === 'function' ? getMainWindow() : null;
        if (win && !win.isDestroyed()) {
          win.webContents.send('update:download-progress', progress);
        }
      });
    } catch (err) {
      return { success: false, error: err.message };
    }
  });

  // Launch downloaded installer and quit running desktop app cleanly
  ipcMain.handle('install-update', async (_event, installerPath) => {
    return installUpdate(installerPath, onInstallQuit);
  });

  // Open trusted GitHub release URL in default browser
  ipcMain.handle('open-external-url', async (_event, url) => {
    if (!isAllowedUpdateUrl(url)) {
      return { success: false, error: 'Untrusted URL.' };
    }
    await shell.openExternal(url);
    return { success: true };
  });
}

