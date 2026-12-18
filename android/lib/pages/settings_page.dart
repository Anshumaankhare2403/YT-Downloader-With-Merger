import 'package:flutter/material.dart';
import '../models/app_update_model.dart';
import '../services/api_service.dart';
import '../services/github_update_service.dart';
import '../theme/app_theme.dart';

class SettingsPage extends StatefulWidget {
  final bool useLocalEngine;
  final String serverUrl;
  final String sessionToken;
  final bool isDarkMode;
  final String appVersion;
  final ApiService api;
  final GitHubUpdateService updateService;
  final AppUpdateInfo? latestUpdateInfo;
  final VoidCallback onOpenUpdateScreen;
  final Future<void> Function(bool useLocal) onChangeEngineMode;
  final Future<void> Function(String url, String token) onSaveConnection;
  final void Function(bool isDark) onToggleTheme;

  const SettingsPage({
    super.key,
    required this.useLocalEngine,
    required this.serverUrl,
    required this.sessionToken,
    required this.isDarkMode,
    required this.appVersion,
    required this.api,
    required this.updateService,
    this.latestUpdateInfo,
    required this.onOpenUpdateScreen,
    required this.onChangeEngineMode,
    required this.onSaveConnection,
    required this.onToggleTheme,
  });

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late final TextEditingController _urlController;
  late final TextEditingController _tokenController;

  bool _isTesting = false;
  String? _connectionMessage;
  bool _isCheckingUpdate = false;
  String? _updateMessage;

  @override
  void initState() {
    super.initState();
    _urlController = TextEditingController(text: widget.serverUrl);
    _tokenController = TextEditingController(text: widget.sessionToken);
  }

  @override
  void dispose() {
    _urlController.dispose();
    _tokenController.dispose();
    super.dispose();
  }

  Future<void> _saveAndTest() async {
    setState(() {
      _isTesting = true;
      _connectionMessage = null;
    });
    await widget.onSaveConnection(
      _urlController.text.trim(),
      _tokenController.text.trim(),
    );
    final ok = await widget.api.checkHealth();
    if (!mounted) return;
    setState(() {
      _isTesting = false;
      _connectionMessage = ok
          ? 'Connected to YT Downloader PC Engine!'
          : 'Could not reach PC engine. Start backend with: npm run start:backend:lan';
    });
  }

