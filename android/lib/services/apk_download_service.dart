import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../config/update_config.dart';

enum ApkInstallResult {
  launched,
  permissionRequired,
}

class ApkDownloadService {
  static const MethodChannel _updaterChannel =
      MethodChannel('com.ytdownloader/updater');

  final http.Client _http;
  final bool _ownsClient;
  final Future<Directory> Function()? directoryProvider;
  final int minValidApkBytes;

  bool _isCanceled = false;

  ApkDownloadService({
    http.Client? httpClient,
    this.directoryProvider,
    this.minValidApkBytes = UpdateConfig.minValidApkBytes,
  })  : _http = httpClient ?? http.Client(),
        _ownsClient = httpClient == null;

  void cancelDownload() {
    _isCanceled = true;
  }

  void dispose() {
    if (_ownsClient) {
      _http.close();
    }
  }

  Future<Directory> _resolveDownloadDirectory() async {
    if (directoryProvider != null) {
      return directoryProvider!();
    }
    try {
      final external = await getExternalStorageDirectory();
      if (external != null) return external;
    } catch (_) {}
    return getTemporaryDirectory();
  }

  Future<String> downloadApk({
    required String url,
    required String fileName,
    int expectedBytes = 0,
    required void Function(int receivedBytes, int totalBytes, int percentage)
        onProgress,
  }) async {
    if (!UpdateConfig.isTrustedGitHubUrl(url)) {
      throw ArgumentError(
        'Refusing to download APK from untrusted URL. Only HTTPS GitHub Release URLs are permitted.',
      );
    }

    _isCanceled = false;
    final dir = await _resolveDownloadDirectory();
    final safeName = fileName.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final finalName = safeName.toLowerCase().endsWith('.apk')
        ? safeName
        : '$safeName.apk';
    final destFile = File('${dir.path}${Platform.pathSeparator}$finalName');
    if (await destFile.exists()) {
      await destFile.delete();
    }

    final req = http.Request('GET', Uri.parse(url));
    req.headers['User-Agent'] = 'YT-Downloader-Android';
    req.headers['Accept'] = 'application/octet-stream';

    final response =
        await _http.send(req).timeout(UpdateConfig.apkDownloadTimeout);

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw HttpException(
        'APK download failed with HTTP ${response.statusCode}',
        uri: Uri.parse(url),
      );
    }

    final totalBytes = (response.contentLength != null && response.contentLength! > 0)
        ? response.contentLength!
        : expectedBytes;

    var receivedBytes = 0;
    var lastReportedPct = -1;
    final sink = destFile.openWrite();

    try {
      await for (final chunk in response.stream) {
        if (_isCanceled) {
          throw Exception('APK download canceled.');
        }
        sink.add(chunk);
        receivedBytes += chunk.length;

        final pct = totalBytes > 0
            ? ((receivedBytes / totalBytes) * 100).round().clamp(0, 100)
            : 0;
        if (pct != lastReportedPct || receivedBytes == totalBytes) {
          lastReportedPct = pct;
          onProgress(receivedBytes, totalBytes, pct);
        }
      }
      await sink.flush();
      await sink.close();

      await validateDownloadedApk(
        file: destFile,
        expectedTotalBytes: totalBytes,
        minBytes: minValidApkBytes,
      );
      onProgress(receivedBytes, receivedBytes, 100);
      return destFile.path;
    } catch (e) {
      try {
        await sink.close();
      } catch (_) {}
      try {
        if (await destFile.exists()) await destFile.delete();
      } catch (_) {}
      rethrow;
    }
  }

  /// Verifies non-empty size, exact Content-Length match (if reported), and
  /// ZIP local file header magic bytes (`PK\x03\x04`) present in valid APKs.
  static Future<void> validateDownloadedApk({
    required File file,
    int expectedTotalBytes = 0,
    int minBytes = UpdateConfig.minValidApkBytes,
  }) async {
    if (!await file.exists()) {
      throw Exception('Downloaded APK file could not be found.');
    }
    final size = await file.length();
    if (size <= 0 || size < minBytes) {
      throw Exception(
        'Downloaded file is incomplete or invalid ($size bytes).',
      );
    }
    if (expectedTotalBytes > 0 && size != expectedTotalBytes) {
      throw Exception(
        'APK download size mismatch ($size of $expectedTotalBytes bytes received).',
      );
    }

    final raf = await file.open();
    try {
      final header = await raf.read(4);
      final isZipHeader = header.length == 4 &&
          header[0] == 0x50 &&
          header[1] == 0x4B &&
          header[2] == 0x03 &&
          header[3] == 0x04;
      if (!isZipHeader) {
        throw Exception('Downloaded file is not a valid Android APK package.');
      }
    } finally {
      await raf.close();
    }
  }

  Future<bool> canRequestPackageInstalls() async {
    final res = await _updaterChannel.invokeMethod<bool>('canRequestPackageInstalls');
    return res ?? false;
  }

  Future<void> openUnknownSourcesSettings() async {
    await _updaterChannel.invokeMethod('openUnknownSourcesSettings');
  }

  Future<ApkInstallResult> installApk(String filePath) async {
    final res = await _updaterChannel.invokeMethod<Map<dynamic, dynamic>>(
      'installApk',
      {'filePath': filePath},
    );
    final status = res?['status']?.toString() ?? 'launched';
    if (status == 'permission_required') {
      return ApkInstallResult.permissionRequired;
    }
    return ApkInstallResult.launched;
  }
}
