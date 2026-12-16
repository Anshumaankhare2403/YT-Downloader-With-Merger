import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'models/media_models.dart';
import 'pages/downloader_page.dart';
import 'pages/downloads_page.dart';
import 'pages/history_page.dart';
import 'pages/settings_page.dart';
import 'services/api_service.dart';
import 'theme/app_theme.dart';
import 'widgets/splash_screen.dart';

const String kAppVersion = '1.3.3';

void main() {
  runApp(const YtDownloaderApp());
}

class YtDownloaderApp extends StatefulWidget {
  final bool skipSplashDelay;

  const YtDownloaderApp({super.key, this.skipSplashDelay = false});

  @override
  State<YtDownloaderApp> createState() => _YtDownloaderAppState();
}

class _YtDownloaderAppState extends State<YtDownloaderApp> {
  final ApiService _api = ApiService();

  bool _isInitializing = true;
  bool _isDarkMode = true;
  bool _isBackendReady = false;
  int _tabIndex = 0;

  String _serverUrl = 'http://10.0.2.2:5000';
  String _sessionToken = '';

  List<DownloadTask> _tasks = [];
  List<HistoryItem> _history = [];
  final Set<String> _savingTaskIds = {};

  @override
  void initState() {
    super.initState();
    _bootstrap();
  }

  @override
  void dispose() {
    _api.disconnectSocket();
    super.dispose();
  }

  Future<void> _bootstrap() async {
    final started = DateTime.now();
    try {
      final prefs = await SharedPreferences.getInstance();
      _serverUrl = prefs.getString('yt_server_url') ?? 'http://10.0.2.2:5000';
      _sessionToken = prefs.getString('yt_session_token') ?? '';
      _isDarkMode = prefs.getBool('yt_dark_mode') ?? true;

      _api.baseUrl = _serverUrl;
      _api.sessionToken = _sessionToken;

      await _connectAndSync();
    } catch (_) {
      // Allow UI to load even if backend is offline
    } finally {
      if (!widget.skipSplashDelay) {
        final elapsed = DateTime.now().difference(started).inMilliseconds;
        final remaining = 2500 - elapsed;
        if (remaining > 0) {
          await Future.delayed(Duration(milliseconds: remaining));
        }
      }
      if (mounted) {
        setState(() => _isInitializing = false);
      }
    }
  }

  Future<void> _connectAndSync() async {
    final healthy = await _api.checkHealth();
    if (mounted) {
      setState(() => _isBackendReady = healthy);
    }

    if (healthy) {
      try {
        final active = await _api.getActiveDownloads();
        final hist = await _api.getDownloadHistory();
        if (mounted) {
          setState(() {
            _tasks = active;
            _history = hist;
          });
        }
      } catch (_) {}
    }

    _api.connectSocket(
      onConnectionChanged: (connected) {
        if (mounted) {
          setState(() => _isBackendReady = connected);
        }
      },
      onSnapshot: (snapshot) {
        if (mounted) {
          setState(() => _tasks = snapshot);
        }
      },
      onProgress: (updated) {
        if (!mounted) return;
        setState(() {
          _tasks = _upsertTask(_tasks, updated);
        });
        if (updated.isCompleted || updated.isFailed) {
          _api.getDownloadHistory().then((hist) {
            if (mounted) setState(() => _history = hist);
          }).catchError((_) {});
        }
      },
    );
  }

  List<DownloadTask> _upsertTask(
    List<DownloadTask> list,
    DownloadTask incoming, {
    bool preferExistingProgress = false,
  }) {
    final idx = list.indexWhere((t) => t.id == incoming.id);
    if (idx >= 0) {
      final copy = List<DownloadTask>.from(list);
      final existing = copy[idx];
      if (preferExistingProgress &&
          (existing.progress > incoming.progress || existing.status != 'queued')) {
        copy[idx] = incoming.mergeWith(existing);
      } else {
        copy[idx] = existing.mergeWith(incoming);
      }
      return copy;
    }
    return [incoming, ...list];
  }

