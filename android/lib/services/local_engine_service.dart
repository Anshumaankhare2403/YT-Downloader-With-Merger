import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart' show VideoId;

import '../models/media_models.dart';

class _InnertubeClientProfile {
  final String clientName;
  final String clientId;
  final String clientVersion;
  final String userAgent;
  final Map<String, dynamic> extraClientFields;

  const _InnertubeClientProfile({
    required this.clientName,
    required this.clientId,
    required this.clientVersion,
    required this.userAgent,
    required this.extraClientFields,
  });
}

class InnertubeStreamItem {
  final int tag;
  final String url;
  final String container; // 'mp4' or 'webm'
  final String mimeType;
  final String? videoCodec;
  final String? audioCodec;
  final String qualityLabel;
  final int? width;
  final int? height;
  final int? fps;
  final int bitrate;
  final int contentLength;
  final bool isEstimate;
  final bool hasVideo;
  final bool hasAudio;
  final String? audioTrackId;
  final String? audioTrackName;
  final bool isOriginalAudio;

  const InnertubeStreamItem({
    required this.tag,
    required this.url,
    required this.container,
    required this.mimeType,
    this.videoCodec,
    this.audioCodec,
    required this.qualityLabel,
    this.width,
    this.height,
    this.fps,
    required this.bitrate,
    required this.contentLength,
    required this.isEstimate,
    required this.hasVideo,
    required this.hasAudio,
    this.audioTrackId,
    this.audioTrackName,
    required this.isOriginalAudio,
  });

  bool get isVideoOnly => hasVideo && !hasAudio;
  bool get isAudioOnly => hasAudio && !hasVideo;
  bool get isMuxed => hasVideo && hasAudio;
}

class InnertubeManifest {
  final String videoId;
  final String title;
  final String author;
  final Duration duration;
  final String description;
  final String thumbnailUrl;
  final String userAgent;
  final List<InnertubeStreamItem> streams;

  const InnertubeManifest({
    required this.videoId,
    required this.title,
    required this.author,
    required this.duration,
    required this.description,
    required this.thumbnailUrl,
    required this.userAgent,
    required this.streams,
  });

  List<InnertubeStreamItem> get videoOnly =>
      streams.where((s) => s.isVideoOnly).toList();
  List<InnertubeStreamItem> get audioOnly =>
      streams.where((s) => s.isAudioOnly).toList();
  List<InnertubeStreamItem> get muxed =>
      streams.where((s) => s.isMuxed).toList();
}

class LocalEngineService {
  static const MethodChannel _mediaChannel =
      MethodChannel('com.ytdownloader/media');
  static const EventChannel _muxProgressChannel =
      EventChannel('com.ytdownloader/mux_progress');

  static const String _watchUserAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/146.0.0.0 Safari/537.36';

  static const int _downloadChunkBytes = 2 * 1024 * 1024; // 2 MB per Range GET
  static const int _defaultSts = 20800001;

  static const List<_InnertubeClientProfile> _clientProfiles = [
    _InnertubeClientProfile(
      clientName: 'VISIONOS',
      clientId: '101',
      clientVersion: '1.02',
      userAgent:
          'Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 '
          '(KHTML, like Gecko) Version/26.0 Safari/605.1.15',
      extraClientFields: {
        'deviceMake': 'Apple',
        'deviceModel': 'RealityDevice17,1',
        'osName': 'visionOS',
        'osVersion': '26.5.23O471',
      },
    ),
    _InnertubeClientProfile(
      clientName: 'IOS',
      clientId: '5',
      clientVersion: '20.10.4',
      userAgent:
          'com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)',
      extraClientFields: {
        'deviceMake': 'Apple',
        'deviceModel': 'iPhone16,2',
        'osName': 'iPhone',
        'osVersion': '18.3.2.22D82',
      },
    ),
  ];

  final http.Client _http;
  final bool _ownsHttpClient;
  final Map<String, InnertubeManifest> _manifestCache = {};
  final Set<String> _canceledTaskIds = {};

  LocalEngineService({http.Client? httpClient})
      : _http = httpClient ?? http.Client(),
        _ownsHttpClient = httpClient == null;

  void dispose() {
    if (_ownsHttpClient) {
      _http.close();
    }
  }

