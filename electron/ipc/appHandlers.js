/**
 * electron/ipc/appHandlers.js
 * IPC handlers for native dialogs, shell operations, and app info.
 */

import { ipcMain, dialog, shell, app } from 'electron';
import { spawn } from 'child_process';
import fs from 'fs';
import path from 'path';

export function registerAppHandlers(backendLifecycle) {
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
}

