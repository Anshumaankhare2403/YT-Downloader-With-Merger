import {
  discoverBackend,
  ExtensionApiClient,
  getDisplayVideoSize,
  isMediaPageUrl,
  pickMatchingAudio,
  startLocalBackendViaNativeHost,
} from '../utils/api-client.js';

const state = {
  api: null,
  online: false,
  metadata: null,
  mode: 'merged',
  selectedFormat: null,
  selectedLanguage: null,
  tasks: [],
  pollTimer: null,
};

const els = {
  statusBtn: document.getElementById('statusBtn'),
  statusDot: document.getElementById('statusDot'),
  statusLabel: document.getElementById('statusLabel'),
  themeToggleBtn: document.getElementById('themeToggleBtn'),
  offlineBanner: document.getElementById('offlineBanner'),
  startBackendBtn: document.getElementById('startBackendBtn'),
  startBackendError: document.getElementById('startBackendError'),
  urlInput: document.getElementById('urlInput'),
  useTabBtn: document.getElementById('useTabBtn'),
  inspectForm: document.getElementById('inspectForm'),
  inspectBtn: document.getElementById('inspectBtn'),
  inspectError: document.getElementById('inspectError'),
  inspectLoading: document.getElementById('inspectLoading'),
  mediaResult: document.getElementById('mediaResult'),
  mediaThumb: document.getElementById('mediaThumb'),
  mediaDuration: document.getElementById('mediaDuration'),
  mediaTitle: document.getElementById('mediaTitle'),
  mediaUploader: document.getElementById('mediaUploader'),
  mp3ToggleRow: document.getElementById('mp3ToggleRow'),
  convertToMp3Check: document.getElementById('convertToMp3Check'),
  qualityHeading: document.getElementById('qualityHeading'),
  combinedNote: document.getElementById('combinedNote'),
  formatsGrid: document.getElementById('formatsGrid'),
  languageSection: document.getElementById('languageSection'),
  audioLangSelect: document.getElementById('audioLangSelect'),
  filenameInput: document.getElementById('filenameInput'),
  downloadBtn: document.getElementById('downloadBtn'),
  downloadsList: document.getElementById('downloadsList'),
  activeCountBadge: document.getElementById('activeCountBadge'),
  autoDiscoverCheck: document.getElementById('autoDiscoverCheck'),
  customConnectionFields: document.getElementById('customConnectionFields'),
  customUrlInput: document.getElementById('customUrlInput'),
  customTokenInput: document.getElementById('customTokenInput'),
  saveConnBtn: document.getElementById('saveConnBtn'),
  connFeedback: document.getElementById('connFeedback'),
  floatingBtnCheck: document.getElementById('floatingBtnCheck'),
};

function escapeHtml(str) {
  return String(str ?? '')
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&#39;');
}

function switchTab(tabName) {
  document.querySelectorAll('.tab-btn').forEach((btn) => {
    btn.classList.toggle('active', btn.dataset.tab === tabName);
  });
  document.querySelectorAll('.tab-panel').forEach((panel) => {
    panel.classList.toggle('active', panel.id === `tab-${tabName}`);
  });
  if (tabName === 'downloads') {
    refreshTasks();
  }
}

async function applyStoredTheme() {
  const { theme = 'dark' } = await chrome.storage.local.get({ theme: 'dark' });
  document.documentElement.setAttribute('data-theme', theme);
}

async function startBackendFromExtension({ fallbackProtocol = false } = {}) {
  els.startBackendBtn.disabled = true;
  els.startBackendBtn.textContent = 'Starting...';
  els.startBackendError.classList.add('hidden');

  try {
    const conn = await startLocalBackendViaNativeHost();
    applyConnectionState(conn);
    return true;
  } catch (err) {
    if (fallbackProtocol) {
      // Fallback: try waking installed Desktop App via ytdownloader:// protocol
      try {
        chrome.tabs.create({ url: 'ytdownloader://start-backend', active: false }, (tab) => {
          if (tab?.id) setTimeout(() => chrome.tabs.remove(tab.id).catch(() => {}), 1500);
        });
        setTimeout(() => connectBackend({ allowAutoStart: false }), 2500);
        els.startBackendError.textContent =
          'Launching installed Desktop Engine... If not installed yet, run: npm run register:extension-host';
      } catch {
        els.startBackendError.textContent =
          `Auto-start requires Native Host once (run: npm run register:extension-host or open YT Downloader Desktop). (${err.message})`;
      }
      els.startBackendError.classList.remove('hidden');
    }
    return false;
  } finally {
    els.startBackendBtn.disabled = false;
    els.startBackendBtn.textContent = 'Start Engine';
  }
}

