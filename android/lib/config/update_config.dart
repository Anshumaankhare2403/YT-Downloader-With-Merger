/// Centralized GitHub Releases & application update configuration.
/// Keep repository coordinates and polling intervals here rather than
/// hardcoding URLs across widgets or services.
class UpdateConfig {
  const UpdateConfig._();

  static const String githubOwner = 'Anshumaankhare2403';
  static const String githubRepository = 'YT-Downloader-With-Merger';

  static const String githubApiBaseUrl = 'https://api.github.com';
  static const String latestReleaseApiUrl =
      '$githubApiBaseUrl/repos/$githubOwner/$githubRepository/releases/latest';

  static const String releasesPageUrl =
      'https://github.com/$githubOwner/$githubRepository/releases';

  static const String releaseConfigUrl =
      'https://raw.githubusercontent.com/$githubOwner/$githubRepository/main/android/update_config.json';

  static const Duration checkCooldown = Duration(hours: 6);
  static const Duration foregroundPeriodicInterval = Duration(hours: 6);
  static const Duration requestTimeout = Duration(seconds: 10);
  static const Duration apkDownloadTimeout = Duration(minutes: 5);

  static const int minValidApkBytes = 100 * 1024; // 100 KB sanity guard

  static const String notificationChannelId = 'yt_downloader_updates';
  static const String notificationChannelName = 'App Updates';
  static const String notificationChannelDescription =
      'Notifies when a new YT Downloader version is published on GitHub Releases.';
  static const int updateNotificationId = 14001;
  static const String notificationActionUpdateId = 'update_now_action';
  static const String notificationPayloadOpenUpdate = 'open_update_screen';

  static const String prefLastCheckEpochMs = 'yt_update_last_check_ms';
  static const String prefCachedUpdateJson = 'yt_update_cached_info_json';
  static const String prefLastNotifiedVersion = 'yt_update_last_notified_version';

  static final Set<String> allowedDownloadHosts = {
    'github.com',
    'api.github.com',
    'objects.githubusercontent.com',
    'github-releases.githubusercontent.com',
    'release-assets.githubusercontent.com',
    'raw.githubusercontent.com',
  };

  static bool isTrustedGitHubUrl(String? rawUrl) {
    if (rawUrl == null || rawUrl.trim().isEmpty) return false;
    final uri = Uri.tryParse(rawUrl.trim());
    if (uri == null || uri.scheme.toLowerCase() != 'https') return false;
    final host = uri.host.toLowerCase();
    return allowedDownloadHosts.contains(host) ||
        host.endsWith('.githubusercontent.com');
  }
}
