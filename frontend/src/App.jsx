import React, { useState, useEffect } from 'react';
import Navbar from './components/Navbar.jsx';
import Home from './pages/Home.jsx';
import Downloads from './pages/Downloads.jsx';
import Settings from './pages/Settings.jsx';
import DownloadHistory from './components/DownloadHistory.jsx';
import { AppLoadingScreen } from './components/LoadingScreen.jsx';
import {
  getSocket,
  getActiveDownloads,
  getDownloadHistory,
  getSettings,
  cancelDownload,
  deleteHistoryItem,
  clearDownloadHistory,
  startDownload,
} from './services/api.js';

function upsertTask(prev, incoming, preferExistingProgress = false) {
  const index = prev.findIndex((t) => t.id === incoming.id);
  if (index >= 0) {
    const existing = prev[index];
    const copy = [...prev];
    if (preferExistingProgress && (existing.progress > (incoming.progress || 0) || existing.status !== 'queued')) {
      copy[index] = { ...incoming, ...existing };
    } else {
      copy[index] = { ...existing, ...incoming };
    }
    return copy;
  }
  return [incoming, ...prev];
}

export default function App() {
  const [activeTab, setActiveTab] = useState('home');
  const [tasks, setTasks] = useState([]);
  const [history, setHistory] = useState([]);
  const [settings, setSettings] = useState(null);
  const [isInitializing, setIsInitializing] = useState(true);
  const [isBackendReady, setIsBackendReady] = useState(false);
  const [theme, setTheme] = useState(() => {
    return localStorage.getItem('yt_theme') || 'dark';
  });

  // Apply theme class to document root
  useEffect(() => {
    if (theme === 'dark') {
      document.documentElement.classList.add('dark');
    } else {
      document.documentElement.classList.remove('dark');
    }
  }, [theme]);

  // Load initial settings, downloads, and connect WebSocket
  useEffect(() => {
    let isCancelled = false;
    let socket = null;
    let loadingTimer = null;
    const minSplashMs = 2500;
    const startedAt = Date.now();

    const handleConnect = () => {
      if (!isCancelled) setIsBackendReady(true);
    };

    const handleDisconnect = () => {
      if (!isCancelled) setIsBackendReady(false);
    };

    const handleSnapshot = (snapshot) => {
      if (!isCancelled) setTasks(snapshot);
    };

    const handleProgress = (updatedTask) => {
      if (isCancelled) return;
      setTasks((prev) => upsertTask(prev, updatedTask));

      // If task completed or failed, refresh history
      if (updatedTask.status === 'completed' || updatedTask.status === 'failed') {
        getDownloadHistory().then((items) => {
          if (!isCancelled) setHistory(items);
        }).catch(console.warn);
      }
    };

    async function init() {
      try {
        const loadedSettings = await getSettings();
        if (isCancelled) return;
        setSettings(loadedSettings);
        if (loadedSettings.theme && !localStorage.getItem('yt_theme')) {
          setTheme(loadedSettings.theme);
        }

        const loadedHistory = await getDownloadHistory();
        if (isCancelled) return;
        setHistory(loadedHistory);

        const initialTasks = await getActiveDownloads();
        if (isCancelled) return;
        setTasks(initialTasks);
        setIsBackendReady(true);

        socket = await getSocket();
        if (isCancelled) return;

        socket.on('connect', handleConnect);
        socket.on('disconnect', handleDisconnect);
        socket.on('download:snapshot', handleSnapshot);
        socket.on('download:progress', handleProgress);
      } catch (err) {
        console.warn('Initial data load warning:', err.message);
      } finally {
        if (!isCancelled) {
          const remaining = Math.max(0, minSplashMs - (Date.now() - startedAt));
          loadingTimer = setTimeout(() => {
            if (!isCancelled) {
              setIsInitializing(false);
            }
          }, remaining);
        }
      }
    }

    init();

    return () => {
      isCancelled = true;
      if (loadingTimer) {
        clearTimeout(loadingTimer);
      }
      if (socket) {
        socket.off('connect', handleConnect);
        socket.off('disconnect', handleDisconnect);
        socket.off('download:snapshot', handleSnapshot);
        socket.off('download:progress', handleProgress);
        socket.disconnect();
      }
    };
  }, []);

  const toggleTheme = () => {
    const next = theme === 'dark' ? 'light' : 'dark';
    setTheme(next);
    localStorage.setItem('yt_theme', next);
    if (next === 'dark') {
      document.documentElement.classList.add('dark');
    } else {
      document.documentElement.classList.remove('dark');
    }
  };

  const handleCancelTask = async (taskId) => {
    try {
      await cancelDownload(taskId);
      setTasks((prev) =>
        prev.map((t) => (t.id === taskId ? { ...t, status: 'canceled', phase: 'Canceled' } : t))
      );
    } catch (e) {
      console.warn('Failed to cancel task:', e);
    }
  };

  const handleRetryTask = async (task) => {
    try {
      const newTask = await startDownload({
        url: task.url,
        mode: task.mode,
        videoFormatId: task.videoFormatId,
        audioFormatId: task.audioFormatId,
        customFilename: task.title,
        convertToMp3: task.convertToMp3,
        outputDirectory: task.outputDirectory,
      });
      setTasks((prev) => upsertTask(prev, newTask, true));
    } catch (e) {
      console.error('Retry failed:', e);
    }
  };

  const handleDeleteHistoryItem = async (id) => {
    try {
      const updated = await deleteHistoryItem(id);
      setHistory(updated);
    } catch (e) {
      console.warn('Delete history item failed:', e);
    }
  };

  const handleClearHistory = async () => {
    try {
      const updated = await clearDownloadHistory();
      setHistory(updated);
    } catch (e) {
      console.warn('Clear history failed:', e);
    }
  };

  const activeCount = tasks.filter(
    (t) => t.status !== 'completed' && t.status !== 'failed' && t.status !== 'canceled'
  ).length;

  if (isInitializing) {
    return <AppLoadingScreen />;
  }

  return (
    <div className="min-h-screen flex flex-col bg-[#F6F4F0] text-zinc-900 dark:bg-[#09090B] dark:text-zinc-100 transition-colors duration-200 font-sans antialiased">
      {/* Top Navigation */}
      <Navbar
        activeTab={activeTab}
        setActiveTab={setActiveTab}
        activeDownloadsCount={activeCount}
        isBackendReady={isBackendReady}
        theme={theme}
        toggleTheme={toggleTheme}
      />

      {/* Main Content Area */}
      <main className="flex-1 max-w-7xl w-full mx-auto px-4 sm:px-6 lg:px-8 py-6">
        {activeTab === 'home' && (
          <Home
            onDownloadStarted={(task) => setTasks((prev) => upsertTask(prev, task, true))}
            setActiveTab={setActiveTab}
            settings={settings}
          />
        )}

        {activeTab === 'downloads' && (
          <Downloads
            tasks={tasks}
            onCancelTask={handleCancelTask}
            onRetryTask={handleRetryTask}
          />
        )}

        {activeTab === 'history' && (
          <div className="max-w-5xl mx-auto py-4">
            <DownloadHistory
              history={history}
              onDeleteItem={handleDeleteHistoryItem}
              onClearHistory={handleClearHistory}
            />
          </div>
        )}

        {activeTab === 'settings' && (
          <Settings
            settings={settings}
            onSettingsUpdated={setSettings}
          />
        )}
      </main>

      {/* Footer */}
      <footer className="border-t border-[#E4DFD5] dark:border-[#222226] bg-[#F6F4F0]/80 dark:bg-[#09090B]/80 py-3 text-center text-xs text-zinc-500 dark:text-zinc-500 transition-colors">
        <p>
          YT Downloader • Self-Contained Desktop Application • Powered by yt-dlp & FFmpeg
        </p>
      </footer>
    </div>
  );
}
