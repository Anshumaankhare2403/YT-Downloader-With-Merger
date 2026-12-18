import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:yt_downloader_mobile/config/update_config.dart';
import 'package:yt_downloader_mobile/main.dart';
import 'package:yt_downloader_mobile/models/app_update_model.dart';
import 'package:yt_downloader_mobile/screens/update_screen.dart';
import 'package:yt_downloader_mobile/services/apk_download_service.dart';
import 'package:yt_downloader_mobile/services/github_update_service.dart';
import 'package:yt_downloader_mobile/services/notification_service.dart';
import 'package:yt_downloader_mobile/widgets/update_dialog.dart';

class _FakeNotificationAdapter implements NotificationAdapter {
  bool permissionGranted = true;
  bool launchedFromNotif = false;
  int shownCount = 0;
  String? lastTitle;
  String? lastBody;
  void Function(String? payload)? _onSelect;

  @override
  Future<void> initialize({
    required void Function(String? payload) onSelectNotification,
  }) async {
    _onSelect = onSelectNotification;
  }

  @override
  Future<bool> requestPermission() async => permissionGranted;

  @override
  Future<bool> launchedFromUpdateNotification() async => launchedFromNotif;

  @override
  Future<void> showUpdateNotification({
    required int id,
    required String channelId,
    required String channelName,
    required String channelDescription,
    required String title,
    required String body,
    required String actionId,
    required String actionTitle,
    required String payload,
  }) async {
    shownCount++;
    lastTitle = title;
    lastBody = body;
  }

  void simulateTap() {
    _onSelect?.call(UpdateConfig.notificationPayloadOpenUpdate);
  }
}

PackageInfo _pkg(String version) => PackageInfo(
      appName: 'YT Downloader',
      packageName: 'com.ytdownloader.yt_downloader_mobile',
      version: version,
      buildNumber: '10',
    );

