import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:socket_io_client/socket_io_client.dart' as io;

import '../models/media_models.dart';

class ApiService {
  String baseUrl;
  String sessionToken;
  io.Socket? _socket;

  ApiService({
    this.baseUrl = 'http://10.0.2.2:5000',
    this.sessionToken = '',
  });

  String get normalizedBaseUrl => baseUrl.trim().replaceAll(RegExp(r'/+$'), '');

  Map<String, String> get _headers => {
        'Content-Type': 'application/json',
        if (sessionToken.trim().isNotEmpty) 'x-session-token': sessionToken.trim(),
      };

  Uri _uri(String path) => Uri.parse('$normalizedBaseUrl$path');

  Future<bool> checkHealth() async {
    try {
      final res = await http
          .get(_uri('/api/health'), headers: _headers)
          .timeout(const Duration(seconds: 4));
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  Future<MediaMetadata> fetchMetadata(String url) async {
    final res = await http
        .post(
          _uri('/api/metadata'),
          headers: _headers,
          body: jsonEncode({'url': url}),
        )
        .timeout(const Duration(seconds: 50));

    final body = jsonDecode(res.body) as Map<String, dynamic>;
    if (res.statusCode >= 400 || body['success'] == false) {
      throw Exception(body['error'] ?? 'Failed to inspect media URL.');
    }
    return MediaMetadata.fromJson(body['data'] as Map<String, dynamic>);
  }

  Future<DownloadTask> startDownload({
    required String url,
    required String mode,
    String? videoFormatId,
    String? audioFormatId,
    String? customFilename,
    String? title,
    String? thumbnail,
    bool convertToMp3 = false,
  }) async {
    final res = await http
        .post(
          _uri('/api/downloads'),
          headers: _headers,
          body: jsonEncode({
            'url': url,
            'mode': mode,
            'videoFormatId': ?videoFormatId,
            'audioFormatId': ?audioFormatId,
            if (customFilename != null && customFilename.isNotEmpty)
              'customFilename': customFilename,
            'title': ?title,
            'thumbnail': ?thumbnail,
            'convertToMp3': convertToMp3,
          }),
        )
        .timeout(const Duration(seconds: 20));

    final body = jsonDecode(res.body) as Map<String, dynamic>;
    if (res.statusCode >= 400 || body['success'] == false) {
      throw Exception(body['error'] ?? 'Could not start download.');
    }
    return DownloadTask.fromJson(body['data'] as Map<String, dynamic>);
  }

  Future<void> cancelDownload(String taskId) async {
    final res = await http
        .post(_uri('/api/downloads/$taskId/cancel'), headers: _headers)
        .timeout(const Duration(seconds: 10));
    if (res.statusCode >= 400) {
      final body = jsonDecode(res.body) as Map<String, dynamic>;
      throw Exception(body['error'] ?? 'Failed to cancel task.');
    }
  }

  Future<List<DownloadTask>> getActiveDownloads() async {
    final res = await http
        .get(_uri('/api/downloads'), headers: _headers)
        .timeout(const Duration(seconds: 10));
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    if (res.statusCode >= 400) {
      throw Exception(body['error'] ?? 'Failed to load downloads.');
    }
    final list = body['data'] as List? ?? [];
    return list
        .whereType<Map<String, dynamic>>()
        .map(DownloadTask.fromJson)
        .toList();
  }

  Future<List<HistoryItem>> getDownloadHistory() async {
    final res = await http
        .get(_uri('/api/downloads/history'), headers: _headers)
        .timeout(const Duration(seconds: 10));
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    if (res.statusCode >= 400) {
      throw Exception(body['error'] ?? 'Failed to load history.');
    }
    final list = body['data'] as List? ?? [];
    return list
        .whereType<Map<String, dynamic>>()
        .map(HistoryItem.fromJson)
        .toList();
  }

  Future<List<HistoryItem>> deleteHistoryItem(String id) async {
    final res = await http
        .delete(_uri('/api/downloads/history/$id'), headers: _headers)
        .timeout(const Duration(seconds: 10));
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    final list = body['data'] as List? ?? [];
    return list
        .whereType<Map<String, dynamic>>()
        .map(HistoryItem.fromJson)
        .toList();
  }

  Future<List<HistoryItem>> clearDownloadHistory() async {
    final res = await http
        .delete(_uri('/api/downloads/history'), headers: _headers)
        .timeout(const Duration(seconds: 10));
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    final list = body['data'] as List? ?? [];
    return list
        .whereType<Map<String, dynamic>>()
        .map(HistoryItem.fromJson)
        .toList();
  }

  Future<String> saveFileToDevice(
    String taskId,
    String fileName, {
    void Function(int received, int total)? onProgress,
  }) async {
    final client = http.Client();
    try {
      final request = http.Request('GET', _uri('/api/downloads/$taskId/file'));
      request.headers.addAll(_headers);
      final streamed = await client.send(request);

      if (streamed.statusCode >= 400) {
        throw Exception('File not available on backend (HTTP ${streamed.statusCode}).');
      }

      Directory? targetDir;
      try {
        targetDir = await getDownloadsDirectory();
      } catch (_) {}
      targetDir ??= await getApplicationDocumentsDirectory();

      final safeName = fileName.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
      final destFile = File('${targetDir.path}${Platform.pathSeparator}$safeName');
      final sink = destFile.openWrite();

      final total = streamed.contentLength ?? 0;
      var received = 0;

      await for (final chunk in streamed.stream) {
        sink.add(chunk);
        received += chunk.length;
        onProgress?.call(received, total);
      }

      await sink.flush();
      await sink.close();
      return destFile.path;
    } finally {
      client.close();
    }
  }

  Future<Map<String, dynamic>> checkForGitHubUpdate(String currentVersion) async {
    final res = await http.get(
      Uri.parse(
        'https://api.github.com/repos/Anshumaankhare2403/YT-Downloader-With-Merger/releases/latest',
      ),
      headers: {
        'User-Agent': 'YT-Downloader-Mobile/$currentVersion',
        'Accept': 'application/vnd.github+json',
      },
    ).timeout(const Duration(seconds: 8));

    if (res.statusCode == 200) {
      final data = jsonDecode(res.body) as Map<String, dynamic>;
      final tag = (data['tag_name'] ?? '').toString().replaceFirst(RegExp(r'^v'), '');
      return {
        'success': true,
        'latestVersion': tag,
        'releaseName': (data['name'] ?? 'v$tag').toString(),
        'releaseUrl': (data['html_url'] ?? '').toString(),
      };
    }

    return {
      'success': false,
      'error': 'HTTP ${res.statusCode}',
    };
  }

  void connectSocket({
    required void Function(bool connected) onConnectionChanged,
    required void Function(List<DownloadTask> snapshot) onSnapshot,
    required void Function(DownloadTask updated) onProgress,
  }) {
    disconnectSocket();

    final builder = io.OptionBuilder()
        .setTransports(['websocket', 'polling'])
        .enableReconnection()
        .setReconnectionAttempts(10);

    if (sessionToken.trim().isNotEmpty) {
      builder.setAuth({'token': sessionToken.trim()});
      builder.setQuery({'token': sessionToken.trim()});
    }

    final socket = io.io(normalizedBaseUrl, builder.build());
    _socket = socket;

    socket.onConnect((_) => onConnectionChanged(true));
    socket.onDisconnect((_) => onConnectionChanged(false));
    socket.onConnectError((_) => onConnectionChanged(false));

    socket.on('download:snapshot', (data) {
      if (data is List) {
        final tasks = data
            .whereType<Map<String, dynamic>>()
            .map(DownloadTask.fromJson)
            .toList();
        onSnapshot(tasks);
      }
    });

    socket.on('download:progress', (data) {
      if (data is Map<String, dynamic>) {
        onProgress(DownloadTask.fromJson(data));
      } else if (data is Map) {
        onProgress(
          DownloadTask.fromJson(Map<String, dynamic>.from(data)),
        );
      }
    });
  }

  void disconnectSocket() {
    _socket?.dispose();
    _socket = null;
  }
}