function applyConnectionState(conn) {
  state.online = conn.online;
  state.api = conn.online ? new ExtensionApiClient(conn) : null;

  els.statusDot.className = `dot ${conn.online ? 'online' : 'offline'}`;
  els.statusLabel.textContent = conn.online
    ? conn.source === 'desktop'
      ? 'Desktop Online'
      : conn.source === 'native-host'
      ? 'Engine Online'
      : 'Local Online'
    : 'Offline';
  els.offlineBanner.classList.toggle('hidden', conn.online);
}

async function connectBackend({ allowAutoStart = true } = {}) {
  els.statusLabel.textContent = 'Checking...';
  const stored = await chrome.storage.local.get({
    autoDiscover: true,
    customUrl: '',
    customToken: '',
    showFloatingButton: true,
  });

  els.autoDiscoverCheck.checked = stored.autoDiscover;
  els.customUrlInput.value = stored.customUrl;
  els.customTokenInput.value = stored.customToken;
  els.floatingBtnCheck.checked = stored.showFloatingButton;
  els.customConnectionFields.classList.toggle('hidden', stored.autoDiscover);

  let conn = await discoverBackend(stored);

  // Automatically start background backend via Native Messaging if offline
  if (!conn.online && stored.autoDiscover && allowAutoStart) {
    els.statusLabel.textContent = 'Starting...';
    try {
      conn = await startLocalBackendViaNativeHost();
    } catch {
      // Native host not registered yet; keep offline banner with Start Engine button
    }
  }

  applyConnectionState(conn);

  if (conn.online) {
    await refreshTasks();
  }
}

async function handleInspect(url) {
  const trimmed = String(url || '').trim();
  if (!trimmed) return;

  els.inspectError.classList.add('hidden');
  if (!state.online || !state.api) {
    els.inspectError.textContent =
      'Engine is offline. Please start YT Downloader desktop app or backend first.';
    els.inspectError.classList.remove('hidden');
    return;
  }

  els.inspectLoading.classList.remove('hidden');
  els.mediaResult.classList.add('hidden');
  els.inspectBtn.disabled = true;

  try {
    const meta = await state.api.inspectMedia(trimmed);
    state.metadata = meta;
    state.selectedLanguage =
      meta.defaultAudioLanguage ||
      meta.audioFormats?.find((a) => a.isOriginalAudio)?.language ||
      meta.audioLanguages?.[0]?.code ||
      null;

    state.selectedFormat =
      state.mode === 'audio' ? meta.audioFormats?.[0] || null : meta.videoFormats?.[0] || null;

    renderMetadata();
    els.mediaResult.classList.remove('hidden');
  } catch (err) {
    els.inspectError.textContent = err.message || 'Inspection failed.';
    els.inspectError.classList.remove('hidden');
  } finally {
    els.inspectLoading.classList.add('hidden');
    els.inspectBtn.disabled = false;
  }
}

function renderMetadata() {
  const meta = state.metadata;
  if (!meta) return;

  els.mediaThumb.src = meta.thumbnail || '../icons/icon128.png';
  els.mediaDuration.textContent = meta.durationFormatted || '0:00';
  els.mediaTitle.textContent = meta.title || 'Untitled Media';
  els.mediaUploader.textContent = meta.uploader || 'Unknown creator';
  els.filenameInput.value = meta.title || '';

  els.mp3ToggleRow.classList.toggle('hidden', state.mode !== 'audio');
  els.combinedNote.classList.toggle('hidden', state.mode !== 'merged');
  els.qualityHeading.textContent =
    state.mode === 'audio' ? 'Select Audio Stream' : 'Available Resolutions';

  renderFormats();
  renderLanguages();
}