  Future<void> _saveConnection(String url, String token) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('yt_server_url', url);
    await prefs.setString('yt_session_token', token);
    setState(() {
      _serverUrl = url;
      _sessionToken = token;
      _api.baseUrl = url;
      _api.sessionToken = token;
    });
    await _connectAndSync();
  }

  Future<void> _toggleTheme(bool isDark) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('yt_dark_mode', isDark);
    setState(() => _isDarkMode = isDark);
  }

  Future<void> _cancelTask(String taskId) async {
    try {
      await _api.cancelDownload(taskId);
      setState(() {
        _tasks = _tasks
            .map((t) => t.id == taskId
                ? DownloadTask(
                    id: t.id,
                    title: t.title,
                    status: 'canceled',
                    phase: 'Canceled by user',
                    progress: 0,
                  )
                : t)
            .toList();
      });
    } catch (_) {}
  }

  Future<void> _retryTask(DownloadTask task) async {
    if (task.url.isEmpty) return;
    try {
      final newTask = await _api.startDownload(
        url: task.url,
        mode: task.mode,
        videoFormatId: task.videoFormatId,
        audioFormatId: task.audioFormatId,
        customFilename: task.title,
        convertToMp3: task.convertToMp3,
      );
      setState(() {
        _tasks = _upsertTask(_tasks, newTask, preferExistingProgress: true);
      });
    } catch (_) {}
  }

  Future<void> _saveFileToPhone(String id, String fileName, ScaffoldMessengerState messenger) async {
    setState(() => _savingTaskIds.add(id));
    try {
      final savedPath = await _api.saveFileToDevice(id, fileName);
      messenger.showSnackBar(
        SnackBar(content: Text('Saved to: $savedPath')),
      );
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text('Save failed: ${e.toString().replaceFirst('Exception: ', '')}')),
      );
    } finally {
      if (mounted) {
        setState(() => _savingTaskIds.remove(id));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final activeCount = _tasks.where((t) => t.isActive).length;

    return MaterialApp(
      title: 'YT Downloader',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: _isDarkMode ? ThemeMode.dark : ThemeMode.light,
      home: _isInitializing
          ? const SplashScreen(version: kAppVersion)
          : Builder(
              builder: (context) {
                final messenger = ScaffoldMessenger.of(context);
                final isDark = Theme.of(context).brightness == Brightness.dark;
                final text = isDark ? AppColors.inkText : AppColors.canvasText;
                final muted = isDark ? AppColors.inkMuted : AppColors.canvasMuted;
                final border = isDark ? AppColors.inkBorder : AppColors.canvasBorder;

                return Scaffold(
                  appBar: AppBar(
                    titleSpacing: 16,
                    bottom: PreferredSize(
                      preferredSize: const Size.fromHeight(1),
                      child: Divider(height: 1, color: border),
                    ),
                    title: Row(
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          padding: const EdgeInsets.all(3),
                          decoration: BoxDecoration(
                            color: AppColors.canvasBg,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: border),
                          ),
                          child: Image.asset('assets/logo-original.png'),
                        ),
                        const SizedBox(width: 10),
                        RichText(
                          text: TextSpan(
                            style: TextStyle(fontSize: 17, color: text),
                            children: [
                              const TextSpan(
                                text: 'YT ',
                                style: TextStyle(fontWeight: FontWeight.w900),
                              ),
                              TextSpan(
                                text: 'Downloader',
                                style: TextStyle(
                                  fontWeight: FontWeight.w300,
                                  color: muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    actions: [
                      Container(
                        margin: const EdgeInsets.only(right: 8),
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: isDark ? AppColors.inkCard : AppColors.canvasCard,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: border),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 7,
                              height: 7,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: _isBackendReady
                                    ? AppColors.emerald
                                    : AppColors.amber,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              _isBackendReady ? 'Online' : 'Offline',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: muted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        onPressed: () => _toggleTheme(!_isDarkMode),
                        icon: Icon(
                          _isDarkMode
                              ? Icons.wb_sunny_outlined
                              : Icons.dark_mode_outlined,
                          size: 20,
                        ),
                      ),
                    ],
                  ),
                  body: IndexedStack(
                    index: _tabIndex,
                    children: [
                      DownloaderPage(
                        api: _api,
                        onDownloadStarted: (task) {
                          setState(() {
                            _tasks = _upsertTask(_tasks, task, preferExistingProgress: true);
                            _tabIndex = 1;
                          });
                        },
                      ),
                      DownloadsPage(
                        tasks: _tasks,
                        savingTaskIds: _savingTaskIds,
                        onCancelTask: _cancelTask,
                        onRetryTask: _retryTask,
                        onSaveToPhone: (task) => _saveFileToPhone(
                          task.id,
                          task.outputPath?.split(RegExp(r'[\\/]')).last ?? '${task.title}.mp4',
                          messenger,
                        ),
                      ),
                      HistoryPage(
                        history: _history,
                        onDeleteItem: (id) async {
                          final updated = await _api.deleteHistoryItem(id);
                          if (mounted) setState(() => _history = updated);
                        },
                        onClearHistory: () async {
                          final updated = await _api.clearDownloadHistory();
                          if (mounted) setState(() => _history = updated);
                        },
                        onSaveToPhone: (item) => _saveFileToPhone(
                          item.id,
                          item.fileName ?? '${item.title}.mp4',
                          messenger,
                        ),
                      ),
                      SettingsPage(
                        serverUrl: _serverUrl,
                        sessionToken: _sessionToken,
                        isDarkMode: _isDarkMode,
                        appVersion: kAppVersion,
                        api: _api,
                        onSaveConnection: _saveConnection,
                        onToggleTheme: _toggleTheme,
                      ),
                    ],
                  ),
                  bottomNavigationBar: NavigationBar(
                    selectedIndex: _tabIndex,
                    onDestinationSelected: (i) => setState(() => _tabIndex = i),
                    backgroundColor: isDark ? AppColors.inkCard : AppColors.canvasCard,
                    destinations: [
                      const NavigationDestination(
                        icon: Icon(Icons.play_circle_outline_rounded),
                        selectedIcon: Icon(Icons.play_circle_rounded),
                        label: 'Downloader',
                      ),
                      NavigationDestination(
                        icon: Badge(
                          isLabelVisible: activeCount > 0,
                          label: Text('$activeCount'),
                          child: const Icon(Icons.download_outlined),
                        ),
                        selectedIcon: Badge(
                          isLabelVisible: activeCount > 0,
                          label: Text('$activeCount'),
                          child: const Icon(Icons.download_rounded),
                        ),
                        label: 'Downloads',
                      ),
                      const NavigationDestination(
                        icon: Icon(Icons.history_rounded),
                        label: 'History',
                      ),
                      const NavigationDestination(
                        icon: Icon(Icons.settings_outlined),
                        selectedIcon: Icon(Icons.settings_rounded),
                        label: 'Settings',
                      ),
                    ],
                  ),
                );
              },
            ),
    );
  }
}