Map<String, dynamic> _releaseJson({
  required String tag,
  String body = 'Bug fixes and improvements',
  String apkUrl =
      'https://github.com/Anshumaankhare2403/YT-Downloader-With-Merger/releases/download/v1.4.0/YT-Downloader-v1.4.0-Android.apk',
  int apkSize = 52000000,
}) =>
    {
      'tag_name': tag,
      'name': 'YT Downloader $tag',
      'body': body,
      'html_url':
          'https://github.com/Anshumaankhare2403/YT-Downloader-With-Merger/releases/tag/$tag',
      'published_at': '2026-12-18T08:00:00Z',
      'assets': [
        {
          'name': 'YT-Downloader-$tag-Android.apk',
          'browser_download_url': apkUrl,
          'size': apkSize,
          'content_type': 'application/vnd.android.package-archive',
        },
      ],
    };

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('SemanticVersion compares numerically (never alphabetically)', () {
    expect(SemanticVersion.compare('1.10.0', '1.2.0'), greaterThan(0));
    expect(SemanticVersion.compare('v1.4.0', '1.3.11'), greaterThan(0));
    expect(SemanticVersion.compare('1.4.0+10', '1.4.0'), equals(0));
    expect(SemanticVersion.compare('1.4.0-beta', '1.4.0'), lessThan(0));
  });

  test('detects up-to-date state when installed version matches latest release', () async {
    final service = GitHubUpdateService(
      httpClient: MockClient((_) async => http.Response(
            jsonEncode(_releaseJson(tag: 'v1.4.0')),
            200,
          )),
      packageInfoProvider: () async => _pkg('1.4.0'),
      fetchRemotePolicy: false,
    );

    final info = await service.checkForUpdates(forceRefresh: true);
    expect(info.status, AppUpdateStatus.upToDate);
    expect(info.isUpdateAvailable, isFalse);
    expect(info.isMandatory, isFalse);
  });

  test('detects optional update with release notes and APK asset URL', () async {
    final service = GitHubUpdateService(
      httpClient: MockClient((_) async => http.Response(
            jsonEncode(_releaseJson(tag: 'v1.4.0', body: '- Added auto updater')),
            200,
          )),
      packageInfoProvider: () async => _pkg('1.3.11'),
      fetchRemotePolicy: false,
    );

    final info = await service.checkForUpdates(forceRefresh: true);
    expect(info.status, AppUpdateStatus.optionalUpdate);
    expect(info.isUpdateAvailable, isTrue);
    expect(info.isMandatory, isFalse);
    expect(info.latestVersion, '1.4.0');
    expect(info.hasApkAsset, isTrue);
    expect(info.releaseNotes, '- Added auto updater');
  });

  test('detects mandatory force update when below minimumSupportedVersion', () async {
    final service = GitHubUpdateService(
      httpClient: MockClient((req) async {
        if (req.url.toString() == UpdateConfig.releaseConfigUrl) {
          return http.Response(
            jsonEncode({
              'latestVersion': '1.4.0',
              'minimumSupportedVersion': '1.3.5',
              'forceUpdate': false,
            }),
            200,
          );
        }
        return http.Response(jsonEncode(_releaseJson(tag: 'v1.4.0')), 200);
      }),
      packageInfoProvider: () async => _pkg('1.3.0'),
    );

    final info = await service.checkForUpdates(forceRefresh: true);
    expect(info.status, AppUpdateStatus.mandatoryUpdate);
    expect(info.isMandatory, isTrue);
    expect(info.minimumSupportedVersion, '1.3.5');
  });

  test('handles GitHub API unavailability and rate limits cleanly', () async {
    final rateLimited = GitHubUpdateService(
      httpClient: MockClient((_) async => http.Response(
            'Rate limit exceeded',
            403,
            headers: {'x-ratelimit-remaining': '0'},
          )),
      packageInfoProvider: () async => _pkg('1.4.0'),
      fetchRemotePolicy: false,
    );
    final resLimit = await rateLimited.checkForUpdates(forceRefresh: true);
    expect(resLimit.status, AppUpdateStatus.error);
    expect(resLimit.errorMessage, contains('rate limit'));

    final serverErr = GitHubUpdateService(
      httpClient: MockClient((_) async => http.Response('Server Error', 503)),
      packageInfoProvider: () async => _pkg('1.4.0'),
      fetchRemotePolicy: false,
    );
    final res503 = await serverErr.checkForUpdates(forceRefresh: true);
    expect(res503.status, AppUpdateStatus.error);
    expect(res503.errorMessage, contains('503'));
  });

  test('handles unavailable internet connection and timeouts cleanly', () async {
    final offline = GitHubUpdateService(
      httpClient: MockClient((_) async => throw const SocketException('No route to host')),
      packageInfoProvider: () async => _pkg('1.4.0'),
      fetchRemotePolicy: false,
    );
    final resOffline = await offline.checkForUpdates(forceRefresh: true);
    expect(resOffline.status, AppUpdateStatus.error);
    expect(resOffline.errorMessage, contains('No internet connection'));

    final timedOut = GitHubUpdateService(
      httpClient: MockClient((_) async => throw TimeoutException('timeout')),
      packageInfoProvider: () async => _pkg('1.4.0'),
      fetchRemotePolicy: false,
    );
    final resTimeout = await timedOut.checkForUpdates(forceRefresh: true);
    expect(resTimeout.status, AppUpdateStatus.error);
    expect(resTimeout.errorMessage, contains('timed out'));
  });

  test('uses cached update info within cooldown and preserves existing app data', () async {
    SharedPreferences.setMockInitialValues({
      'yt_local_history': '[{"id":"h1","title":"Saved Video"}]',
      'yt_dark_mode': false,
    });

    var networkCalls = 0;
    final service = GitHubUpdateService(
      httpClient: MockClient((_) async {
        networkCalls++;
        return http.Response(jsonEncode(_releaseJson(tag: 'v1.4.0')), 200);
      }),
      packageInfoProvider: () async => _pkg('1.3.11'),
      fetchRemotePolicy: false,
    );

    final first = await service.checkForUpdates(forceRefresh: false);
    expect(first.fromCache, isFalse);
    expect(networkCalls, 1);

    final second = await service.checkForUpdates(forceRefresh: false);
    expect(second.fromCache, isTrue);
    expect(second.latestVersion, '1.4.0');
    expect(networkCalls, 1);

    // Existing app preferences remain untouched
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('yt_local_history'), '[{"id":"h1","title":"Saved Video"}]');
    expect(prefs.getBool('yt_dark_mode'), isFalse);
  });

  test('ApkDownloadService validates valid ZIP/APK downloads and rejects failures', () async {
    final tmpDir = await Directory.systemTemp.createTemp('apk_test_');
    addTearDown(() async {
      if (await tmpDir.exists()) await tmpDir.delete(recursive: true);
    });

    // Valid APK bytes (PK\x03\x04 ZIP header + payload)
    final validBytes = [0x50, 0x4B, 0x03, 0x04, ...List.filled(64, 1)];
    final validDownloader = ApkDownloadService(
      httpClient: MockClient.streaming((req, _) async {
        return http.StreamedResponse(
          Stream.value(validBytes),
          200,
          contentLength: validBytes.length,
        );
      }),
      directoryProvider: () async => tmpDir,
      minValidApkBytes: 32,
    );

    final pcts = <int>[];
    final path = await validDownloader.downloadApk(
      url: 'https://github.com/Anshumaankhare2403/YT-Downloader-With-Merger/releases/download/v1.4.0/app.apk',
      fileName: 'app.apk',
      onProgress: (_, _, pct) => pcts.add(pct),
    );
    expect(File(path).existsSync(), isTrue);
    expect(pcts.last, 100);

    // Corrupt non-APK file rejected and cleaned up
    final corruptDownloader = ApkDownloadService(
      httpClient: MockClient.streaming((req, _) async {
        return http.StreamedResponse(
          Stream.value(utf8.encode('<html>not an apk</html>' * 4)),
          200,
        );
      }),
      directoryProvider: () async => tmpDir,
      minValidApkBytes: 10,
    );

    await expectLater(
      corruptDownloader.downloadApk(
        url: 'https://github.com/Anshumaankhare2403/YT-Downloader-With-Merger/releases/download/v1.4.0/bad.apk',
        fileName: 'bad.apk',
        onProgress: (_, _, _) {},
      ),
      throwsException,
    );
    expect(File('${tmpDir.path}${Platform.pathSeparator}bad.apk').existsSync(), isFalse);
  });

  test('NotificationService handles permission denied, deduplication, and tap callback', () async {
    final adapter = _FakeNotificationAdapter();
    var tapped = false;
    final service = NotificationService(adapter: adapter);
    await service.initialize(onOpenUpdateScreen: () => tapped = true);

    // Permission denied: skips notification and does not mark version notified
    adapter.permissionGranted = false;
    final shownWhenDenied = await service.notifyUpdateAvailable(latestVersion: '1.4.0');
    expect(shownWhenDenied, isFalse);
    expect(adapter.shownCount, 0);

    // Permission granted: displays notification once, deduplicates repeat
    adapter.permissionGranted = true;
    final shownFirst = await service.notifyUpdateAvailable(latestVersion: '1.4.0');
    expect(shownFirst, isTrue);
    expect(adapter.shownCount, 1);
    expect(adapter.lastTitle, 'New Application Update Available!');
    expect(adapter.lastBody, contains('1.4.0'));

    final shownDuplicate = await service.notifyUpdateAvailable(latestVersion: '1.4.0');
    expect(shownDuplicate, isFalse);
    expect(adapter.shownCount, 1);

    // Notification tap triggers navigation callback
    adapter.simulateTap();
    expect(tapped, isTrue);
  });

  testWidgets('OptionalUpdateDialog offers Update Now & Later and UpdateScreen blocks bypass on mandatory update', (tester) async {
    final optionalInfo = AppUpdateInfo(
      installedVersion: '1.3.11',
      latestVersion: '1.4.0',
      status: AppUpdateStatus.optionalUpdate,
      releaseName: 'v1.4.0',
      releaseNotes: 'New updater UI',
      releasePageUrl: UpdateConfig.releasesPageUrl,
      apkDownloadUrl:
          'https://github.com/Anshumaankhare2403/YT-Downloader-With-Merger/releases/download/v1.4.0/app.apk',
      apkFileName: 'app.apk',
      apkFileSizeBytes: 51000000,
      checkedAt: DateTime.now(),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: OptionalUpdateDialog(
            updateInfo: optionalInfo,
            onUpdateNow: () {},
            onLater: () {},
          ),
        ),
      ),
    );
    expect(find.text('Update Now'), findsOneWidget);
    expect(find.text('Later'), findsOneWidget);

    final mandatoryInfo = AppUpdateInfo(
      installedVersion: '1.2.0',
      latestVersion: '1.4.0',
      minimumSupportedVersion: '1.3.0',
      status: AppUpdateStatus.mandatoryUpdate,
      releaseName: 'v1.4.0',
      releaseNotes: 'Critical security fix',
      releasePageUrl: UpdateConfig.releasesPageUrl,
      apkDownloadUrl:
          'https://github.com/Anshumaankhare2403/YT-Downloader-With-Merger/releases/download/v1.4.0/app.apk',
      apkFileName: 'app.apk',
      apkFileSizeBytes: 51000000,
      checkedAt: DateTime.now(),
    );

    final dummyUpdateService = GitHubUpdateService(
      httpClient: MockClient((_) async => http.Response('{}', 200)),
      packageInfoProvider: () async => _pkg('1.2.0'),
      fetchRemotePolicy: false,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: UpdateScreen(
          initialInfo: mandatoryInfo,
          updateService: dummyUpdateService,
          downloadService: ApkDownloadService(),
        ),
      ),
    );

    expect(find.text('Required App Update'), findsOneWidget);
    expect(find.text('Critical Update Required'), findsOneWidget);
    expect(find.text('Download & Install APK'), findsOneWidget);
    final popScope = tester.widget<PopScope>(find.byType(PopScope));
    expect(popScope.canPop, isFalse);
  });

  testWidgets('YtDownloaderApp checks for updates on startup and app resume', (tester) async {
    var checks = 0;
    final adapter = _FakeNotificationAdapter();
    final mockUpdateService = GitHubUpdateService(
      httpClient: MockClient((_) async {
        checks++;
        return http.Response(jsonEncode(_releaseJson(tag: 'v1.4.0')), 200);
      }),
      packageInfoProvider: () async => _pkg('1.4.0'),
      fetchRemotePolicy: false,
    );

    await tester.pumpWidget(
      YtDownloaderApp(
        skipSplashDelay: true,
        updateService: mockUpdateService,
        notificationService: NotificationService(adapter: adapter),
      ),
    );
    await tester.pumpAndSettle();
    expect(checks, greaterThanOrEqualTo(1));

    // Simulate app returning from background to foreground
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    // Subsequent check hits cooldown cache cleanly without throwing
    expect(find.text('YT Downloader'), findsNothing); // RichText splits YT & Downloader
    expect(find.text('Downloader'), findsOneWidget);
  });
}
