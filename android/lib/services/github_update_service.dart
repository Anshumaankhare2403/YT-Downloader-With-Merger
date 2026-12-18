import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/update_config.dart';
import '../models/app_update_model.dart';
import '../models/github_release_model.dart';

class GitHubUpdateService {
  final http.Client _http;
  final bool _ownsClient;
  final Future<PackageInfo> Function() _getPackageInfo;
  final Future<SharedPreferences> Function() _getPrefs;
  final DateTime Function() _now;
  final bool fetchRemotePolicy;

  GitHubUpdateService({
    http.Client? httpClient,
    Future<PackageInfo> Function()? packageInfoProvider,
    Future<SharedPreferences> Function()? prefsProvider,
    DateTime Function()? clock,
    this.fetchRemotePolicy = true,
  })  : _http = httpClient ?? http.Client(),
        _ownsClient = httpClient == null,
        _getPackageInfo = packageInfoProvider ?? PackageInfo.fromPlatform,
        _getPrefs = prefsProvider ?? SharedPreferences.getInstance,
        _now = clock ?? DateTime.now;

  void dispose() {
    if (_ownsClient) {
      _http.close();
    }
  }

  Future<AppUpdateInfo> checkForUpdates({bool forceRefresh = false}) async {
    final pkg = await _getPackageInfo();
    final installedVersion = SemanticVersion.normalize(pkg.version);
    final buildNumber = pkg.buildNumber;
    final now = _now();
    final prefs = await _getPrefs();

    if (!forceRefresh) {
      final cached = _readValidCachedInfo(
        prefs: prefs,
        installedVersion: installedVersion,
        now: now,
      );
      if (cached != null) return cached;
    }

    try {
      final headers = {
        'Accept': 'application/vnd.github+json',
        'X-GitHub-Api-Version': '2022-11-28',
        'User-Agent': 'YT-Downloader-Android/$installedVersion',
      };

      final releaseFuture = _http
          .get(Uri.parse(UpdateConfig.latestReleaseApiUrl), headers: headers)
          .timeout(UpdateConfig.requestTimeout);

      final policyFuture = fetchRemotePolicy
          ? _fetchRemotePolicy(headers)
          : Future<AppVersionPolicy?>.value(null);

      final releaseRes = await releaseFuture;
      final policy = await policyFuture;

      if (releaseRes.statusCode == 403 || releaseRes.statusCode == 429) {
        final remaining = releaseRes.headers['x-ratelimit-remaining'];
        final resetHeader = releaseRes.headers['x-ratelimit-reset'];
        final msg = (remaining == '0' || releaseRes.statusCode == 429)
            ? _formatRateLimitError(resetHeader)
            : 'GitHub API access limited (HTTP ${releaseRes.statusCode}).';
        return _errorResult(
          installedVersion: installedVersion,
          buildNumber: buildNumber,
          now: now,
          message: msg,
        );
      }

      if (releaseRes.statusCode == 404) {
        return AppUpdateInfo(
          installedVersion: installedVersion,
          installedBuildNumber: buildNumber,
          latestVersion: installedVersion,
          status: AppUpdateStatus.upToDate,
          releaseName: 'v$installedVersion',
          releaseNotes: 'No published GitHub Releases found yet.',
          releasePageUrl: UpdateConfig.releasesPageUrl,
          checkedAt: now,
        );
      }

      if (releaseRes.statusCode < 200 || releaseRes.statusCode >= 300) {
        return _errorResult(
          installedVersion: installedVersion,
          buildNumber: buildNumber,
          now: now,
          message:
              'GitHub Releases returned HTTP ${releaseRes.statusCode}. Please try again later.',
        );
      }

      final decoded = jsonDecode(utf8.decode(releaseRes.bodyBytes));
      if (decoded is! Map<String, dynamic>) {
        return _errorResult(
          installedVersion: installedVersion,
          buildNumber: buildNumber,
          now: now,
          message: 'Unexpected response format from GitHub Releases API.',
        );
      }

      final release = GitHubReleaseModel.fromJson(decoded);
      final tagVersion = release.tagName.trim().isNotEmpty
          ? SemanticVersion.normalize(release.tagName)
          : installedVersion;

      final policyLatest = (policy != null && policy.latestVersion.isNotEmpty)
          ? SemanticVersion.normalize(policy.latestVersion)
          : '';
      final latestVersion = (policyLatest.isNotEmpty &&
              SemanticVersion.compare(policyLatest, tagVersion) > 0)
          ? policyLatest
          : tagVersion;

      final minVersionFromBody = _extractMinVersionFromBody(release.body);
      final effectiveMinVersion = (policy != null &&
              policy.minimumSupportedVersion.isNotEmpty)
          ? SemanticVersion.normalize(policy.minimumSupportedVersion)
          : (minVersionFromBody != null
              ? SemanticVersion.normalize(minVersionFromBody)
              : '');

      final hasNewerVersion =
          SemanticVersion.compare(latestVersion, installedVersion) > 0;

      final bodyRequestsForce = _hasForceMarkerInBody(release.body);
      final belowMinimum = effectiveMinVersion.isNotEmpty &&
          SemanticVersion.compare(installedVersion, effectiveMinVersion) < 0;
      final isMandatory = hasNewerVersion &&
          (belowMinimum || (policy?.forceUpdate == true) || bodyRequestsForce);

      final apkAsset = release.apkAsset;
      final fallbackPolicyUrl = (policy != null &&
              UpdateConfig.isTrustedGitHubUrl(policy.downloadUrl))
          ? policy.downloadUrl
          : null;
      final downloadUrl = apkAsset?.browserDownloadUrl ?? fallbackPolicyUrl;

      final notes = release.body.trim().isNotEmpty
          ? release.body.trim()
          : (policy?.releaseNotes.isNotEmpty == true
              ? policy!.releaseNotes
              : 'Bug fixes and performance improvements.');

      final status = !hasNewerVersion
          ? AppUpdateStatus.upToDate
          : (isMandatory
              ? AppUpdateStatus.mandatoryUpdate
              : AppUpdateStatus.optionalUpdate);

      final info = AppUpdateInfo(
        installedVersion: installedVersion,
        installedBuildNumber: buildNumber,
        latestVersion: latestVersion,
        minimumSupportedVersion: effectiveMinVersion,
        status: status,
        releaseName: release.name.isNotEmpty ? release.name : 'v$latestVersion',
        releaseNotes: notes,
        releaseDate: release.publishedAt,
        releasePageUrl: release.htmlUrl,
        apkDownloadUrl: downloadUrl,
        apkFileName: apkAsset?.name ??
            (downloadUrl != null ? 'YT-Downloader-v$latestVersion-Android.apk' : null),
        apkFileSizeBytes: apkAsset?.size ?? 0,
        checkedAt: now,
      );

      await _writeCache(prefs, info, now);
      return info;
    } on SocketException {
      return _errorResult(
        installedVersion: installedVersion,
        buildNumber: buildNumber,
        now: now,
        message: 'No internet connection. Please check your network and retry.',
      );
    } on TimeoutException {
      return _errorResult(
        installedVersion: installedVersion,
        buildNumber: buildNumber,
        now: now,
        message: 'GitHub update check timed out. Please try again.',
      );
    } catch (e) {
      return _errorResult(
        installedVersion: installedVersion,
        buildNumber: buildNumber,
        now: now,
        message: 'Could not check for updates: $e',
      );
    }
  }

