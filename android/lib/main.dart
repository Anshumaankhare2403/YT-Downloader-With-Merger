import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'config/update_config.dart';
import 'models/app_update_model.dart';
import 'models/media_models.dart';
import 'pages/downloader_page.dart';
import 'pages/downloads_page.dart';
import 'pages/history_page.dart';
import 'pages/settings_page.dart';
import 'screens/update_screen.dart';
import 'services/api_service.dart';
import 'services/apk_download_service.dart';
import 'services/github_update_service.dart';
import 'services/local_engine_service.dart';
import 'services/notification_service.dart';
import 'theme/app_theme.dart';
import 'widgets/splash_screen.dart';
import 'widgets/update_dialog.dart';

const String kAppVersion = '1.4.3';

void main() {
  runApp(const YtDownloaderApp());
}

class YtDownloaderApp extends StatefulWidget {
  final bool skipSplashDelay;
  final bool enableAutoUpdateChecks;
  final GitHubUpdateService? updateService;
  final ApkDownloadService? apkDownloadService;
  final NotificationService? notificationService;

  const YtDownloaderApp({
    super.key,
    this.skipSplashDelay = false,
    this.enableAutoUpdateChecks = true,
    this.updateService,
    this.apkDownloadService,
    this.notificationService,
  });

  @override
  State<YtDownloaderApp> createState() => _YtDownloaderAppState();
}