function renderFormats() {
  const meta = state.metadata;
  if (!meta) return;

  els.formatsGrid.innerHTML = '';
  let items = [];
  if (state.mode === 'audio') {
    items = meta.audioFormats || [];
  } else {
    const seen = new Set();
    for (const v of meta.videoFormats || []) {
      const key = v.height || v.resolution || v.qualityLabel;
      if (!seen.has(key)) {
        seen.add(key);
        items.push(v);
      }
    }
  }

  for (const fmt of items) {
    const btn = document.createElement('button');
    btn.type = 'button';
    btn.className = `format-card ${state.selectedFormat?.format_id === fmt.format_id ? 'active' : ''}`;

    const sizeStr =
      state.mode === 'audio'
        ? fmt.sizeFormatted || 'Unknown'
        : getDisplayVideoSize(fmt, state.mode, meta, state.selectedLanguage);

    const extBadge =
      state.mode === 'audio' && els.convertToMp3Check.checked
        ? 'MP3'
        : (fmt.ext || '').toUpperCase();
    const codec = state.mode === 'audio' ? fmt.acodec : fmt.vcodec;

    btn.innerHTML = `
      <div class="format-q">${escapeHtml(fmt.qualityLabel || 'Auto')}</div>
      <div class="format-ext">${escapeHtml(extBadge)}${codec && codec !== 'none' ? ` (${escapeHtml(codec.split('.')[0])})` : ''}</div>
      <div class="format-size">${escapeHtml(sizeStr)}</div>
    `;

    btn.addEventListener('click', () => {
      state.selectedFormat = fmt;
      renderFormats();
    });
    els.formatsGrid.appendChild(btn);
  }

  els.downloadBtn.textContent = state.selectedFormat
    ? `Download ${state.selectedFormat.qualityLabel}`
    : 'Download Now';
}

function renderLanguages() {
  const meta = state.metadata;
  if (!meta || state.mode !== 'merged') {
    els.languageSection.classList.add('hidden');
    return;
  }

  const langs = meta.audioLanguages || [];
  if (langs.length === 0) {
    els.languageSection.classList.add('hidden');
    return;
  }

  els.languageSection.classList.remove('hidden');
  els.audioLangSelect.innerHTML = '';
  for (const lang of langs) {
    const opt = document.createElement('option');
    opt.value = lang.code;
    opt.textContent = lang.isOriginal ? `${lang.label} (Original)` : lang.label;
    opt.selected = lang.code === state.selectedLanguage;
    els.audioLangSelect.appendChild(opt);
  }
}

async function startDownloadFromPopup() {
  if (!state.api || !state.metadata || !state.selectedFormat) return;
  els.downloadBtn.disabled = true;

  try {
    const audioMatch =
      state.mode === 'merged'
        ? pickMatchingAudio(
            state.selectedFormat,
            state.metadata.audioFormats || [],
            state.selectedLanguage
          )
        : null;

    await state.api.startDownload({
      url: state.metadata.webpage_url || els.urlInput.value.trim(),
      mode: state.mode,
      videoFormatId: state.mode !== 'audio' ? state.selectedFormat.format_id : null,
      audioFormatId:
        state.mode === 'audio'
          ? state.selectedFormat.format_id
          : state.mode === 'merged'
          ? audioMatch?.format_id || null
          : null,
      customFilename: els.filenameInput.value.trim() || state.metadata.title,
      title: state.metadata.title,
      thumbnail: state.metadata.thumbnail,
      convertToMp3: state.mode === 'audio' ? els.convertToMp3Check.checked : false,
    });

    chrome.runtime.sendMessage({ type: 'DOWNLOAD_STARTED' });
    switchTab('downloads');
  } catch (err) {
    els.inspectError.textContent = err.message || 'Could not start download.';
    els.inspectError.classList.remove('hidden');
  } finally {
    els.downloadBtn.disabled = false;
  }
}

async function refreshTasks() {
  if (!state.online || !state.api) return;
  try {
    const tasks = await state.api.getActiveTasks();
    state.tasks = tasks;
    renderTasks();
  } catch {
    // Ignore transient poll errors
  }
}

