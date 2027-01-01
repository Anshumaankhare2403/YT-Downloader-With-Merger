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
  final String webpageUrl;
  final String? referer;
  final List<InnertubeStreamItem> streams;

  const InnertubeManifest({
    required this.videoId,
    required this.title,
    required this.author,
    required this.duration,
    required this.description,
    required this.thumbnailUrl,
    required this.userAgent,
    this.webpageUrl = '',
    this.referer,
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
  static const String _instagramAppId = '936619743392459';
  static const String _instagramDocId = '27130156389949648';
  static const String _instagramAlphabet =
      'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_';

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

  @visibleForTesting
  static String? parseInstagramShortcode(String url) {
    final uri = Uri.tryParse(url.trim());
    if (uri == null) return null;
    final host = uri.host.toLowerCase();
    if (!host.contains('instagram.com') && host != 'instagr.am' && !host.endsWith('.instagr.am')) {
      return null;
    }
    final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    for (var i = 0; i < segments.length - 1; i++) {
      final key = segments[i].toLowerCase();
      if (key == 'reel' || key == 'reels' || key == 'p' || key == 'tv') {
        final code = segments[i + 1];
        if (RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(code)) {
          return code;
        }
      }
    }
    return null;
  }

  @visibleForTesting
  static String shortcodeToMediaId(String shortcode) {
    // Public reels/posts use standard base64 shortcodes; private share tokens append 28+ extra chars
    final trimmed = shortcode.length > 28 ? shortcode.substring(0, 11) : shortcode;
    var id = BigInt.zero;
    final base = BigInt.from(64);
    for (var i = 0; i < trimmed.length; i++) {
      final idx = _instagramAlphabet.indexOf(trimmed[i]);
      if (idx < 0) {
        throw ArgumentError('Invalid Instagram shortcode character: ${trimmed[i]}');
      }
      id = id * base + BigInt.from(idx);
    }
    return id.toString();
  }

  static bool _isInstagramHost(String host) =>
      host.contains('instagram.com') ||
      host == 'instagr.am' ||
      host.endsWith('.instagr.am');

  static bool _isFacebookHost(String host) =>
      host == 'facebook.com' ||
      host.endsWith('.facebook.com') ||
      host == 'fb.watch' ||
      host.endsWith('.fb.watch') ||
      host == 'fb.com' ||
      host.endsWith('.fb.com');

  @visibleForTesting
  static String? parseFacebookVideoId(String url) {
    final uri = Uri.tryParse(url.trim());
    if (uri == null) return null;
    final host = uri.host.toLowerCase();
    if (!_isFacebookHost(host)) return null;

    final queryV = uri.queryParameters['v']?.trim() ?? '';
    if (RegExp(r'^\d+$').hasMatch(queryV)) return queryV;

    final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    if (host.contains('fb.watch') && segments.isNotEmpty) {
      final slug = segments.first;
      if (RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(slug)) return slug;
    }

    for (var i = 0; i < segments.length - 1; i++) {
      final key = segments[i].toLowerCase();
      if (key == 'videos' || key == 'reel' || key == 'reels' || key == 'watch') {
        final next = segments[i + 1];
        if (RegExp(r'^[A-Za-z0-9_.-]+$').hasMatch(next)) return next;
      }
      if (key == 'share' && i + 2 < segments.length) {
        final kind = segments[i + 1].toLowerCase();
        if (kind == 'v' || kind == 'r' || kind == 'reel') {
          return segments[i + 2];
        }
      }
    }
    return null;
  }

  ({String platform, String id, String canonicalUrl}) _resolveMediaTarget(String url) {
    final trimmed = url.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError('Please enter a media URL.');
    }
    final parsedUri = Uri.tryParse(trimmed);
    final host = parsedUri?.host.toLowerCase() ?? '';
    if (_isFacebookHost(host)) {
      final fbId = parseFacebookVideoId(trimmed);
      if (fbId == null) {
        throw UnsupportedError(
          'Unsupported Facebook URL. Standalone mode supports public Watch (?v=), /videos/, /reel/, and fb.watch links; private posts require PC Engine mode.',
        );
      }
      final canonical = RegExp(r'^\d+$').hasMatch(fbId)
          ? 'https://www.facebook.com/watch/?v=$fbId'
          : trimmed;
      return (
        platform: 'facebook',
        id: fbId,
        canonicalUrl: canonical,
      );
    }
    if (_isInstagramHost(host)) {
      final shortcode = parseInstagramShortcode(trimmed);
      if (shortcode == null) {
        throw UnsupportedError(
          'Unsupported Instagram URL. Standalone mode supports public Reel, Post (/p/), and TV links; Stories or profiles require PC Engine mode.',
        );
      }
      return (
        platform: 'instagram',
        id: shortcode,
        canonicalUrl: 'https://www.instagram.com/reel/$shortcode/',
      );
    }
    final parsed = VideoId.parseVideoId(trimmed);
    if (parsed != null && parsed.isNotEmpty) {
      return (
        platform: 'youtube',
        id: parsed,
        canonicalUrl: 'https://www.youtube.com/watch?v=$parsed',
      );
    }
    throw ArgumentError('Invalid YouTube, Instagram, or Facebook URL: $trimmed');
  }

  Future<InnertubeManifest> _fetchManifestForTarget(
    ({String platform, String id, String canonicalUrl}) target, {
    bool forceRefresh = false,
  }) async {
    final cacheKey = '${target.platform}:${target.id}';
    if (!forceRefresh && _manifestCache.containsKey(cacheKey)) {
      return _manifestCache[cacheKey]!;
    }
    final InnertubeManifest manifest;
    if (target.platform == 'instagram') {
      manifest = await _fetchInstagramManifest(target.id, target.canonicalUrl);
    } else if (target.platform == 'facebook') {
      manifest = await _fetchFacebookManifest(target.id, target.canonicalUrl);
    } else {
      manifest = await _fetchManifest(target.id);
    }
    _manifestCache[cacheKey] = manifest;
    return manifest;
  }

  String _extractCsrfFromHeaders(Map<String, String> headers, {String fallback = ''}) {
    final setCookie = headers['set-cookie'] ?? '';
    final matches = RegExp(r'csrftoken=([^;,\s]+)').allMatches(setCookie);
    var latest = fallback;
    for (final m in matches) {
      final val = m.group(1);
      if (val != null && val.isNotEmpty) latest = val;
    }
    return latest;
  }

  Future<int?> _probeUrlSize(String url, {Map<String, String>? headers}) async {
    final uri = Uri.tryParse(url);
    if (uri == null || !uri.hasScheme) return null;
    try {
      final headResp = await _http
          .head(uri, headers: headers)
          .timeout(const Duration(seconds: 6));
      if (headResp.statusCode >= 200 && headResp.statusCode < 400) {
        final len = int.tryParse(headResp.headers['content-length'] ?? '');
        if (len != null && len > 0) return len;
      }
    } catch (_) {}

    try {
      final rangeReq = http.Request('GET', uri);
      if (headers != null) rangeReq.headers.addAll(headers);
      rangeReq.headers['Range'] = 'bytes=0-0';
      final streamed =
          await _http.send(rangeReq).timeout(const Duration(seconds: 6));
      unawaited(streamed.stream.drain<void>().catchError((_) {}));
      final cr = streamed.headers['content-range'];
      if (cr != null) {
        final match = RegExp(r'/(\d+)$').firstMatch(cr);
        final parsed = int.tryParse(match?.group(1) ?? '');
        if (parsed != null && parsed > 0) return parsed;
      }
    } catch (_) {}
    return null;
  }

  static String _decodeHtmlEntities(String input) {
    var out = input
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&apos;', "'")
        .replaceAll('&nbsp;', ' ');
    out = out.replaceAllMapped(RegExp(r'&#x([0-9a-fA-F]+);'), (m) {
      final cp = int.tryParse(m.group(1) ?? '', radix: 16);
      return cp != null ? String.fromCharCode(cp) : m.group(0)!;
    });
    out = out.replaceAllMapped(RegExp(r'&#(\d+);'), (m) {
      final cp = int.tryParse(m.group(1) ?? '');
      return cp != null ? String.fromCharCode(cp) : m.group(0)!;
    });
    return out;
  }

  static int _parseIso8601DurationSeconds(String raw) {
    final m = RegExp(r'PT(?:(\d+)H)?(?:(\d+)M)?(?:([\d.]+)S)?').firstMatch(raw);
    if (m == null) return 0;
    final h = int.tryParse(m.group(1) ?? '') ?? 0;
    final min = int.tryParse(m.group(2) ?? '') ?? 0;
    final s = double.tryParse(m.group(3) ?? '') ?? 0;
    return (h * 3600) + (min * 60) + s.round();
  }

  static String? _decodeJsonStringLiteral(String? rawInner) {
    if (rawInner == null || rawInner.isEmpty) return null;
    try {
      final decoded = jsonDecode('"$rawInner"');
      return decoded?.toString();
    } catch (_) {
      return rawInner
          .replaceAll(r'\/', '/')
          .replaceAll(r'\"', '"')
          .replaceAll(r'\n', '\n')
          .replaceAll(r'\\', r'\');
    }
  }

  static int? _extractHeightFromMetaCdnUrl(String url) {
    try {
      final uri = Uri.tryParse(url);
      final efgB64 = uri?.queryParameters['efg'];
      if (efgB64 != null && efgB64.isNotEmpty) {
        final safe = efgB64.replaceAll('-', '+').replaceAll('_', '/');
        final normalized = base64.normalize(safe);
        final decoded = utf8.decode(base64Decode(normalized), allowMalformed: true);
        final map = jsonDecode(decoded);
        if (map is Map && map['vencode_tag'] is String) {
          final tag = map['vencode_tag'] as String;
          final resMatch =
              RegExp(r'\.(1080|720|540|480|360|240)\b').firstMatch(tag);
          if (resMatch != null) {
            return int.tryParse(resMatch.group(1) ?? '');
          }
        }
      }
    } catch (_) {}
    return null;
  }

  static List<InnertubeStreamItem> _parseDashMpdStreams(
    String dashXml, {
    required int startTag,
    required bool hasMuxedFallback,
  }) {
    final streams = <InnertubeStreamItem>[];
    if (dashXml.isEmpty) return streams;
    var nextTag = startTag;

    final adaptMatches = RegExp(
      r'<AdaptationSet\b([^>]*)>([\s\S]*?)</AdaptationSet>',
    ).allMatches(dashXml);

    for (final adapt in adaptMatches) {
      final adaptAttrs = adapt.group(1) ?? '';
      final adaptBody = adapt.group(2) ?? '';
      final contentType =
          RegExp(r'contentType="([^"]+)"').firstMatch(adaptAttrs)?.group(1) ??
              '';

      final repMatches = RegExp(
        r'<Representation\b([^>]*)>([\s\S]*?)</Representation>',
      ).allMatches(adaptBody);

      for (final rep in repMatches) {
        final attrs = rep.group(1) ?? '';
        final body = rep.group(2) ?? '';
        final baseUrlMatch =
            RegExp(r'<BaseURL>([^<]+)</BaseURL>').firstMatch(body);
        if (baseUrlMatch == null) continue;
        final streamUrl = _decodeHtmlEntities(baseUrlMatch.group(1)!.trim());
        if (!streamUrl.startsWith('http')) continue;

        String? attr(String name) =>
            RegExp('$name="([^"]*)"').firstMatch(attrs)?.group(1);

        final mime = attr('mimeType') ?? '';
        final codecs = attr('codecs') ?? '';
        final bandwidth = int.tryParse(attr('bandwidth') ?? '') ?? 0;
        final contentLen = int.tryParse(attr('FBContentLength') ?? '') ?? 0;
        final isVideo = contentType == 'video' || mime.startsWith('video/');
        final isAudio = contentType == 'audio' || mime.startsWith('audio/');

        if (isAudio) {
          streams.add(
            InnertubeStreamItem(
              tag: nextTag++,
              url: streamUrl,
              container: 'mp4',
              mimeType: '$mime${codecs.isNotEmpty ? '; codecs="$codecs"' : ''}',
              audioCodec: codecs.isNotEmpty ? codecs : 'mp4a.40.5',
              qualityLabel: '${(bandwidth / 1000).round()} kbps',
              bitrate: bandwidth,
              contentLength: contentLen,
              isEstimate: contentLen <= 0,
              hasVideo: false,
              hasAudio: true,
              audioTrackId: 'orig',
              audioTrackName: 'Original',
              isOriginalAudio: true,
            ),
          );
        } else if (isVideo) {
          final isAvcOrHevc = codecs.startsWith('avc') ||
              codecs.startsWith('hvc') ||
              codecs.startsWith('hev');
          // Android MediaMuxer(MPEG_4) rejects vp09/av01 video+m4a audio merges; only expose
          // H.264/HEVC video_only DASH tracks alongside muxed progressive streams.
          if (!isAvcOrHevc && hasMuxedFallback) {
            continue;
          }
          final w = int.tryParse(attr('width') ?? '');
          final h = int.tryParse(attr('height') ?? '');
          final shortEdge = (w != null && h != null) ? (w < h ? w : h) : h;
          final fbLabel = attr('FBQualityLabel');
          final label = (fbLabel != null && fbLabel.isNotEmpty)
              ? fbLabel
              : (shortEdge != null ? '${shortEdge}p' : 'HD');

          streams.add(
            InnertubeStreamItem(
              tag: nextTag++,
              url: streamUrl,
              container: 'mp4',
              mimeType: '$mime${codecs.isNotEmpty ? '; codecs="$codecs"' : ''}',
              videoCodec: codecs.isNotEmpty ? codecs : 'avc1',
              qualityLabel: label,
              width: w,
              height: shortEdge,
              fps: 30,
              bitrate: bandwidth,
              contentLength: contentLen,
              isEstimate: contentLen <= 0,
              hasVideo: true,
              hasAudio: false,
              isOriginalAudio: false,
            ),
          );
        }
      }
    }
    return streams;
  }

  Future<InnertubeManifest> _enrichManifestSizes(
    InnertubeManifest manifest, {
    required Map<String, String> probeHeaders,
  }) async {
    final enrichedStreams = await Future.wait(
      manifest.streams.map((s) async {
        if (s.contentLength > 0 && !s.isEstimate) return s;
        final probed = await _probeUrlSize(s.url, headers: probeHeaders);
        if (probed == null || probed <= 0) return s;
        return InnertubeStreamItem(
          tag: s.tag,
          url: s.url,
          container: s.container,
          mimeType: s.mimeType,
          videoCodec: s.videoCodec,
          audioCodec: s.audioCodec,
          qualityLabel: s.qualityLabel,
          width: s.width,
          height: s.height,
          fps: s.fps,
          bitrate: s.bitrate,
          contentLength: probed,
          isEstimate: false,
          hasVideo: s.hasVideo,
          hasAudio: s.hasAudio,
          audioTrackId: s.audioTrackId,
          audioTrackName: s.audioTrackName,
          isOriginalAudio: s.isOriginalAudio,
        );
      }),
    );

    return InnertubeManifest(
      videoId: manifest.videoId,
      title: manifest.title,
      author: manifest.author,
      duration: manifest.duration,
      description: manifest.description,
      thumbnailUrl: manifest.thumbnailUrl,
      userAgent: manifest.userAgent,
      webpageUrl: manifest.webpageUrl,
      referer: manifest.referer,
      streams: enrichedStreams,
    );
  }

  Future<InnertubeManifest> _fetchFacebookManifest(
    String videoId,
    String canonicalUrl,
  ) async {
    final resp = await _http.get(
      Uri.parse(canonicalUrl),
      headers: const {
        'User-Agent': _watchUserAgent,
        'Accept':
            'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
        'Accept-Language': 'en-US,en;q=0.9',
        'Sec-Fetch-Site': 'none',
        'Sec-Fetch-Mode': 'navigate',
        'Sec-Fetch-Dest': 'document',
        'Sec-Fetch-User': '?1',
      },
    ).timeout(const Duration(seconds: 15));

    if (resp.statusCode < 200 || resp.statusCode >= 400) {
      throw Exception(
        'Failed to reach Facebook video page (HTTP ${resp.statusCode}).',
      );
    }

    final html = utf8.decode(resp.bodyBytes, allowMalformed: true);
    final manifest = parseFacebookHtml(
      videoId: videoId,
      url: canonicalUrl,
      html: html,
      userAgent: _watchUserAgent,
    );

    return _enrichManifestSizes(
      manifest,
      probeHeaders: const {
        'User-Agent': _watchUserAgent,
        'Referer': 'https://www.facebook.com/',
      },
    );
  }

  @visibleForTesting
  static InnertubeManifest parseFacebookHtml({
    required String videoId,
    required String url,
    required String html,
    required String userAgent,
  }) {
    String? matchJsonField(List<String> keys) {
      for (final key in keys) {
        final m = RegExp('"$key":"((?:[^"\\\\]|\\\\.)*)"').firstMatch(html);
        if (m != null) {
          final decoded = _decodeJsonStringLiteral(m.group(1));
          if (decoded != null && decoded.trim().isNotEmpty) {
            return decoded.trim();
          }
        }
      }
      return null;
    }

    final resolvedId =
        RegExp(r'"video_id":"(\d+)"').firstMatch(html)?.group(1) ?? videoId;

    final hdUrl =
        matchJsonField(['browser_native_hd_url', 'playable_url_quality_hd']);
    final sdUrl = matchJsonField(['browser_native_sd_url', 'playable_url']);
    final dashXml =
        matchJsonField(['dash_manifest_xml_string', 'dash_manifest']) ?? '';

    final parsedStreams = <InnertubeStreamItem>[];
    var nextTag = 9501;
    final seenUrls = <String>{};

    void addProgressive(String? rawUrl, int defaultHeight, String qualityPrefix) {
      if (rawUrl == null || !rawUrl.startsWith('http')) return;
      if (!seenUrls.add(rawUrl)) return;
      final inferredHeight =
          _extractHeightFromMetaCdnUrl(rawUrl) ?? defaultHeight;
      parsedStreams.add(
        InnertubeStreamItem(
          tag: nextTag++,
          url: rawUrl,
          container: 'mp4',
          mimeType: 'video/mp4; codecs="avc1.4D401F, mp4a.40.2"',
          videoCodec: 'avc1',
          audioCodec: 'mp4a.40.2',
          qualityLabel: '${inferredHeight}p ($qualityPrefix)',
          height: inferredHeight,
          fps: 30,
          bitrate: 0,
          contentLength: 0,
          isEstimate: true,
          hasVideo: true,
          hasAudio: true,
          isOriginalAudio: true,
        ),
      );
    }

    addProgressive(hdUrl, 720, 'HD');
    addProgressive(sdUrl, 360, 'SD');

    if (dashXml.isNotEmpty) {
      final dashStreams = _parseDashMpdStreams(
        dashXml,
        startTag: nextTag,
        hasMuxedFallback: parsedStreams.any((s) => s.isMuxed),
      );
      parsedStreams.addAll(dashStreams);
      nextTag += dashStreams.length;
    }

    if (parsedStreams.where((s) => s.hasVideo).isEmpty) {
      final isLoginWall = html.contains('/login/') ||
          html.contains('login_form') ||
          html.contains('You must log in');
      throw Exception(
        isLoginWall
            ? 'Facebook requires login for this video or temporarily rate-limited anonymous access. Try Remote PC Server mode in Settings.'
            : 'No downloadable public video streams found for this Facebook link. Private videos require Remote PC Server mode.',
      );
    }

    var durationSecs = 0;
    final durMsMatch =
        RegExp(r'"playable_duration_in_ms":(\d+)').firstMatch(html);
    if (durMsMatch != null) {
      durationSecs = ((int.tryParse(durMsMatch.group(1) ?? '') ?? 0) / 1000).round();
    }
    if (durationSecs <= 0) {
      final durSecMatch = RegExp(r'"length_in_second":(\d+)').firstMatch(html);
      if (durSecMatch != null) {
        durationSecs = int.tryParse(durSecMatch.group(1) ?? '') ?? 0;
      }
    }
    if (durationSecs <= 0 && dashXml.isNotEmpty) {
      final mpdDur =
          RegExp(r'mediaPresentationDuration="([^"]+)"').firstMatch(dashXml);
      if (mpdDur != null) {
        durationSecs = _parseIso8601DurationSeconds(mpdDur.group(1) ?? '');
      }
    }

    var thumbnailUrl = '';
    final prefThumbMatch = RegExp(
      r'"preferred_thumbnail":\{"image":\{"uri":"((?:[^"\\]|\\.)*)"',
    ).firstMatch(html);
    if (prefThumbMatch != null) {
      thumbnailUrl = _decodeJsonStringLiteral(prefThumbMatch.group(1)) ?? '';
    }
    if (thumbnailUrl.isEmpty) {
      final ogImg = RegExp(
        r'<meta\b[^>]*property="og:image"[^>]*content="([^"]+)"',
        caseSensitive: false,
      ).firstMatch(html);
      if (ogImg != null) {
        thumbnailUrl = _decodeHtmlEntities(ogImg.group(1) ?? '');
      }
    }

    var uploader = 'Facebook Creator';
    final actorMatch = RegExp(
      r'"actors":\[\{.*?"name":"((?:[^"\\]|\\.)*)"',
    ).firstMatch(html);
    final ownerMatch = RegExp(
      r'"owner":\{[^}]*"name":"((?:[^"\\]|\\.)*)"',
    ).firstMatch(html);
    final decodedActor = _decodeJsonStringLiteral(
      actorMatch?.group(1) ?? ownerMatch?.group(1),
    );
    if (decodedActor != null && decodedActor.trim().isNotEmpty) {
      uploader = decodedActor.trim();
    }

    var rawTitle = '';
    final msgMatch = RegExp(
      r'"creation_story":\{.*?"message":\{"text":"((?:[^"\\]|\\.)*)"',
    ).firstMatch(html);
    if (msgMatch != null) {
      rawTitle = _decodeJsonStringLiteral(msgMatch.group(1)) ?? '';
    }
    if (rawTitle.isEmpty) {
      final titleTag = RegExp(r'<title>([\s\S]*?)</title>', caseSensitive: false)
          .firstMatch(html);
      if (titleTag != null) {
        rawTitle = _decodeHtmlEntities(titleTag.group(1) ?? '')
            .replaceAll(RegExp(r'\s*\|\s*Facebook\s*$'), '')
            .trim();
      }
    }
    if (rawTitle.isEmpty) {
      final ogTitle = RegExp(
        r'<meta\b[^>]*property="og:title"[^>]*content="([^"]*)"',
        caseSensitive: false,
      ).firstMatch(html);
      if (ogTitle != null) {
        rawTitle = _decodeHtmlEntities(ogTitle.group(1) ?? '')
            .replaceAll(RegExp(r'\s*\|\s*Facebook\s*$'), '')
            .trim();
      }
    }

    final firstLine = rawTitle
        .split(RegExp(r'\r?\n'))
        .map((l) => l.trim())
        .firstWhere((l) => l.isNotEmpty, orElse: () => '');
    final conciseTitle = firstLine.length > 72
        ? '${firstLine.substring(0, 72).trimRight()}…'
        : firstLine;
    final finalTitle = conciseTitle.isNotEmpty
        ? conciseTitle
        : 'Facebook Video ($resolvedId)';

    return InnertubeManifest(
      videoId: resolvedId,
      title: finalTitle,
      author: uploader,
      duration: Duration(seconds: durationSecs),
      description: rawTitle,
      thumbnailUrl: thumbnailUrl,
      userAgent: userAgent,
      webpageUrl: url,
      referer: 'https://www.facebook.com/',
      streams: parsedStreams,
    );
  }

  Future<InnertubeManifest> _fetchInstagramManifest(
    String shortcode,
    String canonicalUrl,
  ) async {
    final mediaId = shortcodeToMediaId(shortcode);

    // 1. Acquire guest CSRF cookie and LSD token from Instagram home
    final homeResp = await _http.get(
      Uri.parse('https://www.instagram.com/'),
      headers: const {
        'User-Agent': _watchUserAgent,
        'Accept':
            'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
        'Accept-Language': 'en-US,en;q=0.9',
      },
    ).timeout(const Duration(seconds: 15));

    if (homeResp.statusCode < 200 || homeResp.statusCode >= 400) {
      throw Exception(
        'Failed to connect to Instagram (HTTP ${homeResp.statusCode}).',
      );
    }

    var csrf = _extractCsrfFromHeaders(homeResp.headers);
    final homeHtml = utf8.decode(homeResp.bodyBytes, allowMalformed: true);
    final lsdMatch =
        RegExp(r'\["LSD",\[\],\{"token":"([^"]+)"').firstMatch(homeHtml) ??
            RegExp(r'"lsd":"([^"]+)"').firstMatch(homeHtml);
    final lsd = lsdMatch?.group(1) ?? '';

    if (csrf.isEmpty || lsd.isEmpty) {
      throw Exception(
        'Could not obtain Instagram guest session tokens. Try again or use PC Engine mode.',
      );
    }

    // 2. Accessibility check & cookie refresh (matches yt-dlp flow)
    try {
      final rulingResp = await _http.get(
        Uri.parse(
          'https://www.instagram.com/api/v1/web/get_ruling_for_content/?content_type=MEDIA&target_id=$mediaId',
        ),
        headers: {
          'User-Agent': _watchUserAgent,
          'X-IG-App-ID': _instagramAppId,
          'X-IG-WWW-Claim': '0',
          'Cookie': 'csrftoken=$csrf',
          'Referer': canonicalUrl,
        },
      ).timeout(const Duration(seconds: 10));

      csrf = _extractCsrfFromHeaders(rulingResp.headers, fallback: csrf);
      if (rulingResp.statusCode == 200) {
        final rulingJson = jsonDecode(utf8.decode(rulingResp.bodyBytes));
        if (rulingJson is Map) {
          final title = rulingJson['title']?.toString() ?? '';
          final desc = rulingJson['description']?.toString() ?? '';
          final combined = '$title: $desc'.trim();
          if (combined.contains('Restricted Video')) {
            throw UnsupportedError(
              'This Instagram video is restricted and requires login (use Remote PC Server mode).',
            );
          }
        }
      }
    } catch (e) {
      if (e is UnsupportedError) rethrow;
    }

    // 3. Query PolarisLoggedOutDesktopWWWPostRootContentQuery
    final gqlResp = await _http
        .post(
          Uri.parse('https://www.instagram.com/api/graphql'),
          headers: {
            'User-Agent': _watchUserAgent,
            'Accept': '*/*',
            'Content-Type': 'application/x-www-form-urlencoded',
            'X-IG-App-ID': _instagramAppId,
            'X-IG-WWW-Claim': '0',
            'X-CSRFToken': csrf,
            'X-FB-LSD': lsd,
            'X-FB-Friendly-Name': 'PolarisLoggedOutDesktopWWWPostRootContentQuery',
            'X-Requested-With': 'XMLHttpRequest',
            'Origin': 'https://www.instagram.com',
            'Referer': canonicalUrl,
            'Sec-Fetch-Site': 'same-origin',
            'Sec-Fetch-Mode': 'cors',
            'Sec-Fetch-Dest': 'empty',
            'Cookie': 'csrftoken=$csrf',
          },
          body: {
            'lsd': lsd,
            'fb_api_caller_class': 'RelayModern',
            'fb_api_req_friendly_name':
                'PolarisLoggedOutDesktopWWWPostRootContentQuery',
            'server_timestamps': 'true',
            'variables': jsonEncode({'media_id': mediaId}),
            'doc_id': _instagramDocId,
          },
        )
        .timeout(const Duration(seconds: 15));

    if (gqlResp.statusCode < 200 || gqlResp.statusCode >= 300) {
      throw Exception(
        'Instagram metadata request failed (HTTP ${gqlResp.statusCode}).',
      );
    }

    final rawBody = utf8.decode(gqlResp.bodyBytes, allowMalformed: true);
    dynamic decoded;
    try {
      decoded = jsonDecode(rawBody);
    } catch (_) {
      throw Exception(
        'Instagram returned an unexpected non-JSON response. Try again or switch to Remote PC Server in Settings.',
      );
    }

    if (decoded is! Map<String, dynamic>) {
      throw Exception('Invalid Instagram metadata payload.');
    }

    final manifest = parseInstagramGraphqlResponse(
      shortcode: shortcode,
      canonicalUrl: canonicalUrl,
      responseJson: decoded,
      userAgent: _watchUserAgent,
    );

    return _enrichManifestSizes(
      manifest,
      probeHeaders: const {
        'User-Agent': _watchUserAgent,
        'Referer': 'https://www.instagram.com/',
      },
    );
  }

  @visibleForTesting
  static InnertubeManifest parseInstagramGraphqlResponse({
    required String shortcode,
    required String canonicalUrl,
    required Map<String, dynamic> responseJson,
    required String userAgent,
  }) {
    final errors = responseJson['errors'];
    if (errors is List && errors.isNotEmpty) {
      final firstMsg = errors.first is Map
          ? (errors.first as Map)['message']?.toString()
          : errors.first?.toString();
      throw Exception(
        'Instagram rejected the request (${firstMsg ?? 'rate-limited or restricted'}). Try again shortly or use Remote PC Server.',
      );
    }

    final data = responseJson['data'] as Map<String, dynamic>? ?? {};
    final polaris = data['xig_polaris_media'] as Map<String, dynamic>?;
    final rootProduct =
        polaris?['if_not_gated_logged_out'] as Map<String, dynamic>? ??
            data['xdt_shortcode_media'] as Map<String, dynamic>?;

    if (rootProduct == null) {
      throw Exception(
        'Instagram post is private, login-restricted, or unavailable anonymously. Try Remote PC Server mode in Settings.',
      );
    }

    var targetItem = rootProduct;
    if ((targetItem['video_versions'] is! List ||
            (targetItem['video_versions'] as List).isEmpty) &&
        targetItem['carousel_media'] is List) {
      for (final slide
          in (targetItem['carousel_media'] as List).whereType<Map<String, dynamic>>()) {
        if ((slide['video_versions'] is List &&
                (slide['video_versions'] as List).isNotEmpty) ||
            (slide['video_dash_manifest']?.toString().isNotEmpty == true)) {
          targetItem = slide;
          break;
        }
      }
    }

    final user = rootProduct['user'] as Map<String, dynamic>? ?? {};
    final username = user['username']?.toString().trim() ?? '';
    final fullName = user['full_name']?.toString().trim() ?? '';
    final uploader = fullName.isNotEmpty && username.isNotEmpty
        ? '$fullName (@$username)'
        : (username.isNotEmpty ? '@$username' : 'Instagram creator');

    final rawCaption =
        (rootProduct['caption'] as Map?)?['text']?.toString().trim() ?? '';
    final firstLine = rawCaption
        .split(RegExp(r'\r?\n'))
        .map((l) => l.trim())
        .firstWhere((l) => l.isNotEmpty, orElse: () => '');
    final shortCaption = firstLine.length > 72
        ? '${firstLine.substring(0, 72).trimRight()}…'
        : firstLine;
    final title = shortCaption.isNotEmpty
        ? shortCaption
        : (username.isNotEmpty
            ? 'Instagram Reel by @$username'
            : 'Instagram Video ($shortcode)');

    var thumbnailUrl = rootProduct['display_uri']?.toString() ?? '';
    final imgCandidates =
        ((targetItem['image_versions2'] as Map?)?['candidates'] as List? ??
                (rootProduct['image_versions2'] as Map?)?['candidates'] as List? ??
                const [])
            .whereType<Map>();
    for (final c in imgCandidates) {
      final url = c['url']?.toString() ?? '';
      if (url.startsWith('http')) {
        thumbnailUrl = url;
        break;
      }
    }

    final dashXml = targetItem['video_dash_manifest']?.toString() ?? '';
    var durationSecs = (targetItem['video_duration'] is num)
        ? (targetItem['video_duration'] as num).round()
        : 0;
    if (durationSecs <= 0 && dashXml.isNotEmpty) {
      final durMatch =
          RegExp(r'mediaPresentationDuration="([^"]+)"').firstMatch(dashXml);
      if (durMatch != null) {
        durationSecs = _parseIso8601DurationSeconds(durMatch.group(1) ?? '');
      }
    }

    final parsedStreams = <InnertubeStreamItem>[];
    var nextTag = 9001;

    // 1. Progressive muxed video_versions (H.264 + AAC MP4 — plays directly, zero muxing failure)
    final seenProgressiveUrls = <String>{};
    final versions = (targetItem['video_versions'] as List? ?? const [])
        .whereType<Map<String, dynamic>>();
    for (final v in versions) {
      final rawUrl = v['url']?.toString().trim() ?? '';
      if (rawUrl.isEmpty || !rawUrl.startsWith('http')) continue;
      if (!seenProgressiveUrls.add(rawUrl)) continue;

      final w = v['width'] is num ? (v['width'] as num).toInt() : null;
      final h = v['height'] is num ? (v['height'] as num).toInt() : null;
      final inferredShortEdge = (w != null && h != null)
          ? (w < h ? w : h)
          : (_extractHeightFromMetaCdnUrl(rawUrl) ?? 720);

      parsedStreams.add(
        InnertubeStreamItem(
          tag: nextTag++,
          url: rawUrl,
          container: 'mp4',
          mimeType: 'video/mp4; codecs="avc1.4D401F, mp4a.40.2"',
          videoCodec: 'avc1',
          audioCodec: 'mp4a.40.2',
          qualityLabel: '${inferredShortEdge}p',
          width: w,
          height: inferredShortEdge,
          fps: 30,
          bitrate: 0,
          contentLength: 0,
          isEstimate: true,
          hasVideo: true,
          hasAudio: true,
          isOriginalAudio: true,
        ),
      );
    }

    // 2. DASH audio & Android MediaMuxer-compatible H.264 DASH video representations
    if (dashXml.isNotEmpty) {
      parsedStreams.addAll(
        _parseDashMpdStreams(
          dashXml,
          startTag: nextTag,
          hasMuxedFallback: parsedStreams.any((s) => s.isMuxed),
        ),
      );
    }

    if (parsedStreams.where((s) => s.hasVideo).isEmpty) {
      throw Exception(
        'No downloadable video streams found for this Instagram post.',
      );
    }

    return InnertubeManifest(
      videoId: shortcode,
      title: title,
      author: uploader,
      duration: Duration(seconds: durationSecs),
      description: rawCaption,
      thumbnailUrl: thumbnailUrl,
      userAgent: userAgent,
      webpageUrl: canonicalUrl,
      referer: 'https://www.instagram.com/',
      streams: parsedStreams,
    );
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
      webpageUrl: 'https://www.youtube.com/watch?v=$videoId',
      streams: parsedStreams,
    );
  }

  Future<MediaMetadata> fetchMetadata(String url) async {
    final target = _resolveMediaTarget(url);
    final manifest = await _fetchManifestForTarget(target);

    final videoFormats = <MediaFormat>[];
    for (final v in manifest.videoOnly) {
      final h = v.height ?? 0;
      final w = v.width ?? 0;
      videoFormats.add(
        MediaFormat(
          formatId: v.tag.toString(),
          ext: v.container,
          qualityLabel: v.qualityLabel.isNotEmpty
              ? v.qualityLabel
              : (h > 0 ? '${h}p' : 'Standard'),
          resolution: (w > 0 && h > 0) ? '${w}x$h' : v.qualityLabel,
          height: v.height,
          fps: v.fps,
          vcodec: v.videoCodec ?? 'unknown',
          acodec: 'none',
          filesize: v.contentLength,
          sizeFormatted:
              v.contentLength > 0 ? formatBytes(v.contentLength) : 'Unknown',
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
          qualityLabel: m.qualityLabel.isNotEmpty
              ? m.qualityLabel
              : (h > 0 ? '${h}p' : 'Standard'),
          resolution: (w > 0 && h > 0) ? '${w}x$h' : m.qualityLabel,
          height: m.height,
          fps: m.fps,
          vcodec: m.videoCodec ?? 'unknown',
          acodec: m.audioCodec ?? 'mp4a',
          filesize: m.contentLength,
          sizeFormatted:
              m.contentLength > 0 ? formatBytes(m.contentLength) : 'Unknown',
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
      id: target.id,
      title: manifest.title,
      thumbnail: manifest.thumbnailUrl,
      durationFormatted: _formatDuration(manifest.duration),
      uploader: manifest.author,
      webpageUrl: manifest.webpageUrl.isNotEmpty
          ? manifest.webpageUrl
          : target.canonicalUrl,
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
      final target = _resolveMediaTarget(current.url);
      var manifest = await _fetchManifestForTarget(target);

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
            referer: manifest.referer,
            dest: dest,
            weightScale: weightScale,
            offset: offset,
            onChunk: emit,
          );
        } catch (err) {
          if (_canceledTaskIds.contains(taskId)) rethrow;
          manifest = await _fetchManifestForTarget(target, forceRefresh: true);
          final refreshedStream = selectStream(manifest);
          if (await dest.exists()) await dest.delete();
          await _downloadStream(
            taskId: taskId,
            streamInfo: refreshedStream,
            userAgent: manifest.userAgent,
            referer: manifest.referer,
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
      // If user selected a muxed stream directly (e.g. Instagram progressive H.264+AAC), download directly
      final selectedTag = int.tryParse(current.videoFormatId ?? '');
      final exactSelectedMuxed = selectedTag == null
          ? null
          : manifest.muxed.where((m) => m.tag == selectedTag).firstOrNull;
      final videoOnly = exactSelectedMuxed != null
          ? null
          : resolveVideoOnlyStream(manifest, current.videoFormatId);
      final muxedFallback =
          exactSelectedMuxed ?? resolveMuxedStream(manifest, current.videoFormatId);

      // Android MediaMuxer(MPEG_4) cannot mux VP8/VP9/AV1 video tracks with m4a audio; prefer muxed MP4 if available
      final unmuxableMp4Codec = videoOnly != null &&
          videoOnly.container == 'mp4' &&
          ((videoOnly.videoCodec ?? '').startsWith('vp') ||
              (videoOnly.videoCodec ?? '').startsWith('av01'));

      if ((videoOnly == null || unmuxableMp4Codec) && muxedFallback != null) {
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
    String? referer,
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
        if (referer != null && referer.isNotEmpty) {
          req.headers['Referer'] = referer;
        }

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
