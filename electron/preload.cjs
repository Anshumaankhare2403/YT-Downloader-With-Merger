/**
 * electron/preload.cjs
 * Secure preload script with strict Context Isolation.
 * Exposes a minimal, validated IPC interface to the React frontend.
 */

const { contextBridge, ipcRenderer } = require('electron');

contextBridge.exposeInMainWorld('electronAPI', {
  getBackendInfo: () => ipcRenderer.invoke('get-backend-info'),
  selectFolder: () => ipcRenderer.invoke('select-folder'),
  openFile: (filePath) => ipcRenderer.invoke('open-file', filePath),
  openFolder: (filePath) => ipcRenderer.invoke('open-folder', filePath),
  getAppVersion: () => ipcRenderer.invoke('get-app-version'),
  checkForUpdates: () => ipcRenderer.invoke('check-for-updates'),
  downloadUpdate: (payload) => ipcRenderer.invoke('download-update', payload),
  installUpdate: (installerPath) => ipcRenderer.invoke('install-update', installerPath),
  openExternalUrl: (url) => ipcRenderer.invoke('open-external-url', url),
  onUpdateProgress: (callback) => {
    const listener = (_event, data) => callback(data);
    ipcRenderer.on('update:download-progress', listener);
    return () => ipcRenderer.removeListener('update:download-progress', listener);
  },
});