function renderTasks() {
  const tasks = state.tasks || [];
  const activeCount = tasks.filter(
    (t) => t.status !== 'completed' && t.status !== 'failed' && t.status !== 'canceled'
  ).length;

  els.activeCountBadge.textContent = String(activeCount);
  els.activeCountBadge.classList.toggle('hidden', activeCount === 0);

  if (tasks.length === 0) {
    els.downloadsList.innerHTML = state.online
      ? `
        <div class="card empty-state">
          <div class="empty-title">No Active Downloads</div>
          <div class="muted">Inspect a media URL on the Downloader tab to start.</div>
        </div>
      `
      : `
        <div class="card empty-state">
          <div class="empty-title">Backend Engine Offline</div>
          <div class="muted" style="margin-bottom:10px;">Start the background yt-dlp + FFmpeg engine automatically.</div>
          <button id="downloadsStartEngineBtn" class="btn primary small" type="button">Start Engine</button>
        </div>
      `;
    const btn = document.getElementById('downloadsStartEngineBtn');
    if (btn) {
      btn.addEventListener('click', () => startBackendFromExtension({ fallbackProtocol: true }));
    }
    return;
  }

  els.downloadsList.innerHTML = '';
  for (const task of tasks) {
    const isCompleted = task.status === 'completed';
    const isFailed = task.status === 'failed';
    const isCanceled = task.status === 'canceled';
    const isConverting = task.status === 'merging';
    const isSaving = task.status === 'verifying';
    const isActive = !isCompleted && !isFailed && !isCanceled;
    const hasConvert = task.mode === 'merged' || task.convertToMp3 || isConverting;

    const badgeText = isCompleted
      ? 'Finished'
      : isFailed
      ? 'Failed'
      : isCanceled
      ? 'Canceled'
      : isConverting
      ? 'Converting'
      : isSaving
      ? 'Saving'
      : 'Downloading';

    const badgeClass = isCompleted
      ? 'completed'
      : isFailed
      ? 'failed'
      : isConverting
      ? 'converting'
      : isSaving
      ? 'saving'
      : '';

    const card = document.createElement('div');
    card.className = `card task-card ${isConverting ? 'converting' : ''}`;

    const pipelineHtml = isActive
      ? `
        <div class="pipeline">
          <span class="pipe-step ${isConverting || isSaving ? 'done' : 'active'}">Download</span>
          ${hasConvert ? `<span>›</span><span class="pipe-step ${isSaving ? 'done' : isConverting ? 'converting' : ''}">Convert</span>` : ''}
          <span>›</span>
          <span class="pipe-step ${isSaving ? 'active' : ''}">Save</span>
        </div>
      `
      : '';

    const footerStat = isConverting
      ? 'Converting & merging streams'
      : isSaving
      ? 'Verifying output file'
      : task.speedFormatted
      ? `Speed: ${task.speedFormatted}`
      : '';

    card.innerHTML = `
      <div class="task-top">
        <span class="stage-badge ${badgeClass}">${badgeText}</span>
        <span class="muted">${escapeHtml(task.phase || '')}</span>
      </div>
      <div style="font-weight:700;font-size:13px;">${escapeHtml(task.title || 'Media Download')}</div>
      ${pipelineHtml}
      ${
        !isCompleted
          ? `
            <div class="progress-track">
              <div class="progress-fill ${badgeClass}" style="width:${Math.min(100, Math.max(0, task.progress || 0))}%"></div>
            </div>
            <div class="task-top">
              <span class="mono" style="font-weight:800;font-size:11px;">${Number(task.progress) || 0}%</span>
              <span class="muted">${escapeHtml(footerStat)}</span>
            </div>
          `
          : ''
      }
      ${task.error ? `<div class="small-text" style="color:var(--crimson);">Error: ${escapeHtml(task.error)}</div>` : ''}
      <div class="task-actions"></div>
    `;

    const actions = card.querySelector('.task-actions');
    if (isActive) {
      const cancelBtn = document.createElement('button');
      cancelBtn.className = 'btn secondary small';
      cancelBtn.textContent = 'Cancel';
      cancelBtn.addEventListener('click', async () => {
        await state.api?.cancelTask(task.id);
        await refreshTasks();
      });
      actions.appendChild(cancelBtn);
    } else if (isCompleted && task.outputPath) {
      const openBtn = document.createElement('button');
      openBtn.className = 'btn primary small';
      openBtn.textContent = 'Open File';
      openBtn.addEventListener('click', () => state.api?.openFile(task.outputPath));

      const folderBtn = document.createElement('button');
      folderBtn.className = 'btn secondary small';
      folderBtn.textContent = 'Show in Folder';
      folderBtn.addEventListener('click', () => state.api?.showInFolder(task.outputPath));

      actions.appendChild(openBtn);
      actions.appendChild(folderBtn);
    }

    els.downloadsList.appendChild(card);
  }
}