  Future<bool> checkOnline() async {
    try {
      final result = await InternetAddress.lookup('www.youtube.com')
          .timeout(const Duration(seconds: 3));
      return result.isNotEmpty && result.first.rawAddress.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  String _formatDuration(Duration? d) {
    if (d == null || d.inSeconds <= 0) return '0:00';
    final hrs = d.inHours;
    final mins = d.inMinutes.remainder(60);
    final secs = d.inSeconds.remainder(60);
    if (hrs > 0) {
      return '$hrs:${mins.toString().padLeft(2, '0')}:${secs.toString().padLeft(2, '0')}';
    }
    return '$mins:${secs.toString().padLeft(2, '0')}';
  }

  static String formatBytes(int bytes) {
    if (bytes <= 0) return '0 B';
    const units = ['B', 'KB', 'MB', 'GB'];
    var val = bytes.toDouble();
    var idx = 0;
    while (val >= 1024 && idx < units.length - 1) {
      val /= 1024;
      idx++;
    }
    return '${val.toStringAsFixed(idx == 0 ? 0 : 2)} ${units[idx]}';
  }

  String _formatSpeed(double bytesPerSec) {
    if (bytesPerSec <= 0 || bytesPerSec.isNaN) return '0 KB/s';
    return '${formatBytes(bytesPerSec.round())}/s';
  }

  String _formatEta(int? seconds) {
    if (seconds == null || seconds < 0) return 'Calculating...';
    if (seconds < 60) return '${seconds}s';
    final mins = seconds ~/ 60;
    final secs = seconds % 60;
    return '${mins}m ${secs}s';
  }

  String _sanitizeFilename(String name) {
    final cleaned = name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_').trim();
    return cleaned.isEmpty
        ? 'yt_download_${DateTime.now().millisecondsSinceEpoch}'
        : cleaned;
  }

  String _extractVideoId(String url) {
    final trimmed = url.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError('Please enter a media URL.');
    }
    final parsedUri = Uri.tryParse(trimmed);
    final host = parsedUri?.host.toLowerCase() ?? '';
    if (host.contains('instagram.com') ||
        host.contains('facebook.com') ||
        host.contains('fb.watch')) {
      throw UnsupportedError(
        'Instagram and Facebook links require PC Engine mode (Settings → Engine Connection). Standalone mode supports YouTube URLs.',
      );
    }
    final parsed = VideoId.parseVideoId(trimmed);
    if (parsed != null && parsed.isNotEmpty) {
      return parsed;
    }
    throw ArgumentError('Invalid YouTube URL or video ID: $trimmed');
  }

  Future<InnertubeManifest> _fetchManifest(String videoId) async {
    final watchResp = await _http.get(
      Uri.parse(
        'https://www.youtube.com/watch?v=$videoId&bpctr=9999999999&has_verified=1',
      ),
      headers: const {
        'User-Agent': _watchUserAgent,
        'Accept-Language': 'en-us,en;q=0.5',
        'Cookie': 'PREF=hl=en&tz=UTC; SOCS=CAI',
      },
    ).timeout(const Duration(seconds: 15));

    if (watchResp.statusCode < 200 || watchResp.statusCode >= 300) {
      throw Exception(
        'Failed to reach YouTube watch page (HTTP ${watchResp.statusCode}).',
      );
    }

    final html = utf8.decode(watchResp.bodyBytes, allowMalformed: true);
    final cookieMap = <String, String>{
      'PREF': 'hl=en&tz=UTC',
      'SOCS': 'CAI',
    };
    final setCookieHeader = watchResp.headers['set-cookie'] ?? '';
    if (setCookieHeader.isNotEmpty) {
      // Split combined Set-Cookie header only before key= pairs (not commas inside Expires dates)
      for (final raw in setCookieHeader.split(RegExp(r',(?=[^ ;]+=)'))) {
        final pair = raw.split(';').first.trim();
        final eq = pair.indexOf('=');
        if (eq > 0) {
          cookieMap[pair.substring(0, eq).trim()] =
              pair.substring(eq + 1).trim();
        }
      }
    }
    final cookieString =
        cookieMap.entries.map((e) => '${e.key}=${e.value}').join('; ');

    final visitorData = (RegExp(r'"VISITOR_DATA"\s*:\s*"([^"]+)"')
                .firstMatch(html) ??
            RegExp(r'"visitorData"\s*:\s*"([^"]+)"').firstMatch(html))
        ?.group(1);

    final stsMatch = RegExp(r'"STS"\s*:\s*(\d+)').firstMatch(html);
    final sts = int.tryParse(stsMatch?.group(1) ?? '') ?? _defaultSts;

    String? lastReason;

    for (final profile in _clientProfiles) {
      final playerResp = await _http.post(
        Uri.parse(
          'https://www.youtube.com/youtubei/v1/player?prettyPrint=false',
        ),
        headers: {
          'User-Agent': profile.userAgent,
          'Content-Type': 'application/json',
          'X-Youtube-Client-Name': profile.clientId,
          'X-Youtube-Client-Version': profile.clientVersion,
          'Origin': 'https://www.youtube.com',
          'X-Goog-Visitor-Id': ?visitorData,
          'Cookie': cookieString,
        },
        body: jsonEncode({
          'context': {
            'client': {
              'clientName': profile.clientName,
              'clientVersion': profile.clientVersion,
              'userAgent': profile.userAgent,
              'hl': 'en',
              'timeZone': 'UTC',
              'utcOffsetMinutes': 0,
              'visitorData': ?visitorData,
              ...profile.extraClientFields,
            },
          },
          'videoId': videoId,
          'playbackContext': {
            'contentPlaybackContext': {
              'html5Preference': 'HTML5_PREF_WANTS',
              'signatureTimestamp': sts,
            },
          },
          'contentCheckOk': true,
          'racyCheckOk': true,
        }),
      ).timeout(const Duration(seconds: 15));

      if (playerResp.statusCode < 200 || playerResp.statusCode >= 300) {
        lastReason =
            '${profile.clientName} returned HTTP ${playerResp.statusCode}';
        continue;
      }

      final decoded = jsonDecode(utf8.decode(playerResp.bodyBytes));
      if (decoded is! Map<String, dynamic>) {
        lastReason = '${profile.clientName} returned an invalid JSON payload';
        continue;
      }

      final playability = decoded['playabilityStatus'] as Map<String, dynamic>?;
      final status = playability?['status']?.toString();
      if (status != null && status != 'OK') {
        lastReason = playability?['reason']?.toString() ??
            playability?['messages']?.toString() ??
            'Playback status: $status';
        continue;
      }

      final manifest = parseInnertubePlayerResponse(
        videoId: videoId,
        playerJson: decoded,
        userAgent: profile.userAgent,
      );
      if (manifest.streams.isNotEmpty) {
        _manifestCache[videoId] = manifest;
        return manifest;
      }
      lastReason = 'No playable direct streams returned by ${profile.clientName}';
    }

    throw Exception(
      lastReason ?? 'Could not extract downloadable streams for this video.',
    );
  }

  @visibleForTesting
  static InnertubeManifest parseInnertubePlayerResponse({
    required String videoId,
    required Map<String, dynamic> playerJson,
    required String userAgent,
  }) {
    final details = playerJson['videoDetails'] as Map<String, dynamic>? ?? {};
    final durationSecs =
        int.tryParse(details['lengthSeconds']?.toString() ?? '') ?? 0;
    final thumbs =
        (details['thumbnail']?['thumbnails'] as List? ?? const []).whereType<Map>();
    String thumbnailUrl = 'https://i.ytimg.com/vi/$videoId/hqdefault.jpg';
    var bestThumbWidth = -1;
    for (final t in thumbs) {
      final url = t['url']?.toString() ?? '';
      final width = (t['width'] is num) ? (t['width'] as num).toInt() : 0;
      if (url.startsWith('http') && width >= bestThumbWidth) {
        bestThumbWidth = width;
        thumbnailUrl = url;
      }
    }

    final streamingData =
        playerJson['streamingData'] as Map<String, dynamic>? ?? {};
    final rawFormats = <Map<String, dynamic>>[
      ...(streamingData['formats'] as List? ?? const [])
          .whereType<Map<String, dynamic>>(),
      ...(streamingData['adaptiveFormats'] as List? ?? const [])
          .whereType<Map<String, dynamic>>(),
    ];

    final parsedStreams = <InnertubeStreamItem>[];
    for (final item in rawFormats) {
      final rawUrl = item['url']?.toString().trim() ?? '';
      final parsedUri = Uri.tryParse(rawUrl);
      if (parsedUri == null ||
          !parsedUri.hasScheme ||
          !parsedUri.hasAuthority ||
          parsedUri.host.isEmpty) {
        continue;
      }

      final mimeType = item['mimeType']?.toString() ?? '';
      if (mimeType.isEmpty) continue;
      final isVideo = mimeType.startsWith('video/');
      final isAudio = mimeType.startsWith('audio/');
      if (!isVideo && !isAudio) continue;

      final containerMatch =
          RegExp(r'^(?:video|audio)/([a-zA-Z0-9]+)').firstMatch(mimeType);
      final container = containerMatch?.group(1)?.toLowerCase() ?? 'mp4';
      if (container != 'mp4' && container != 'webm') continue;

      final codecsMatch =
          RegExp(r'codecs="([^"]+)"').firstMatch(mimeType);
      final codecs = (codecsMatch?.group(1) ?? '')
          .split(',')
          .map((c) => c.trim())
          .where((c) => c.isNotEmpty)
          .toList();

      final itag = (item['itag'] is num)
          ? (item['itag'] as num).toInt()
          : int.tryParse(item['itag']?.toString() ?? '');
      if (itag == null) continue;

      final width =
          item['width'] is num ? (item['width'] as num).toInt() : null;
      final height =
          item['height'] is num ? (item['height'] as num).toInt() : null;
      final fps = item['fps'] is num ? (item['fps'] as num).toInt() : null;
      final bitrate = (item['bitrate'] is num)
          ? (item['bitrate'] as num).toInt()
          : (item['averageBitrate'] is num
              ? (item['averageBitrate'] as num).toInt()
              : 0);

      final explicitLen =
          int.tryParse(item['contentLength']?.toString() ?? '') ?? 0;
      final isEstimate = explicitLen <= 0;
      final contentLength = explicitLen > 0
          ? explicitLen
          : (bitrate > 0 && durationSecs > 0
              ? ((bitrate * durationSecs) ~/ 8)
              : 0);

      final hasEmbeddedMuxed = isVideo && codecs.length > 1;
      String? videoCodec;
      String? audioCodec;
      if (isVideo) {
        videoCodec = codecs.isNotEmpty ? codecs.first : 'avc1';
        if (hasEmbeddedMuxed) {
          audioCodec = codecs.sublist(1).join(',');
        }
      } else {
        audioCodec = codecs.isNotEmpty ? codecs.first : 'mp4a.40.2';
      }

      final audioTrack = item['audioTrack'] as Map<String, dynamic>?;
      final audioTrackId = audioTrack?['id']?.toString();
      final audioTrackName = audioTrack?['displayName']?.toString();
      final isOrigAudio = audioTrack?['audioIsDefault'] == true ||
          (isAudio && audioTrack == null);

      final qualityLabel = item['qualityLabel']?.toString() ??
          (height != null
              ? '${height}p'
              : '${(bitrate / 1000).round()} kbps');

      parsedStreams.add(
        InnertubeStreamItem(
          tag: itag,
          url: rawUrl,
          container: container,
          mimeType: mimeType,
          videoCodec: videoCodec,
          audioCodec: audioCodec,
          qualityLabel: qualityLabel,
          width: width,
          height: height,
          fps: fps,
          bitrate: bitrate,
          contentLength: contentLength,
          isEstimate: isEstimate,
          hasVideo: isVideo,
          hasAudio: isAudio || hasEmbeddedMuxed,
          audioTrackId: audioTrackId,
          audioTrackName: audioTrackName,
          isOriginalAudio: isOrigAudio,
        ),
      );
    }

    return InnertubeManifest(
      videoId: videoId,
      title: (details['title']?.toString().trim().isNotEmpty == true)
          ? details['title'].toString().trim()
          : 'YouTube Video ($videoId)',
      author: (details['author']?.toString().trim().isNotEmpty == true)
          ? details['author'].toString().trim()
          : 'Unknown creator',
      duration: Duration(seconds: durationSecs),
      description: details['shortDescription']?.toString() ?? '',
      thumbnailUrl: thumbnailUrl,
      userAgent: userAgent,
      streams: parsedStreams,
    );
  }

  Future<MediaMetadata> fetchMetadata(String url) async {
    final videoId = _extractVideoId(url);
    final manifest = await _fetchManifest(videoId);

    final videoFormats = <MediaFormat>[];
    for (final v in manifest.videoOnly) {
      final h = v.height ?? 0;
      final w = v.width ?? 0;
      videoFormats.add(
        MediaFormat(
          formatId: v.tag.toString(),
          ext: v.container,
          qualityLabel: h > 0 ? '${h}p' : v.qualityLabel,
          resolution: (w > 0 && h > 0) ? '${w}x$h' : v.qualityLabel,
          height: v.height,
          fps: v.fps,
          vcodec: v.videoCodec ?? 'unknown',
          acodec: 'none',
          filesize: v.contentLength,
          sizeFormatted: formatBytes(v.contentLength),
          isEstimate: v.isEstimate,
          type: 'video_only',
          hasVideo: true,
          hasAudio: false,
          isOriginalAudio: false,
        ),
      );
    }

    for (final m in manifest.muxed) {
      final h = m.height ?? 0;
      final w = m.width ?? 0;
      videoFormats.add(
        MediaFormat(
          formatId: m.tag.toString(),
          ext: m.container,
          qualityLabel: h > 0 ? '${h}p' : m.qualityLabel,
          resolution: (w > 0 && h > 0) ? '${w}x$h' : m.qualityLabel,
          height: m.height,
          fps: m.fps,
          vcodec: m.videoCodec ?? 'unknown',
          acodec: m.audioCodec ?? 'mp4a',
          filesize: m.contentLength,
          sizeFormatted: formatBytes(m.contentLength),
          isEstimate: m.isEstimate,
          type: 'muxed',
          hasVideo: true,
          hasAudio: true,
          isOriginalAudio: true,
        ),
      );
    }

    // Prefer higher resolution, MP4 (MediaMuxer compatible), H.264/avc1 over AV1/VP9, then higher FPS
    videoFormats.sort((a, b) {
      final hDiff = (b.height ?? 0) - (a.height ?? 0);
      if (hDiff != 0) return hDiff;
      final aMp4 = a.ext == 'mp4' ? 1 : 0;
      final bMp4 = b.ext == 'mp4' ? 1 : 0;
      if (bMp4 != aMp4) return bMp4 - aMp4;
      final aAvc = a.vcodec.startsWith('avc') ? 1 : 0;
      final bAvc = b.vcodec.startsWith('avc') ? 1 : 0;
      if (bAvc != aAvc) return bAvc - aAvc;
      return (b.fps ?? 0) - (a.fps ?? 0);
    });

    final audioFormats = <MediaFormat>[];
    final langMap = <String, AudioLanguageOption>{};

    for (final a in manifest.audioOnly) {
      final langCode = a.audioTrackId;
      final langLabel = a.audioTrackName;
      final isOrig = a.isOriginalAudio;

      if (langCode != null && langCode.isNotEmpty) {
        final existing = langMap[langCode];
        if (existing == null || (isOrig && !existing.isOriginal)) {
          langMap[langCode] = AudioLanguageOption(
            code: langCode,
            label: langLabel ?? langCode.toUpperCase(),
            isOriginal: isOrig,
          );
        }
      }

      final kbps = (a.bitrate / 1000).round();
      audioFormats.add(
        MediaFormat(
          formatId: '${a.tag}:${langCode ?? ''}',
          ext: a.container == 'mp4' ? 'm4a' : a.container,
          qualityLabel: '$kbps kbps',
          resolution: 'Audio only',
          vcodec: 'none',
          acodec: a.audioCodec ?? 'unknown',
          abr: kbps,
          filesize: a.contentLength,
          sizeFormatted: formatBytes(a.contentLength),
          isEstimate: a.isEstimate,
          type: 'audio_only',
          hasVideo: false,
          hasAudio: true,
          language: langCode,
          languageLabel: langLabel,
          isOriginalAudio: isOrig,
        ),
      );
    }

    audioFormats.sort((a, b) {
      if (a.isOriginalAudio != b.isOriginalAudio) {
        return a.isOriginalAudio ? -1 : 1;
      }
      final aM4a = a.ext == 'm4a' ? 1 : 0;
      final bM4a = b.ext == 'm4a' ? 1 : 0;
      if (bM4a != aM4a) return bM4a - aM4a;
      return (b.abr ?? 0) - (a.abr ?? 0);
    });

    final languages = langMap.values.toList()
      ..sort((a, b) {
        if (a.isOriginal != b.isOriginal) return a.isOriginal ? -1 : 1;
        return a.label.compareTo(b.label);
      });

    final defaultLang = languages
            .where((l) => l.isOriginal)
            .map((l) => l.code)
            .firstOrNull ??
        languages.firstOrNull?.code;

    return MediaMetadata(
      id: videoId,
      title: manifest.title,
      thumbnail: manifest.thumbnailUrl,
      durationFormatted: _formatDuration(manifest.duration),
      uploader: manifest.author,
      webpageUrl: 'https://www.youtube.com/watch?v=$videoId',
      description: manifest.description,
      originalLanguage: defaultLang,
      originalLanguageLabel:
          languages.where((l) => l.isOriginal).map((l) => l.label).firstOrNull,
      defaultAudioLanguage: defaultLang,
      audioLanguages: languages,
      formats: [...videoFormats, ...audioFormats],
      videoFormats: videoFormats,
      audioFormats: audioFormats,
    );
  }

  void cancelTask(String taskId) {
    _canceledTaskIds.add(taskId);
  }

  Future<void> openSavedFile(String uriOrPath, String mimeType) async {
    await _mediaChannel.invokeMethod('openFile', {
      'uriOrPath': uriOrPath,
      'mimeType': mimeType,
    });
  }

  Future<DownloadTask> executeDownload({
    required DownloadTask initialTask,
    required void Function(DownloadTask updated) onProgress,
  }) async {
    final taskId = initialTask.id;
    _canceledTaskIds.remove(taskId);

    var current = initialTask;
    void emit({
      String? status,
      String? phase,
      int? progress,
      int? downloadedBytes,
      int? totalBytes,
      String? speedFormatted,
      String? etaFormatted,
      String? outputPath,
      String? error,
    }) {
      current = DownloadTask(
        id: current.id,
        url: current.url,
        mode: current.mode,
        videoFormatId: current.videoFormatId,
        audioFormatId: current.audioFormatId,
        convertToMp3: current.convertToMp3,
        status: status ?? current.status,
        phase: phase ?? current.phase,
        progress: progress ?? current.progress,
        downloadedBytes: downloadedBytes ?? current.downloadedBytes,
        totalBytes: totalBytes ?? current.totalBytes,
        speedFormatted: speedFormatted ?? current.speedFormatted,
        etaFormatted: etaFormatted ?? current.etaFormatted,
        title: current.title,
        outputPath: outputPath ?? current.outputPath,
        error: error,
      );
      onProgress(current);
    }

    final tempDir = await getTemporaryDirectory();
    final tempFiles = <File>[];

    try {
      emit(
        status: 'fetching_info',
        phase: 'Preparing stream manifest...',
        progress: 2,
      );
      final videoId = _extractVideoId(current.url);
      var manifest = _manifestCache[videoId] ?? await _fetchManifest(videoId);

      final baseName = _sanitizeFilename(current.title);

      Future<void> downloadWithRefreshRetry({
        required InnertubeStreamItem Function(InnertubeManifest m) selectStream,
        required File dest,
        required int weightScale,
        required int offset,
      }) async {
        final primaryStream = selectStream(manifest);
        try {
          await _downloadStream(
            taskId: taskId,
            streamInfo: primaryStream,
            userAgent: manifest.userAgent,
            dest: dest,
            weightScale: weightScale,
            offset: offset,
            onChunk: emit,
          );
        } catch (err) {
          if (_canceledTaskIds.contains(taskId)) rethrow;
          manifest = await _fetchManifest(videoId);
          final refreshedStream = selectStream(manifest);
          if (await dest.exists()) await dest.delete();
          await _downloadStream(
            taskId: taskId,
            streamInfo: refreshedStream,
            userAgent: manifest.userAgent,
            dest: dest,
            weightScale: weightScale,
            offset: offset,
            onChunk: emit,
          );
        }
      }

      if (current.mode == 'audio') {
        final audioStream =
            resolveAudioStream(manifest, current.audioFormatId);
        final ext = audioStream.container == 'mp4' ? 'm4a' : audioStream.container;
        final tmpAudio = File('${tempDir.path}/$taskId.$ext');
        tempFiles.add(tmpAudio);

        emit(status: 'downloading', phase: 'Downloading audio stream...');
        await downloadWithRefreshRetry(
          selectStream: (m) => resolveAudioStream(m, current.audioFormatId),
          dest: tmpAudio,
          weightScale: 94,
          offset: 0,
        );

        emit(
          status: 'verifying',
          phase: 'Saving to Downloads...',
          progress: 97,
          speedFormatted: '0 KB/s',
          etaFormatted: '--',
        );
        final mime = ext == 'm4a' ? 'audio/mp4' : 'audio/webm';
        final saved =
            await _saveToPublicDownloads(tmpAudio.path, '$baseName.$ext', mime);
        emit(
          status: 'completed',
          phase: 'Saved to ${saved['displayPath']}',
          progress: 100,
          outputPath: saved['uri'],
          speedFormatted: '0 KB/s',
          etaFormatted: '--',
        );
        return current;
      }

      if (current.mode == 'video') {
        final videoStream =
            resolveVideoOnlyStream(manifest, current.videoFormatId);
        if (videoStream != null) {
          final ext = videoStream.container;
          final tmpVideo = File('${tempDir.path}/$taskId.$ext');
          tempFiles.add(tmpVideo);

          emit(status: 'downloading', phase: 'Downloading video only...');
          await downloadWithRefreshRetry(
            selectStream: (m) =>
                resolveVideoOnlyStream(m, current.videoFormatId)!,
            dest: tmpVideo,
            weightScale: 95,
            offset: 0,
          );

          emit(
            status: 'verifying',
            phase: 'Saving to Downloads...',
            progress: 98,
            speedFormatted: '0 KB/s',
            etaFormatted: '--',
          );
          final saved = await _saveToPublicDownloads(
            tmpVideo.path,
            '${baseName}_video_only.$ext',
            ext == 'webm' ? 'video/webm' : 'video/mp4',
          );
          emit(
            status: 'completed',
            phase: 'Saved to ${saved['displayPath']}',
            progress: 100,
            outputPath: saved['uri'],
            speedFormatted: '0 KB/s',
            etaFormatted: '--',
          );
          return current;
        }
      }

      // Merged mode (Video + Audio)
      final videoOnly =
          resolveVideoOnlyStream(manifest, current.videoFormatId);
      final muxedFallback =
          resolveMuxedStream(manifest, current.videoFormatId);

      if (videoOnly == null && muxedFallback != null) {
        final ext = muxedFallback.container;
        final tmpFile = File('${tempDir.path}/$taskId.$ext');
        tempFiles.add(tmpFile);
        emit(
          status: 'downloading',
          phase: 'Downloading video (${muxedFallback.qualityLabel})...',
        );
        await downloadWithRefreshRetry(
          selectStream: (m) => resolveMuxedStream(m, current.videoFormatId)!,
          dest: tmpFile,
          weightScale: 95,
          offset: 0,
        );
        emit(
          status: 'verifying',
          phase: 'Saving to Downloads...',
          progress: 98,
        );
        final saved = await _saveToPublicDownloads(
          tmpFile.path,
          '$baseName.$ext',
          ext == 'webm' ? 'video/webm' : 'video/mp4',
        );
        emit(
          status: 'completed',
          phase: 'Saved to ${saved['displayPath']}',
          progress: 100,
          outputPath: saved['uri'],
        );
        return current;
      }

      if (videoOnly == null) {
        throw Exception('No compatible video stream available.');
      }

      final preferMp4 = videoOnly.container == 'mp4';
      final audioStream = resolveAudioStream(
        manifest,
        current.audioFormatId,
        preferMp4Container: preferMp4,
        requireMatchingContainer: true,
      );

      final container =
          (videoOnly.container == 'webm' && audioStream.container == 'webm')
              ? 'webm'
              : 'mp4';

      final tmpVideo =
          File('${tempDir.path}/${taskId}_v.${videoOnly.container}');
      final tmpAudio =
          File('${tempDir.path}/${taskId}_a.${audioStream.container}');
      final tmpMerged = File('${tempDir.path}/${taskId}_merged.$container');
      tempFiles.addAll([tmpVideo, tmpAudio, tmpMerged]);

      emit(
        status: 'downloading',
        phase: 'Downloading video (${videoOnly.qualityLabel})...',
      );
      await downloadWithRefreshRetry(
        selectStream: (m) => resolveVideoOnlyStream(m, current.videoFormatId)!,
        dest: tmpVideo,
        weightScale: 66,
        offset: 0,
      );

      if (_canceledTaskIds.contains(taskId)) {
        throw Exception('Canceled by user');
      }

      emit(status: 'downloading', phase: 'Downloading audio stream...');
      await downloadWithRefreshRetry(
        selectStream: (m) => resolveAudioStream(
          m,
          current.audioFormatId,
          preferMp4Container: preferMp4,
          requireMatchingContainer: true,
        ),
        dest: tmpAudio,
        weightScale: 14,
        offset: 66,
      );

      if (_canceledTaskIds.contains(taskId)) {
        throw Exception('Canceled by user');
      }

      emit(
        status: 'merging',
        phase: 'Converting & merging streams... (0%)',
        progress: 80,
        speedFormatted: '',
        etaFormatted: '--',
      );

      StreamSubscription<dynamic>? muxSub;
      try {
        muxSub = _muxProgressChannel.receiveBroadcastStream().listen((event) {
          if (event is Map && event['taskId']?.toString() == taskId) {
            final muxPct = (event['progress'] is num)
                ? (event['progress'] as num).toInt().clamp(0, 100)
                : 0;
            final mappedProgress = (80 + (muxPct * 0.17)).round().clamp(80, 97);
            emit(
              status: 'merging',
              phase: 'Converting & merging streams... ($muxPct%)',
              progress: mappedProgress,
              speedFormatted: '',
              etaFormatted: '--',
            );
          }
        });

        await _mediaChannel.invokeMethod('muxStreams', {
          'taskId': taskId,
          'videoPath': tmpVideo.path,
          'audioPath': tmpAudio.path,
          'outputPath': tmpMerged.path,
          'container': container,
        });
      } finally {
        await muxSub?.cancel();
      }

      emit(
        status: 'verifying',
        phase: 'Saving to Downloads...',
        progress: 98,
        speedFormatted: '',
        etaFormatted: '--',
      );
      final saved = await _saveToPublicDownloads(
        tmpMerged.path,
        '$baseName.$container',
        container == 'webm' ? 'video/webm' : 'video/mp4',
      );

      emit(
        status: 'completed',
        phase: 'Saved to ${saved['displayPath']}',
        progress: 100,
        outputPath: saved['uri'],
      );
      return current;
    } catch (e) {
      if (_canceledTaskIds.contains(taskId)) {
        emit(status: 'canceled', phase: 'Canceled by user', progress: 0);
      } else {
        emit(
          status: 'failed',
          phase: 'Failed',
          error: e.toString().replaceFirst('Exception: ', ''),
        );
      }
      return current;
    } finally {
      for (final f in tempFiles) {
        try {
          if (await f.exists()) await f.delete();
        } catch (_) {}
      }
    }
  }

  @visibleForTesting
  static InnertubeStreamItem? resolveVideoOnlyStream(
    InnertubeManifest manifest,
    String? formatId,
  ) {
    final tag = int.tryParse(formatId ?? '');
    if (tag != null) {
      final exact =
          manifest.videoOnly.where((v) => v.tag == tag).firstOrNull;
      if (exact != null) return exact;
    }
    final sorted = manifest.videoOnly.toList()
      ..sort((a, b) {
        final hDiff = (b.height ?? 0) - (a.height ?? 0);
        if (hDiff != 0) return hDiff;
        final aMp4 = a.container == 'mp4' ? 1 : 0;
        final bMp4 = b.container == 'mp4' ? 1 : 0;
        if (bMp4 != aMp4) return bMp4 - aMp4;
        final aAvc = (a.videoCodec ?? '').startsWith('avc') ? 1 : 0;
        final bAvc = (b.videoCodec ?? '').startsWith('avc') ? 1 : 0;
        return bAvc - aAvc;
      });
    return sorted.firstOrNull;
  }

  @visibleForTesting
  static InnertubeStreamItem? resolveMuxedStream(
    InnertubeManifest manifest,
    String? formatId,
  ) {
    final tag = int.tryParse(formatId ?? '');
    if (tag != null) {
      final exact = manifest.muxed.where((m) => m.tag == tag).firstOrNull;
      if (exact != null) return exact;
    }
    final sorted = manifest.muxed.toList()
      ..sort((a, b) => (b.height ?? 0) - (a.height ?? 0));
    return sorted.firstOrNull;
  }

  @visibleForTesting
  static InnertubeStreamItem resolveAudioStream(
    InnertubeManifest manifest,
    String? formatId, {
    bool preferMp4Container = true,
    bool requireMatchingContainer = false,
  }) {
    final parts = (formatId ?? '').split(':');
    final tag = int.tryParse(parts.first);
    final lang = parts.length > 1 && parts[1].isNotEmpty ? parts[1] : null;
    final targetContainer = preferMp4Container ? 'mp4' : 'webm';

    if (tag != null) {
      final exact = manifest.audioOnly.where((a) {
        if (a.tag != tag) return false;
        if (lang != null && a.audioTrackId != lang) return false;
        if (requireMatchingContainer && a.container != targetContainer) {
          return false;
        }
        return true;
      }).firstOrNull;
      if (exact != null) return exact;
    }

    var candidates = manifest.audioOnly.toList();
    if (lang != null) {
      final langMatches =
          candidates.where((a) => a.audioTrackId == lang).toList();
      if (langMatches.isNotEmpty) candidates = langMatches;
    } else {
      final origMatches =
          candidates.where((a) => a.isOriginalAudio).toList();
      if (origMatches.isNotEmpty) candidates = origMatches;
    }

    final containerMatches =
        candidates.where((a) => a.container == targetContainer).toList();
    if (containerMatches.isNotEmpty) candidates = containerMatches;

    candidates.sort((a, b) => b.bitrate.compareTo(a.bitrate));
    if (candidates.isEmpty) {
      throw Exception('No audio stream available for this video.');
    }
    return candidates.first;
  }

  Future<void> _downloadStream({
    required String taskId,
    required InnertubeStreamItem streamInfo,
    required String userAgent,
    required File dest,
    required int weightScale,
    required int offset,
    required void Function({
      String? status,
      String? phase,
      int? progress,
      int? downloadedBytes,
      int? totalBytes,
      String? speedFormatted,
      String? etaFormatted,
    }) onChunk,
  }) async {
    final uri = Uri.parse(streamInfo.url);
    final sink = dest.openWrite();
    var total = streamInfo.isEstimate ? 0 : streamInfo.contentLength;
    var received = 0;
    var lastReportTime = DateTime.now();
    var lastReportBytes = 0;

    void reportProgress({bool force = false}) {
      final now = DateTime.now();
      final elapsedMs = now.difference(lastReportTime).inMilliseconds;
      if (force || elapsedMs >= 250 || (total > 0 && received >= total)) {
        final deltaBytes = received - lastReportBytes;
        final speed = elapsedMs > 0 ? (deltaBytes * 1000.0) / elapsedMs : 0.0;
        final remainingBytes = total > received ? total - received : 0;
        final etaSecs =
            (total > 0 && speed > 0) ? (remainingBytes / speed).ceil() : null;
        final effectiveTotal = total > 0 ? total : streamInfo.contentLength;
        final rawPct = effectiveTotal > 0 ? (received / effectiveTotal) * 100.0 : 0.0;
        final mapped = (offset + (rawPct * (weightScale / 100.0)))
            .round()
            .clamp(0, 100);

        lastReportTime = now;
        lastReportBytes = received;

        onChunk(
          progress: mapped,
          downloadedBytes: received,
          totalBytes: effectiveTotal,
          speedFormatted: _formatSpeed(speed),
          etaFormatted: _formatEta(etaSecs),
        );
      }
    }

    try {
      while (true) {
        if (_canceledTaskIds.contains(taskId)) {
          throw Exception('Canceled by user');
        }

        final req = http.Request('GET', uri);
        req.headers['User-Agent'] = userAgent;

        if (total > 0) {
          if (received >= total) break;
          final end = (received + _downloadChunkBytes - 1) < total
              ? (received + _downloadChunkBytes - 1)
              : (total - 1);
          req.headers['Range'] = 'bytes=$received-$end';
        } else {
          // Probe chunked Range first if exact content length wasn't explicitly provided
          req.headers['Range'] = 'bytes=$received-${received + _downloadChunkBytes - 1}';
        }

        final response =
            await _http.send(req).timeout(const Duration(seconds: 25));

        if (response.statusCode == 416 && received > 0) {
          break;
        }

        if (response.statusCode != 200 && response.statusCode != 206) {
          throw HttpException(
            'Stream request failed with HTTP ${response.statusCode}',
            uri: uri,
          );
        }

        if (total <= 0) {
          final contentRange = response.headers['content-range'];
          if (contentRange != null) {
            final match = RegExp(r'/(\d+)$').firstMatch(contentRange);
            if (match != null) {
              total = int.tryParse(match.group(1) ?? '') ?? 0;
            }
          }
          if (total <= 0 &&
              response.statusCode == 200 &&
              response.contentLength != null) {
            total = response.contentLength!;
          }
        }

        var chunkReceived = 0;
        await for (final bytes in response.stream) {
          if (_canceledTaskIds.contains(taskId)) {
            throw Exception('Canceled by user');
          }
          sink.add(bytes);
          received += bytes.length;
          chunkReceived += bytes.length;
          reportProgress();
        }

        if (response.statusCode == 200 || chunkReceived == 0) {
          break;
        }
        if (total > 0 && received >= total) {
          break;
        }
      }

      reportProgress(force: true);
      await sink.flush();
    } finally {
      await sink.close();
    }
  }

  Future<Map<String, String>> _saveToPublicDownloads(
    String sourcePath,
    String fileName,
    String mimeType,
  ) async {
    final res = await _mediaChannel.invokeMethod<Map<dynamic, dynamic>>(
      'saveToDownloads',
      {
        'sourcePath': sourcePath,
        'fileName': fileName,
        'mimeType': mimeType,
      },
    );
    return {
      'uri': res?['uri']?.toString() ?? sourcePath,
      'displayPath':
          res?['displayPath']?.toString() ?? 'Downloads/YT Downloader/$fileName',
    };
  }
}