  Future<void> _checkUpdates() async {
    setState(() {
      _isCheckingUpdate = true;
      _updateMessage = null;
    });
    try {
      final info = await widget.updateService.checkForUpdates(forceRefresh: true);
      if (!mounted) return;
      if (info.status == AppUpdateStatus.error) {
        setState(() {
          _updateMessage = info.errorMessage ?? 'Unable to check for updates.';
        });
      } else if (info.isUpdateAvailable) {
        setState(() {
          _updateMessage =
              'Update available: v${info.latestVersion}. Tap Manage & Install to update.';
        });
        widget.onOpenUpdateScreen();
      } else {
        setState(() {
          _updateMessage =
              'You are on the latest version (v${info.installedVersion}).';
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _updateMessage = 'Update check failed: $e';
      });
    } finally {
      if (mounted) {
        setState(() {
          _isCheckingUpdate = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? AppColors.inkCard : AppColors.canvasCard;
    final border = isDark ? AppColors.inkBorder : AppColors.canvasBorder;
    final text = isDark ? AppColors.inkText : AppColors.canvasText;
    final muted = isDark ? AppColors.inkMuted : AppColors.canvasMuted;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
      children: [
        // Engine Mode Card
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.bolt_rounded, size: 18, color: text),
                  const SizedBox(width: 8),
                  Text(
                    'Download Engine Mode',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: text),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                widget.useLocalEngine
                    ? 'On-Device Standalone: downloads & merges directly on your phone (no PC needed).'
                    : 'Remote PC Backend: connects over Wi-Fi/USB to your PC running yt-dlp & FFmpeg.',
                style: TextStyle(fontSize: 12, color: muted),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: ChoiceChip(
                      selected: widget.useLocalEngine,
                      onSelected: (_) => widget.onChangeEngineMode(true),
                      selectedColor: text,
                      backgroundColor: isDark ? AppColors.inkBg : AppColors.canvasBg,
                      side: BorderSide(color: widget.useLocalEngine ? text : border),
                      label: SizedBox(
                        width: double.infinity,
                        child: Text(
                          'On-Device (Phone)',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: widget.useLocalEngine
                                ? (isDark ? AppColors.inkBg : Colors.white)
                                : text,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ChoiceChip(
                      selected: !widget.useLocalEngine,
                      onSelected: (_) => widget.onChangeEngineMode(false),
                      selectedColor: text,
                      backgroundColor: isDark ? AppColors.inkBg : AppColors.canvasBg,
                      side: BorderSide(color: !widget.useLocalEngine ? text : border),
                      label: SizedBox(
                        width: double.infinity,
                        child: Text(
                          'Remote PC Server',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: !widget.useLocalEngine
                                ? (isDark ? AppColors.inkBg : Colors.white)
                                : text,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),

        if (!widget.useLocalEngine) ...[
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.dns_outlined, size: 18, color: text),
                    const SizedBox(width: 8),
                    Text(
                      'PC Backend Connection',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: text),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'Emulator: http://10.0.2.2:5000\nPhysical Phone: http://<PC-IP>:5000 (npm run start:backend:lan)',
                  style: TextStyle(fontSize: 11, color: muted),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _urlController,
                  style: TextStyle(fontSize: 13, color: text, fontFamily: 'monospace'),
                  decoration: InputDecoration(
                    labelText: 'Server URL',
                    labelStyle: TextStyle(color: muted, fontSize: 12),
                    filled: true,
                    fillColor: isDark ? AppColors.inkBg : AppColors.canvasBg,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _tokenController,
                  style: TextStyle(fontSize: 13, color: text, fontFamily: 'monospace'),
                  decoration: InputDecoration(
                    labelText: 'Session Token (optional if standalone)',
                    labelStyle: TextStyle(color: muted, fontSize: 12),
                    filled: true,
                    fillColor: isDark ? AppColors.inkBg : AppColors.canvasBg,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    isDense: true,
                  ),
                ),
                if (_connectionMessage != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    _connectionMessage!,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: _connectionMessage!.startsWith('Connected')
                          ? AppColors.emerald
                          : AppColors.amber,
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _isTesting ? null : _saveAndTest,
                    icon: const Icon(Icons.sync_rounded, size: 17),
                    label: Text(_isTesting ? 'Connecting...' : 'Save & Connect'),
                    style: FilledButton.styleFrom(
                      backgroundColor: text,
                      foregroundColor: isDark ? AppColors.inkBg : Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],

        const SizedBox(height: 14),
        // Appearance Card
        Material(
          color: cardBg,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: BorderSide(color: border),
          ),
          clipBehavior: Clip.antiAlias,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              title: Text(
                'Ink Dark Theme',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: text),
              ),
              subtitle: Text(
                widget.isDarkMode ? 'Using Ink Dark (#09090B)' : 'Using Canvas Light (#F6F4F0)',
                style: TextStyle(fontSize: 12, color: muted),
              ),
              value: widget.isDarkMode,
              onChanged: widget.onToggleTheme,
            ),
          ),
        ),

        const SizedBox(height: 14),
        // Updates Card
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Application Updates',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: text),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: isDark ? AppColors.inkBg : AppColors.canvasBg,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: border),
                    ),
                    child: Text(
                      'v${widget.appVersion}',
                      style: TextStyle(
                        fontSize: 11,
                        fontFamily: 'monospace',
                        fontWeight: FontWeight.w700,
                        color: text,
                      ),
                    ),
                  ),
                ],
              ),
              if (_updateMessage != null) ...[
                const SizedBox(height: 8),
                Text(_updateMessage!, style: TextStyle(fontSize: 12, color: muted)),
              ],
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _isCheckingUpdate ? null : _checkUpdates,
                      icon: const Icon(Icons.refresh_rounded, size: 16),
                      label: Text(_isCheckingUpdate ? 'Checking...' : 'Check for Updates'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: text,
                        side: BorderSide(color: border),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: widget.onOpenUpdateScreen,
                      icon: const Icon(Icons.system_update_rounded, size: 16),
                      label: Text(
                        widget.latestUpdateInfo?.isUpdateAvailable == true
                            ? 'Update Now'
                            : 'Update Manager',
                      ),
                      style: FilledButton.styleFrom(
                        backgroundColor: text,
                        foregroundColor: isDark ? AppColors.inkBg : Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}