async function init() {
  await applyStoredTheme();
  await connectBackend();

  document.querySelectorAll('.tab-btn').forEach((btn) => {
    btn.addEventListener('click', () => switchTab(btn.dataset.tab));
  });

  els.themeToggleBtn.addEventListener('click', async () => {
    const next =
      document.documentElement.getAttribute('data-theme') === 'dark' ? 'light' : 'dark';
    document.documentElement.setAttribute('data-theme', next);
    await chrome.storage.local.set({ theme: next });
  });

  els.statusBtn.addEventListener('click', () => connectBackend({ allowAutoStart: true }));
  els.startBackendBtn.addEventListener('click', () =>
    startBackendFromExtension({ fallbackProtocol: true })
  );

  els.useTabBtn.addEventListener('click', async () => {
    const [tab] = await chrome.tabs.query({ active: true, currentWindow: true });
    if (tab?.url) {
      els.urlInput.value = tab.url;
    }
  });

  els.inspectForm.addEventListener('submit', (e) => {
    e.preventDefault();
    handleInspect(els.urlInput.value);
  });

  document.querySelectorAll('.mode-btn').forEach((btn) => {
    btn.addEventListener('click', () => {
      state.mode = btn.dataset.mode;
      document.querySelectorAll('.mode-btn').forEach((b) => b.classList.toggle('active', b === btn));
      if (state.metadata) {
        state.selectedFormat =
          state.mode === 'audio'
            ? state.metadata.audioFormats?.[0] || null
            : state.metadata.videoFormats?.[0] || null;
        renderMetadata();
      }
    });
  });

  els.convertToMp3Check.addEventListener('change', renderFormats);
  els.audioLangSelect.addEventListener('change', (e) => {
    state.selectedLanguage = e.target.value;
    renderFormats();
  });
  els.downloadBtn.addEventListener('click', startDownloadFromPopup);

  els.autoDiscoverCheck.addEventListener('change', (e) => {
    els.customConnectionFields.classList.toggle('hidden', e.target.checked);
  });

  els.saveConnBtn.addEventListener('click', async () => {
    await chrome.storage.local.set({
      autoDiscover: els.autoDiscoverCheck.checked,
      customUrl: els.customUrlInput.value.trim(),
      customToken: els.customTokenInput.value.trim(),
    });
    await connectBackend();
    els.connFeedback.textContent = state.online
      ? 'Connected to YT Downloader engine!'
      : 'Could not reach engine. Make sure Desktop app or backend is running.';
  });

  els.floatingBtnCheck.addEventListener('change', async (e) => {
    await chrome.storage.local.set({ showFloatingButton: e.target.checked });
  });

  // Check if queued via context menu or floating page button; otherwise prefill current supported tab
  const { pendingInspectUrl } = await chrome.storage.local.get({ pendingInspectUrl: '' });
  if (pendingInspectUrl) {
    await chrome.storage.local.remove('pendingInspectUrl');
    els.urlInput.value = pendingInspectUrl;
    if (state.online) {
      await handleInspect(pendingInspectUrl);
    }
  } else {
    const [activeTab] = await chrome.tabs.query({ active: true, currentWindow: true });
    if (activeTab?.url && isMediaPageUrl(activeTab.url)) {
      els.urlInput.value = activeTab.url;
    }
  }

  state.pollTimer = setInterval(refreshTasks, 1000);
}

init();