  Future<AppVersionPolicy?> _fetchRemotePolicy(Map<String, String> headers) async {
    try {
      final res = await _http
          .get(Uri.parse(UpdateConfig.releaseConfigUrl), headers: headers)
          .timeout(const Duration(seconds: 6));
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final decoded = jsonDecode(utf8.decode(res.bodyBytes));
        if (decoded is Map<String, dynamic>) {
          return AppVersionPolicy.fromJson(decoded);
        }
      }
    } catch (_) {
      // Optional policy file; ignore cleanly if absent or unreachable
    }
    return null;
  }

  AppUpdateInfo? _readValidCachedInfo({
    required SharedPreferences prefs,
    required String installedVersion,
    required DateTime now,
  }) {
    final lastCheckMs = prefs.getInt(UpdateConfig.prefLastCheckEpochMs);
    final cachedRaw = prefs.getString(UpdateConfig.prefCachedUpdateJson);
    if (lastCheckMs == null || cachedRaw == null || cachedRaw.isEmpty) {
      return null;
    }

    final age = now.difference(DateTime.fromMillisecondsSinceEpoch(lastCheckMs));
    if (age.isNegative || age >= UpdateConfig.checkCooldown) {
      return null;
    }

    try {
      final decoded = jsonDecode(cachedRaw);
      if (decoded is! Map<String, dynamic>) return null;
      final cached = AppUpdateInfo.fromJson({...decoded, 'fromCache': true});
      if (SemanticVersion.compare(cached.installedVersion, installedVersion) != 0) {
        return null;
      }
      if (cached.status == AppUpdateStatus.error) return null;
      return cached;
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeCache(
    SharedPreferences prefs,
    AppUpdateInfo info,
    DateTime now,
  ) async {
    await prefs.setInt(
      UpdateConfig.prefLastCheckEpochMs,
      now.millisecondsSinceEpoch,
    );
    await prefs.setString(
      UpdateConfig.prefCachedUpdateJson,
      jsonEncode(info.toJson()),
    );
  }

  String _formatRateLimitError(String? resetEpochSeconds) {
    final epoch = int.tryParse(resetEpochSeconds ?? '');
    if (epoch != null) {
      final resetTime =
          DateTime.fromMillisecondsSinceEpoch(epoch * 1000).toLocal();
      final mins = resetTime.difference(_now()).inMinutes;
      if (mins > 0) {
        return 'GitHub API rate limit reached. Try again in about $mins minute(s).';
      }
    }
    return 'GitHub API rate limit reached. Please try again later.';
  }

  String? _extractMinVersionFromBody(String body) {
    final match = RegExp(
      r'minimumSupportedVersion\s*[:=]\s*v?(\d+\.\d+\.\d+)',
      caseSensitive: false,
    ).firstMatch(body);
    return match?.group(1);
  }

  bool _hasForceMarkerInBody(String body) {
    return RegExp(
      r'\[(?:FORCE|MANDATORY)_UPDATE\]|forceUpdate\s*[:=]\s*true',
      caseSensitive: false,
    ).hasMatch(body);
  }

  AppUpdateInfo _errorResult({
    required String installedVersion,
    required String buildNumber,
    required DateTime now,
    required String message,
  }) {
    return AppUpdateInfo(
      installedVersion: installedVersion,
      installedBuildNumber: buildNumber,
      latestVersion: installedVersion,
      status: AppUpdateStatus.error,
      releaseName: 'v$installedVersion',
      releaseNotes: '',
      releasePageUrl: UpdateConfig.releasesPageUrl,
      checkedAt: now,
      errorMessage: message,
    );
  }
}
