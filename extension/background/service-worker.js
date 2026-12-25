import {
  discoverBackend,
  ExtensionApiClient,
  startLocalBackendViaNativeHost,
} from '../utils/api-client.js';

const CONTEXT_MENU_ID = 'yt-downloader-inspect-url';
let pollTimer = null;
const notifiedCompletedIds = new Set();

function registerContextMenu() {
  chrome.contextMenus.removeAll(() => {
    chrome.contextMenus.create({
      id: CONTEXT_MENU_ID,
      title: 'Download with YT Downloader',
      contexts: ['page', 'link', 'video'],
    });
  });
}

chrome.runtime.onInstalled.addListener(() => {
  registerContextMenu();
});

chrome.runtime.onStartup.addListener(() => {
  registerContextMenu();
  syncDownloadBadge();
});

async function getStoredSettings() {
  return chrome.storage.local.get({
    autoDiscover: true,
    customUrl: '',
    customToken: '',
  });
}

async function ensureBackendConnection() {
  const settings = await getStoredSettings();
  let conn = await discoverBackend(settings);
  if (!conn.online && settings.autoDiscover !== false) {
    try {
      conn = await startLocalBackendViaNativeHost();
    } catch {
      // Native host may not be registered yet
    }
  }
  return conn;
}

async function syncDownloadBadge() {
  try {
    const settings = await getStoredSettings();
    const conn = await discoverBackend(settings);
    if (!conn.online) {
      await chrome.action.setBadgeText({ text: '' });
      return;
    }

    const client = new ExtensionApiClient(conn);
    const tasks = await client.getActiveTasks();
    const active = tasks.filter(
      (t) => t.status !== 'completed' && t.status !== 'failed' && t.status !== 'canceled'
    );

    await chrome.action.setBadgeBackgroundColor({ color: '#18181D' });
    await chrome.action.setBadgeText({
      text: active.length > 0 ? String(active.length) : '',
    });

    for (const task of tasks) {
      if (task.status === 'completed' && !notifiedCompletedIds.has(task.id)) {
        notifiedCompletedIds.add(task.id);
        chrome.notifications.create(`yt_done_${task.id}`, {
          type: 'basic',
          iconUrl: chrome.runtime.getURL('icons/icon128.png'),
          title: 'Download Complete',
          message: task.title || 'Media ready in your downloads folder.',
        });
      }
    }

    if (active.length === 0 && pollTimer) {
      clearInterval(pollTimer);
      pollTimer = null;
    }
  } catch {
    // Ignore transient polling failures
  }
}

function ensureBadgePolling() {
  syncDownloadBadge();
  if (!pollTimer) {
    pollTimer = setInterval(syncDownloadBadge, 2000);
  }
}

chrome.contextMenus.onClicked.addListener(async (info, tab) => {
  if (info.menuItemId !== CONTEXT_MENU_ID) return;
  const targetUrl = info.linkUrl || info.srcUrl || info.pageUrl || tab?.url || '';
  if (!targetUrl) return;

  await chrome.storage.local.set({ pendingInspectUrl: targetUrl });
  try {
    await chrome.action.openPopup();
  } catch {
    // User can click the toolbar icon if openPopup is unavailable in older builds
  }
});

chrome.runtime.onMessage.addListener((message, _sender, sendResponse) => {
  if (message?.type === 'QUEUE_INSPECT_URL' && message.url) {
    chrome.storage.local
      .set({ pendingInspectUrl: message.url })
      .then(async () => {
        try {
          await chrome.action.openPopup();
        } catch {
          // Fallback silently if gesture is restricted
        }
        sendResponse({ ok: true });
      });
    return true;
  }

  if (message?.type === 'START_BACKEND') {
    ensureBackendConnection()
      .then((conn) => sendResponse({ ok: conn.online, conn }))
      .catch((err) => sendResponse({ ok: false, error: err.message }));
    return true;
  }

  if (message?.type === 'DOWNLOAD_STARTED') {
    ensureBadgePolling();
    sendResponse({ ok: true });
    return false;
  }

  if (message?.type === 'SYNC_BADGE') {
    syncDownloadBadge().then(() => sendResponse({ ok: true }));
    return true;
  }

  return false;
});
