import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import '../models/media_models.dart';

class LocalEngineService {
  static const MethodChannel _mediaChannel = MethodChannel('com.ytdownloader/media');

  final YoutubeExplode _yt = YoutubeExplode();
  final Map<String, StreamManifest> _manifestCache = {};
  final Set<String> _canceledTaskIds = {};

  void dispose() {
    _yt.close();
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

  String _formatBytes(int bytes) {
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
    return '${_formatBytes(bytesPerSec.round())}/s';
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
    return cleaned.isEmpty ? 'yt_download_${DateTime.now().millisecondsSinceEpoch}' : cleaned;
  }

  Future<MediaMetadata> fetchMetadata(String url) async {
    final video = await _yt.videos.get(url);
    final manifest = await _yt.videos.streams.getManifest(
      video.id,
      ytClients: [YoutubeApiClient.androidSdkless, YoutubeApiClient.safari],
    );
    _manifestCache[video.id.value] = manifest;

    final videoFormats = <MediaFormat>[];
    for (final v in manifest.videoOnly) {
      videoFormats.add(
        MediaFormat(
          formatId: v.tag.toString(),
          ext: v.container.name,
          qualityLabel: '${v.videoResolution.height}p',
          resolution: '${v.videoResolution.width}x${v.videoResolution.height}',
          height: v.videoResolution.height,
          fps: v.framerate.framesPerSecond.round(),
          vcodec: v.videoCodec,
          acodec: 'none',
          filesize: v.size.totalBytes,
          sizeFormatted: _formatBytes(v.size.totalBytes),
          isEstimate: false,
          type: 'video_only',
          hasVideo: true,
          hasAudio: false,
          isOriginalAudio: false,
        ),
      );
    }

    for (final m in manifest.muxed) {
      videoFormats.add(
        MediaFormat(
          formatId: m.tag.toString(),
          ext: m.container.name,
          qualityLabel: '${m.videoResolution.height}p',
          resolution: '${m.videoResolution.width}x${m.videoResolution.height}',
          height: m.videoResolution.height,
          fps: m.framerate.framesPerSecond.round(),
          vcodec: m.videoCodec,
          acodec: m.audioCodec,
          filesize: m.size.totalBytes,
          sizeFormatted: _formatBytes(m.size.totalBytes),
          isEstimate: false,
          type: 'muxed',
          hasVideo: true,
          hasAudio: true,
          isOriginalAudio: true,
        ),
      );
    }

    // Prefer higher resolution, then MP4 (hardware MediaMuxer compatible), then FPS
    videoFormats.sort((a, b) {
      final hDiff = (b.height ?? 0) - (a.height ?? 0);
      if (hDiff != 0) return hDiff;
      final aMp4 = a.ext == 'mp4' ? 1 : 0;
      final bMp4 = b.ext == 'mp4' ? 1 : 0;
      if (bMp4 != aMp4) return bMp4 - aMp4;
      return (b.fps ?? 0) - (a.fps ?? 0);
    });

    final audioFormats = <MediaFormat>[];
    final langMap = <String, AudioLanguageOption>{};

    for (final a in manifest.audioOnly) {
      final track = a.audioTrack;
      final langCode = track?.id;
      final langLabel = track?.displayName;
      final isOrig = track?.audioIsDefault ?? false;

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

      final kbps = a.bitrate.kiloBitsPerSecond.round();
      audioFormats.add(
        MediaFormat(
          formatId: '${a.tag}:${langCode ?? ''}',
          ext: a.container.name == 'mp4' ? 'm4a' : a.container.name,
          qualityLabel: '$kbps kbps',
          resolution: 'Audio only',
          vcodec: 'none',
          acodec: a.audioCodec,
          abr: kbps,
          filesize: a.size.totalBytes,
          sizeFormatted: _formatBytes(a.size.totalBytes),
          isEstimate: false,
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
      id: video.id.value,
      title: video.title,
      thumbnail: video.thumbnails.highResUrl,
      durationFormatted: _formatDuration(video.duration),
      uploader: video.author,
      webpageUrl: video.url,
      description: video.description,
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
      emit(status: 'fetching_info', phase: 'Preparing stream manifest...', progress: 2);
      final videoId = VideoId.fromString(current.url);
      final manifest = _manifestCache[videoId.value] ??
          await _yt.videos.streams.getManifest(
            videoId,
            ytClients: [YoutubeApiClient.androidSdkless, YoutubeApiClient.safari],
          );

      final baseName = _sanitizeFilename(current.title);

      if (current.mode == 'audio') {
        final audioStream = _resolveAudioStream(manifest, current.audioFormatId);
        final ext = audioStream.container.name == 'mp4' ? 'm4a' : audioStream.container.name;
        final tmpAudio = File('${tempDir.path}/$taskId.$ext');
        tempFiles.add(tmpAudio);

        emit(status: 'downloading', phase: 'Downloading audio stream...');
        await _downloadStream(
          taskId: taskId,
          streamInfo: audioStream,
          dest: tmpAudio,
          weightScale: 94,
          offset: 0,
          onChunk: emit,
        );

        emit(status: 'verifying', phase: 'Saving to Downloads...', progress: 97, speedFormatted: '0 KB/s', etaFormatted: '--');
        final mime = ext == 'm4a' ? 'audio/mp4' : 'audio/webm';
        final saved = await _saveToPublicDownloads(tmpAudio.path, '$baseName.$ext', mime);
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
        final videoStream = _resolveVideoOnlyStream(manifest, current.videoFormatId);
        if (videoStream != null) {
          final ext = videoStream.container.name;
          final tmpVideo = File('${tempDir.path}/$taskId.$ext');
          tempFiles.add(tmpVideo);

          emit(status: 'downloading', phase: 'Downloading video only...');
          await _downloadStream(
            taskId: taskId,
            streamInfo: videoStream,
            dest: tmpVideo,
            weightScale: 95,
            offset: 0,
            onChunk: emit,
          );

          emit(status: 'verifying', phase: 'Saving to Downloads...', progress: 98, speedFormatted: '0 KB/s', etaFormatted: '--');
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
      final videoOnly = _resolveVideoOnlyStream(manifest, current.videoFormatId);
      final muxedFallback = _resolveMuxedStream(manifest, current.videoFormatId);

      if (videoOnly == null && muxedFallback != null) {
        final ext = muxedFallback.container.name;
        final tmpFile = File('${tempDir.path}/$taskId.$ext');
        tempFiles.add(tmpFile);
        emit(status: 'downloading', phase: 'Downloading video (${muxedFallback.qualityLabel})...');
        await _downloadStream(
          taskId: taskId,
          streamInfo: muxedFallback,
          dest: tmpFile,
          weightScale: 95,
          offset: 0,
          onChunk: emit,
        );
        emit(status: 'verifying', phase: 'Saving to Downloads...', progress: 98);
        final saved = await _saveToPublicDownloads(tmpFile.path, '$baseName.$ext', 'video/mp4');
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

      final preferMp4 = videoOnly.container.name == 'mp4';
      final audioStream = _resolveAudioStream(
        manifest,
        current.audioFormatId,
        preferMp4Container: preferMp4,
      );

      final container = (videoOnly.container.name == 'webm' && audioStream.container.name == 'webm')
          ? 'webm'
          : 'mp4';

      final tmpVideo = File('${tempDir.path}/${taskId}_v.${videoOnly.container.name}');
      final tmpAudio = File('${tempDir.path}/${taskId}_a.${audioStream.container.name}');
      final tmpMerged = File('${tempDir.path}/${taskId}_merged.$container');
      tempFiles.addAll([tmpVideo, tmpAudio, tmpMerged]);

      emit(status: 'downloading', phase: 'Downloading video (${videoOnly.qualityLabel})...');
      await _downloadStream(
        taskId: taskId,
        streamInfo: videoOnly,
        dest: tmpVideo,
        weightScale: 78,
        offset: 0,
        onChunk: emit,
      );

      if (_canceledTaskIds.contains(taskId)) {
        throw Exception('Canceled by user');
      }

      emit(status: 'downloading', phase: 'Downloading audio stream...');
      // Fetch fresh manifest if needed so YouTube doesn't throttle second stream
      AudioOnlyStreamInfo freshAudio = audioStream;
      try {
        await _downloadStream(
          taskId: taskId,
          streamInfo: freshAudio,
          dest: tmpAudio,
          weightScale: 16,
          offset: 78,
          onChunk: emit,
        );
      } catch (_) {
        final refreshed = await _yt.videos.streams.getManifest(
          videoId,
          ytClients: [YoutubeApiClient.safari, YoutubeApiClient.androidSdkless],
        );
        freshAudio = _resolveAudioStream(
          refreshed,
          current.audioFormatId,
          preferMp4Container: preferMp4,
        );
        await _downloadStream(
          taskId: taskId,
          streamInfo: freshAudio,
          dest: tmpAudio,
          weightScale: 16,
          offset: 78,
          onChunk: emit,
        );
      }

      if (_canceledTaskIds.contains(taskId)) {
        throw Exception('Canceled by user');
      }

      emit(
        status: 'merging',
        phase: 'Merging video & audio streams...',
        progress: 96,
        speedFormatted: '0 KB/s',
        etaFormatted: '--',
      );

      await _mediaChannel.invokeMethod('muxStreams', {
        'videoPath': tmpVideo.path,
        'audioPath': tmpAudio.path,
        'outputPath': tmpMerged.path,
        'container': container,
      });

      emit(status: 'verifying', phase: 'Saving to Downloads...', progress: 98);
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

  VideoOnlyStreamInfo? _resolveVideoOnlyStream(StreamManifest manifest, String? formatId) {
    final tag = int.tryParse(formatId ?? '');
    if (tag != null) {
      final exact = manifest.videoOnly.where((v) => v.tag == tag).firstOrNull;
      if (exact != null) return exact;
    }
    final sorted = manifest.videoOnly.toList()
      ..sort((a, b) {
        final hDiff = b.videoResolution.height - a.videoResolution.height;
        if (hDiff != 0) return hDiff;
        final aMp4 = a.container.name == 'mp4' ? 1 : 0;
        final bMp4 = b.container.name == 'mp4' ? 1 : 0;
        return bMp4 - aMp4;
      });
    return sorted.firstOrNull;
  }

  MuxedStreamInfo? _resolveMuxedStream(StreamManifest manifest, String? formatId) {
    final tag = int.tryParse(formatId ?? '');
    if (tag != null) {
      final exact = manifest.muxed.where((m) => m.tag == tag).firstOrNull;
      if (exact != null) return exact;
    }
    final sorted = manifest.muxed.toList()
      ..sort((a, b) => b.videoResolution.height - a.videoResolution.height);
    return sorted.firstOrNull;
  }

  AudioOnlyStreamInfo _resolveAudioStream(
    StreamManifest manifest,
    String? formatId, {
    bool preferMp4Container = true,
  }) {
    final parts = (formatId ?? '').split(':');
    final tag = int.tryParse(parts.first);
    final lang = parts.length > 1 && parts[1].isNotEmpty ? parts[1] : null;

    if (tag != null) {
      final exact = manifest.audioOnly.where((a) {
        if (a.tag != tag) return false;
        if (lang != null) return a.audioTrack?.id == lang;
        return true;
      }).firstOrNull;
      if (exact != null) return exact;
    }

    var candidates = manifest.audioOnly.toList();
    if (lang != null) {
      final langMatches = candidates.where((a) => a.audioTrack?.id == lang).toList();
      if (langMatches.isNotEmpty) candidates = langMatches;
    } else {
      final origMatches =
          candidates.where((a) => a.audioTrack?.audioIsDefault ?? false).toList();
      if (origMatches.isNotEmpty) candidates = origMatches;
    }

    final targetContainer = preferMp4Container ? 'mp4' : 'webm';
    final containerMatches =
        candidates.where((a) => a.container.name == targetContainer).toList();
    if (containerMatches.isNotEmpty) candidates = containerMatches;

    candidates.sort((a, b) => b.bitrate.bitsPerSecond.compareTo(a.bitrate.bitsPerSecond));
    return candidates.first;
  }

  Future<void> _downloadStream({
    required String taskId,
    required StreamInfo streamInfo,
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
    final stream = _yt.videos.streams.get(streamInfo);
    final sink = dest.openWrite();
    final total = streamInfo.size.totalBytes;
    var received = 0;
    var lastReportTime = DateTime.now();
    var lastReportBytes = 0;

    try {
      await for (final chunk in stream) {
        if (_canceledTaskIds.contains(taskId)) {
          throw Exception('Canceled by user');
        }
        sink.add(chunk);
        received += chunk.length;

        final now = DateTime.now();
        final elapsedMs = now.difference(lastReportTime).inMilliseconds;
        if (elapsedMs >= 250 || received >= total) {
          final deltaBytes = received - lastReportBytes;
          final speed = elapsedMs > 0 ? (deltaBytes * 1000.0) / elapsedMs : 0.0;
          final remainingBytes = total > received ? total - received : 0;
          final etaSecs = speed > 0 ? (remainingBytes / speed).ceil() : null;
          final rawPct = total > 0 ? (received / total) * 100.0 : 0.0;
          final mapped = (offset + (rawPct * (weightScale / 100.0))).round().clamp(0, 100);

          lastReportTime = now;
          lastReportBytes = received;

          onChunk(
            progress: mapped,
            downloadedBytes: received,
            totalBytes: total,
            speedFormatted: _formatSpeed(speed),
            etaFormatted: _formatEta(etaSecs),
          );
        }
      }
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
    final res = await _mediaChannel.invokeMethod<Map<dynamic, dynamic>>('saveToDownloads', {
      'sourcePath': sourcePath,
      'fileName': fileName,
      'mimeType': mimeType,
    });
    return {
      'uri': res?['uri']?.toString() ?? sourcePath,
      'displayPath': res?['displayPath']?.toString() ?? 'Downloads/YT Downloader/$fileName',
    };
  }
}
