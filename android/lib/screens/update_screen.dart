import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/app_update_model.dart';
import '../services/apk_download_service.dart';
import '../services/github_update_service.dart';
import '../theme/app_theme.dart';
import '../widgets/download_progress_widget.dart';

class UpdateScreen extends StatefulWidget {
  final AppUpdateInfo? initialInfo;
  final GitHubUpdateService updateService;
  final ApkDownloadService downloadService;
  final bool autoStartDownload;

  const UpdateScreen({
    super.key,
    this.initialInfo,
    required this.updateService,
    required this.downloadService,
    this.autoStartDownload = false,
  });

  @override
  State<UpdateScreen> createState() => _UpdateScreenState();
}

class _UpdateScreenState extends State<UpdateScreen> {
  AppUpdateInfo? _info;
  bool _isChecking = false;
  bool _isDownloading = false;
  bool _needsUnknownSourcesPermission = false;
  int _receivedBytes = 0;
  int _totalBytes = 0;
  int _percentage = 0;
  String? _downloadedApkPath;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _info = widget.initialInfo;
    if (_info == null) {
      _refreshUpdateInfo();
    } else if (widget.autoStartDownload &&
        _info!.isUpdateAvailable &&
        _info!.hasApkAsset) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _startDownload());
    }
  }

  Future<void> _refreshUpdateInfo() async {
    setState(() {
      _isChecking = true;
      _errorMessage = null;
    });
    final latest = await widget.updateService.checkForUpdates(forceRefresh: true);
    if (!mounted) return;
    setState(() {
      _info = latest;
      _isChecking = false;
      _errorMessage = latest.errorMessage;
    });
  }

  Future<void> _startDownload() async {
    final info = _info;
    if (info == null || !info.hasApkAsset) return;

    setState(() {
      _isDownloading = true;
      _errorMessage = null;
      _needsUnknownSourcesPermission = false;
      _downloadedApkPath = null;
      _receivedBytes = 0;
      _totalBytes = info.apkFileSizeBytes;
      _percentage = 0;
    });

    try {
      final filePath = await widget.downloadService.downloadApk(
        url: info.apkDownloadUrl!,
        fileName:
            info.apkFileName ?? 'YT-Downloader-v${info.latestVersion}-Android.apk',
        expectedBytes: info.apkFileSizeBytes,
        onProgress: (received, total, pct) {
          if (!mounted) return;
          setState(() {
            _receivedBytes = received;
            _totalBytes = total;
            _percentage = pct;
          });
        },
      );

      if (!mounted) return;
      setState(() {
        _isDownloading = false;
        _downloadedApkPath = filePath;
      });
      await _triggerInstall();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isDownloading = false;
        _errorMessage = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _triggerInstall() async {
    final apkPath = _downloadedApkPath;
    if (apkPath == null) return;

    try {
      final result = await widget.downloadService.installApk(apkPath);
      if (!mounted) return;
      if (result == ApkInstallResult.permissionRequired) {
        setState(() {
          _needsUnknownSourcesPermission = true;
          _errorMessage =
              'Allow "Install unknown apps" permission for YT Downloader in Android Settings, then tap Install Update.';
        });
      } else {
        setState(() {
          _needsUnknownSourcesPermission = false;
          _errorMessage = null;
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage =
            'Could not launch Android installer: ${e.toString().replaceFirst('Exception: ', '')}';
      });
    }
  }

  Future<void> _openUnknownSourcesSettings() async {
    try {
      await widget.downloadService.openUnknownSourcesSettings();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Could not open settings: $e';
      });
    }
  }

  Future<void> _openExternalRelease() async {
    final url = _info?.releasePageUrl;
    if (url == null || url.isEmpty) return;
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  String _formatDate(DateTime? dt) {
    if (dt == null) return 'Unknown date';
    final local = dt.toLocal();
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${months[local.month - 1]} ${local.day}, ${local.year}';
  }

  String _cleanNotes(String raw) {
    final cleaned = raw
        .replaceAll(RegExp(r'^#{1,6}\s*', multiLine: true), '')
        .replaceAll('**', '')
        .replaceAll('`', '')
        .trim();
    return cleaned.isNotEmpty
        ? cleaned
        : 'Performance improvements and bug fixes.';
  }

  @override
  Widget build(BuildContext context) {
    final info = _info;
    final isMandatory = info?.isMandatory ?? false;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? AppColors.inkBg : AppColors.canvasBg;
    final cardBg = isDark ? AppColors.inkCard : AppColors.canvasCard;
    final border = isDark ? AppColors.inkBorder : AppColors.canvasBorder;
    final text = isDark ? AppColors.inkText : AppColors.canvasText;
    final muted = isDark ? AppColors.inkMuted : AppColors.canvasMuted;

    Color statusColor;
    String statusLabel;
    if (_isChecking) {
      statusColor = muted;
      statusLabel = 'Checking GitHub Releases...';
    } else if (info == null || info.status == AppUpdateStatus.error) {
      statusColor = AppColors.amber;
      statusLabel = 'Check Unavailable';
    } else if (info.isMandatory) {
      statusColor = AppColors.crimson;
      statusLabel = 'Critical Update Required';
    } else if (info.isUpdateAvailable) {
      statusColor = AppColors.emerald;
      statusLabel = 'Update Available';
    } else {
      statusColor = AppColors.emerald;
      statusLabel = 'Up to Date';
    }

    return PopScope(
      canPop: !isMandatory,
      child: Scaffold(
        backgroundColor: bg,
        appBar: AppBar(
          automaticallyImplyLeading: !isMandatory,
          titleSpacing: isMandatory ? 16 : 0,
          title: Text(
            isMandatory ? 'Required App Update' : 'Application Updates',
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w800,
              color: text,
            ),
          ),
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(1),
            child: Divider(height: 1, color: border),
          ),
          actions: [
            if (!_isDownloading)
              IconButton(
                tooltip: 'Check again',
                onPressed: _isChecking ? null : _refreshUpdateInfo,
                icon: Icon(Icons.refresh_rounded, color: text),
              ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
          children: [
            if (isMandatory) ...[
              Container(
                padding: const EdgeInsets.all(14),
                margin: const EdgeInsets.only(bottom: 14),
                decoration: BoxDecoration(
                  color: AppColors.crimson.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: AppColors.crimson.withValues(alpha: 0.45),
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.warning_amber_rounded,
                      color: AppColors.crimson,
                      size: 20,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Your installed version (v${info!.installedVersion}) is below the minimum supported version (v${info.minimumSupportedVersion}). Update now to continue using YT Downloader.',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: AppColors.crimson,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],

            // Version Status Summary Card
            Container(
              padding: const EdgeInsets.all(18),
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
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: text,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(
                          info?.isUpdateAvailable == true
                              ? Icons.system_update_rounded
                              : Icons.verified_rounded,
                          color: isDark ? AppColors.inkBg : Colors.white,
                          size: 22,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              info?.releaseName ?? 'YT Downloader',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w900,
                                color: text,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: statusColor.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: statusColor.withValues(alpha: 0.35),
                                ),
                              ),
                              child: Text(
                                statusLabel,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: statusColor,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: _VersionMetricTile(
                          label: 'Installed',
                          value: info != null
                              ? 'v${info.installedVersion}'
                              : '--',
                          border: border,
                          bg: bg,
                          text: text,
                          muted: muted,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _VersionMetricTile(
                          label: 'Latest Release',
                          value: info != null ? 'v${info.latestVersion}' : '--',
                          border: border,
                          bg: bg,
                          text: text,
                          muted: muted,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Released: ${_formatDate(info?.releaseDate)}',
                        style: TextStyle(fontSize: 12, color: muted),
                      ),
                      if ((info?.apkFileSizeBytes ?? 0) > 0)
                        Text(
                          'APK: ${(info!.apkFileSizeBytes / (1024 * 1024)).toStringAsFixed(1)} MB',
                          style: TextStyle(
                            fontSize: 12,
                            fontFamily: 'monospace',
                            fontWeight: FontWeight.w600,
                            color: muted,
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),

            const SizedBox(height: 14),

            // What's New Card
            Container(
              padding: const EdgeInsets.all(18),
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
                      Icon(Icons.auto_awesome_rounded, size: 17, color: text),
                      const SizedBox(width: 8),
                      Text(
                        "What's New",
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: text,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    _cleanNotes(info?.releaseNotes ?? ''),
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.5,
                      color: muted,
                    ),
                  ),
                ],
              ),
            ),

            if (_isDownloading) ...[
              const SizedBox(height: 14),
              ApkDownloadProgressWidget(
                receivedBytes: _receivedBytes,
                totalBytes: _totalBytes,
                percentage: _percentage,
                onCancel: widget.downloadService.cancelDownload,
              ),
            ],

            if (_errorMessage != null) ...[
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppColors.amber.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: AppColors.amber.withValues(alpha: 0.4),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(
                          Icons.error_outline_rounded,
                          color: AppColors.amber,
                          size: 18,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _errorMessage!,
                            style: TextStyle(fontSize: 12, color: text),
                          ),
                        ),
                      ],
                    ),
                    if (_needsUnknownSourcesPermission) ...[
                      const SizedBox(height: 10),
                      OutlinedButton.icon(
                        onPressed: _openUnknownSourcesSettings,
                        icon: const Icon(Icons.security_rounded, size: 16),
                        label: const Text('Open Install Permission Settings'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: text,
                          side: BorderSide(color: border),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],

            const SizedBox(height: 18),

            if (_downloadedApkPath != null && !_isDownloading)
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _triggerInstall,
                  icon: const Icon(Icons.install_mobile_rounded, size: 19),
                  label: const Text(
                    'Install Update',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
                  ),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.emerald,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 15),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
              )
            else if (info != null && info.isUpdateAvailable && info.hasApkAsset)
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _isDownloading ? null : _startDownload,
                  icon: const Icon(Icons.download_rounded, size: 19),
                  label: Text(
                    _isDownloading
                        ? 'Downloading APK ($_percentage%)...'
                        : 'Download & Install APK',
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  style: FilledButton.styleFrom(
                    backgroundColor: text,
                    foregroundColor: isDark ? AppColors.inkBg : Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 15),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
              ),

            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: _openExternalRelease,
                icon: const Icon(Icons.open_in_new_rounded, size: 17),
                label: const Text(
                  'View Release on GitHub',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                ),
                style: OutlinedButton.styleFrom(
                  foregroundColor: text,
                  side: BorderSide(color: border),
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _VersionMetricTile extends StatelessWidget {
  final String label;
  final String value;
  final Color border;
  final Color bg;
  final Color text;
  final Color muted;

  const _VersionMetricTile({
    required this.label,
    required this.value,
    required this.border,
    required this.bg,
    required this.text,
    required this.muted,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: muted,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            value,
            style: TextStyle(
              fontSize: 14,
              fontFamily: 'monospace',
              fontWeight: FontWeight.w800,
              color: text,
            ),
          ),
        ],
      ),
    );
  }
}