class _YtDownloaderAppState extends State<YtDownloaderApp>
    with WidgetsBindingObserver {
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  final ApiService _api = ApiService();
  final LocalEngineService _localEngine = LocalEngineService();

  late final GitHubUpdateService _updateService;
  late final ApkDownloadService _apkDownloadService;
  late final NotificationService _notificationService;
  Timer? _periodicUpdateTimer;
  bool _isCheckingUpdates = false;
  AppUpdateInfo? _latestUpdateInfo;
  String? _promptedOptionalVersion;

  bool _isInitializing = true;
  bool _isDarkMode = true;
  bool _useLocalEngine = true;
  bool _isEngineOnline = true;
  int _tabIndex = 0;

  String _serverUrl = 'http://10.0.2.2:5000';
  String _sessionToken = '';

  List<DownloadTask> _tasks = [];
  List<HistoryItem> _history = [];
  final Set<String> _savingTaskIds = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _updateService = widget.updateService ?? GitHubUpdateService();
    _apkDownloadService = widget.apkDownloadService ?? ApkDownloadService();
    _notificationService = widget.notificationService ?? NotificationService();
    _notificationService.setOnOpenUpdateScreen(_openUpdateScreen);
    _bootstrap();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _periodicUpdateTimer?.cancel();
    _api.disconnectSocket();
    _localEngine.dispose();
    if (widget.updateService == null) {
      _updateService.dispose();
    }
    if (widget.apkDownloadService == null) {
      _apkDownloadService.dispose();
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        !_isInitializing &&
        widget.enableAutoUpdateChecks) {
      unawaited(_checkForAppUpdate(forceRefresh: false));
    }
  }

  Future<void> _bootstrap() async {
    final started = DateTime.now();
    try {
      final prefs = await SharedPreferences.getInstance();
      _useLocalEngine = prefs.getBool('yt_use_local_engine') ?? true;
      _serverUrl = prefs.getString('yt_server_url') ?? 'http://10.0.2.2:5000';
      _sessionToken = prefs.getString('yt_session_token') ?? '';
      _isDarkMode = prefs.getBool('yt_dark_mode') ?? true;

      _api.baseUrl = _serverUrl;
      _api.sessionToken = _sessionToken;

      if (widget.enableAutoUpdateChecks) {
        await _notificationService.initialize(
          onOpenUpdateScreen: _openUpdateScreen,
        );
      }

      await _connectAndSync();
    } catch (_) {
      // Allow UI to load cleanly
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
      if (widget.enableAutoUpdateChecks && mounted) {
        if (_notificationService.pendingOpenFromColdLaunch) {
          _notificationService.clearPendingColdLaunch();
          WidgetsBinding.instance.addPostFrameCallback((_) => _openUpdateScreen());
        }
        unawaited(_checkForAppUpdate(forceRefresh: false));
        _periodicUpdateTimer ??= Timer.periodic(
          UpdateConfig.foregroundPeriodicInterval,
          (_) => unawaited(_checkForAppUpdate(forceRefresh: false)),
        );
      }
    }
  }

  Future<void> _checkForAppUpdate({bool forceRefresh = false}) async {
    if (_isCheckingUpdates) return;
    _isCheckingUpdates = true;
    try {
      final info = await _updateService.checkForUpdates(forceRefresh: forceRefresh);
      if (!mounted) return;
      setState(() => _latestUpdateInfo = info);

      if (!info.isUpdateAvailable) return;

      await _notificationService.notifyUpdateAvailable(
        latestVersion: info.latestVersion,
      );

      if (!mounted || info.isMandatory) return;

      if (_promptedOptionalVersion == info.latestVersion) return;
      _promptedOptionalVersion = info.latestVersion;

      WidgetsBinding.instance.addPostFrameCallback((_) async {
        final navCtx = _navigatorKey.currentContext;
        if (navCtx == null || !navCtx.mounted) return;
        final shouldUpdate = await OptionalUpdateDialog.show(
          navCtx,
          updateInfo: info,
        );
        if (shouldUpdate == true) {
          _openUpdateScreen(autoStartDownload: true);
        }
      });
    } catch (_) {
      // Keep startup and resume non-blocking if update check fails
    } finally {
      _isCheckingUpdates = false;
    }
  }

  void _openUpdateScreen({bool autoStartDownload = false}) {
    final nav = _navigatorKey.currentState;
    if (nav == null) return;
    nav.push(
      MaterialPageRoute(
        builder: (_) => UpdateScreen(
          initialInfo: _latestUpdateInfo,
          updateService: _updateService,
          downloadService: _apkDownloadService,
          autoStartDownload: autoStartDownload,
        ),
      ),
    );
  }

  Future<void> _loadLocalHistory() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('yt_local_history');
    if (raw == null || raw.isEmpty) {
      if (mounted) setState(() => _history = []);
      return;
    }
    try {
      final decoded = jsonDecode(raw) as List;
      final items = decoded
          .whereType<Map<String, dynamic>>()
          .map(HistoryItem.fromJson)
          .toList();
      if (mounted) setState(() => _history = items);
    } catch (_) {}
  }

  Future<void> _saveLocalHistory(List<HistoryItem> items) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      'yt_local_history',
      jsonEncode(items.take(100).map((e) => e.toJson()).toList()),
    );
  }

  Future<void> _connectAndSync() async {
    if (_useLocalEngine) {
      _api.disconnectSocket();
      await _loadLocalHistory();
      final online = await _localEngine.checkOnline();
      if (mounted) {
        setState(() => _isEngineOnline = online);
      }
      return;
    }

    final healthy = await _api.checkHealth();
    if (mounted) {
      setState(() => _isEngineOnline = healthy);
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
        if (mounted && !_useLocalEngine) {
          setState(() => _isEngineOnline = connected);
        }
      },
      onSnapshot: (snapshot) {
        if (mounted && !_useLocalEngine) {
          setState(() => _tasks = snapshot);
        }
      },
      onProgress: (updated) {
        if (!mounted || _useLocalEngine) return;
        setState(() {
          _tasks = _upsertTask(_tasks, updated);
        });
        if (updated.isCompleted || updated.isFailed) {
          _api.getDownloadHistory().then((hist) {
            if (mounted && !_useLocalEngine) setState(() => _history = hist);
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

  Future<void> _changeEngineMode(bool useLocal) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('yt_use_local_engine', useLocal);
    setState(() {
      _useLocalEngine = useLocal;
      _tasks = [];
    });
    await _connectAndSync();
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

  Future<DownloadTask> _startLocalDownload(DownloadTask task) async {
    final finished = await _localEngine.executeDownload(
      initialTask: task,
      onProgress: (updated) {
        if (!mounted) return;
        setState(() {
          _tasks = _upsertTask(_tasks, updated);
        });
      },
    );

    if (finished.isCompleted || finished.isFailed) {
      final entry = HistoryItem(
        id: finished.id,
        title: finished.title,
        mode: finished.mode,
        resolution: finished.mode == 'audio' ? 'Audio' : 'HD/Auto',
        outputPath: finished.outputPath,
        fileName: '${finished.title}.${finished.mode == 'audio' ? 'm4a' : 'mp4'}',
        fileSizeFormatted: finished.totalBytes > 0
            ? '${(finished.totalBytes / (1024 * 1024)).toStringAsFixed(2)} MB'
            : 'Saved',
        completedAt: DateTime.now().toIso8601String(),
        status: finished.status,
      );
      final nextHistory = [entry, ..._history];
      if (mounted) setState(() => _history = nextHistory);
      await _saveLocalHistory(nextHistory);
    }

    return finished;
  }

  Future<void> _cancelTask(String taskId) async {
    if (_useLocalEngine) {
      _localEngine.cancelTask(taskId);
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
      return;
    }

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
    if (_useLocalEngine) {
      final restarted = DownloadTask(
        id: 'task_${DateTime.now().millisecondsSinceEpoch}',
        url: task.url,
        mode: task.mode,
        videoFormatId: task.videoFormatId,
        audioFormatId: task.audioFormatId,
        convertToMp3: false,
        status: 'queued',
        phase: 'Retrying on-device...',
        progress: 0,
        title: task.title,
      );
      setState(() {
        _tasks = _upsertTask(_tasks, restarted, preferExistingProgress: true);
      });
      unawaited(_startLocalDownload(restarted));
      return;
    }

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

  Future<void> _openLocalFile(
    String? uriOrPath,
    String mode,
    ScaffoldMessengerState messenger,
  ) async {
    if (uriOrPath == null || uriOrPath.isEmpty) return;
    try {
      final mime = mode == 'audio' ? 'audio/mp4' : 'video/mp4';
      await _localEngine.openSavedFile(uriOrPath, mime);
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text('Could not open file: $e')),
      );
    }
  }

  Future<void> _saveFileToPhone(
    String id,
    String fileName,
    ScaffoldMessengerState messenger,
  ) async {
    setState(() => _savingTaskIds.add(id));
    try {
      final savedPath = await _api.saveFileToDevice(id, fileName);
      messenger.showSnackBar(
        SnackBar(content: Text('Saved to: $savedPath')),
      );
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text('Save failed: ${e.toString().replaceFirst('Exception: ', '')}'),
        ),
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
      navigatorKey: _navigatorKey,
      title: 'YT Downloader',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: _isDarkMode ? ThemeMode.dark : ThemeMode.light,
      home: _isInitializing
          ? const SplashScreen(version: kAppVersion)
          : (_latestUpdateInfo?.isMandatory == true
              ? UpdateScreen(
                  initialInfo: _latestUpdateInfo,
                  updateService: _updateService,
                  downloadService: _apkDownloadService,
                )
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
                      InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: () => _connectAndSync(),
                        child: Container(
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
                                  color: _isEngineOnline
                                      ? AppColors.emerald
                                      : AppColors.amber,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                _isEngineOnline
                                    ? (_useLocalEngine ? 'Online' : 'PC Online')
                                    : 'Offline',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: muted,
                                ),
                              ),
                            ],
                          ),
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
                        useLocalEngine: _useLocalEngine,
                        api: _api,
                        localEngine: _localEngine,
                        onDownloadStarted: (task) {
                          setState(() {
                            _tasks = _upsertTask(_tasks, task, preferExistingProgress: true);
                            _tabIndex = 1;
                          });
                        },
                        onStartLocalDownload: _startLocalDownload,
                      ),
                      DownloadsPage(
                        useLocalEngine: _useLocalEngine,
                        tasks: _tasks,
                        savingTaskIds: _savingTaskIds,
                        onCancelTask: _cancelTask,
                        onRetryTask: _retryTask,
                        onOpenFile: (task) =>
                            _openLocalFile(task.outputPath, task.mode, messenger),
                        onSaveToPhone: (task) => _saveFileToPhone(
                          task.id,
                          task.outputPath?.split(RegExp(r'[\\/]')).last ?? '${task.title}.mp4',
                          messenger,
                        ),
                      ),
                      HistoryPage(
                        useLocalEngine: _useLocalEngine,
                        history: _history,
                        onDeleteItem: (id) async {
                          if (_useLocalEngine) {
                            final updated = _history.where((h) => h.id != id).toList();
                            setState(() => _history = updated);
                            await _saveLocalHistory(updated);
                          } else {
                            final updated = await _api.deleteHistoryItem(id);
                            if (mounted) setState(() => _history = updated);
                          }
                        },
                        onClearHistory: () async {
                          if (_useLocalEngine) {
                            setState(() => _history = []);
                            await _saveLocalHistory([]);
                          } else {
                            final updated = await _api.clearDownloadHistory();
                            if (mounted) setState(() => _history = updated);
                          }
                        },
                        onOpenFile: (item) =>
                            _openLocalFile(item.outputPath, item.mode, messenger),
                        onSaveToPhone: (item) => _saveFileToPhone(
                          item.id,
                          item.fileName ?? '${item.title}.mp4',
                          messenger,
                        ),
                      ),
                      SettingsPage(
                        useLocalEngine: _useLocalEngine,
                        serverUrl: _serverUrl,
                        sessionToken: _sessionToken,
                        isDarkMode: _isDarkMode,
                        appVersion: kAppVersion,
                        api: _api,
                        updateService: _updateService,
                        latestUpdateInfo: _latestUpdateInfo,
                        onOpenUpdateScreen: () => _openUpdateScreen(),
                        onChangeEngineMode: _changeEngineMode,
                        onSaveConnection: _saveConnection,
                        onToggleTheme: _toggleTheme,
                      ),
                    ],
                  ),
                  bottomNavigationBar: NavigationBar(
                    selectedIndex: _tabIndex,
                    onDestinationSelected: (i) => setState(() => _tabIndex = i),
                    backgroundColor: isDark ? AppColors.inkCard : AppColors.canvasCard,
                    indicatorColor: isDark ? AppColors.inkText : AppColors.canvasText,
                    surfaceTintColor: Colors.transparent,
                    overlayColor: WidgetStateProperty.all(
                      (isDark ? AppColors.inkText : AppColors.canvasText)
                          .withValues(alpha: 0.08),
                    ),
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
            )),
    );
  }
}
