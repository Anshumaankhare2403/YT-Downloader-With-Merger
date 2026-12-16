class AudioLanguageOption {
  final String code;
  final String label;
  final bool isOriginal;

  const AudioLanguageOption({
    required this.code,
    required this.label,
    required this.isOriginal,
  });

  factory AudioLanguageOption.fromJson(Map<String, dynamic> json) {
    return AudioLanguageOption(
      code: (json['code'] ?? '').toString(),
      label: (json['label'] ?? json['code'] ?? 'Original').toString(),
      isOriginal: json['isOriginal'] == true,
    );
  }
}

class MediaFormat {
  final String formatId;
  final String ext;
  final String qualityLabel;
  final String resolution;
  final int? height;
  final int? fps;
  final String vcodec;
  final String acodec;
  final int? abr;
  final int? filesize;
  final String sizeFormatted;
  final bool isEstimate;
  final String type;
  final bool hasVideo;
  final bool hasAudio;
  final String? language;
  final String? languageLabel;
  final bool isOriginalAudio;

  const MediaFormat({
    required this.formatId,
    required this.ext,
    required this.qualityLabel,
    required this.resolution,
    this.height,
    this.fps,
    required this.vcodec,
    required this.acodec,
    this.abr,
    this.filesize,
    required this.sizeFormatted,
    required this.isEstimate,
    required this.type,
    required this.hasVideo,
    required this.hasAudio,
    this.language,
    this.languageLabel,
    required this.isOriginalAudio,
  });

  factory MediaFormat.fromJson(Map<String, dynamic> json) {
    return MediaFormat(
      formatId: (json['format_id'] ?? '').toString(),
      ext: (json['ext'] ?? 'mp4').toString(),
      qualityLabel: (json['qualityLabel'] ?? 'Standard').toString(),
      resolution: (json['resolution'] ?? 'Unknown').toString(),
      height: json['height'] is num ? (json['height'] as num).toInt() : null,
      fps: json['fps'] is num ? (json['fps'] as num).toInt() : null,
      vcodec: (json['vcodec'] ?? 'none').toString(),
      acodec: (json['acodec'] ?? 'none').toString(),
      abr: json['abr'] is num ? (json['abr'] as num).toInt() : null,
      filesize: json['filesize'] is num ? (json['filesize'] as num).toInt() : null,
      sizeFormatted: (json['sizeFormatted'] ?? 'Unknown').toString(),
      isEstimate: json['isEstimate'] == true,
      type: (json['type'] ?? 'muxed').toString(),
      hasVideo: json['hasVideo'] == true,
      hasAudio: json['hasAudio'] == true,
      language: json['language']?.toString(),
      languageLabel: json['languageLabel']?.toString(),
      isOriginalAudio: json['isOriginalAudio'] == true,
    );
  }
}

class MediaMetadata {
  final String id;
  final String title;
  final String thumbnail;
  final String durationFormatted;
  final String uploader;
  final String webpageUrl;
  final String description;
  final String? originalLanguage;
  final String? originalLanguageLabel;
  final String? defaultAudioLanguage;
  final List<AudioLanguageOption> audioLanguages;
  final List<MediaFormat> formats;
  final List<MediaFormat> videoFormats;
  final List<MediaFormat> audioFormats;

  const MediaMetadata({
    required this.id,
    required this.title,
    required this.thumbnail,
    required this.durationFormatted,
    required this.uploader,
    required this.webpageUrl,
    required this.description,
    this.originalLanguage,
    this.originalLanguageLabel,
    this.defaultAudioLanguage,
    required this.audioLanguages,
    required this.formats,
    required this.videoFormats,
    required this.audioFormats,
  });

  factory MediaMetadata.fromJson(Map<String, dynamic> json) {
    List<MediaFormat> parseFormats(dynamic list) {
      if (list is! List) return const [];
      return list
          .whereType<Map<String, dynamic>>()
          .map(MediaFormat.fromJson)
          .toList();
    }

    final langs = (json['audioLanguages'] is List)
        ? (json['audioLanguages'] as List)
            .whereType<Map<String, dynamic>>()
            .map(AudioLanguageOption.fromJson)
            .toList()
        : <AudioLanguageOption>[];

    return MediaMetadata(
      id: (json['id'] ?? '').toString(),
      title: (json['title'] ?? 'Untitled Media').toString(),
      thumbnail: (json['thumbnail'] ?? '').toString(),
      durationFormatted: (json['durationFormatted'] ?? '0:00').toString(),
      uploader: (json['uploader'] ?? 'Unknown creator').toString(),
      webpageUrl: (json['webpage_url'] ?? '').toString(),
      description: (json['description'] ?? '').toString(),
      originalLanguage: json['originalLanguage']?.toString(),
      originalLanguageLabel: json['originalLanguageLabel']?.toString(),
      defaultAudioLanguage: json['defaultAudioLanguage']?.toString(),
      audioLanguages: langs,
      formats: parseFormats(json['formats']),
      videoFormats: parseFormats(json['videoFormats']),
      audioFormats: parseFormats(json['audioFormats']),
    );
  }
}

MediaFormat? pickMatchingAudio(
  MediaFormat? videoFormat,
  List<MediaFormat> audioFormats,
  String? preferredLanguage,
) {
  if (audioFormats.isEmpty) return null;

  var candidates = audioFormats;
  if (preferredLanguage != null && preferredLanguage.isNotEmpty) {
    final langMatches =
        audioFormats.where((a) => a.language == preferredLanguage).toList();
    if (langMatches.isNotEmpty) candidates = langMatches;
  } else {
    final origMatches =
        audioFormats.where((a) => a.isOriginalAudio).toList();
    if (origMatches.isNotEmpty) candidates = origMatches;
  }

  final nonDrc =
      candidates.where((a) => !a.formatId.endsWith('-drc')).toList();
  if (nonDrc.isNotEmpty) candidates = nonDrc;

  final isMp4Video = videoFormat != null &&
      (videoFormat.ext == 'mp4' || videoFormat.vcodec.startsWith('avc'));

  if (isMp4Video) {
    for (final a in candidates) {
      if (a.ext == 'm4a' || a.acodec.contains('mp4a')) return a;
    }
  } else {
    for (final a in candidates) {
      if (a.ext == 'webm' || a.acodec.contains('opus')) return a;
    }
  }

  return candidates.first;
}

class DownloadTask {
  final String id;
  final String url;
  final String mode;
  final String? videoFormatId;
  final String? audioFormatId;
  final bool convertToMp3;
  final String status;
  final String phase;
  final int progress;
  final int downloadedBytes;
  final int totalBytes;
  final String speedFormatted;
  final String etaFormatted;
  final String title;
  final String? outputPath;
  final String? error;

  const DownloadTask({
    required this.id,
    this.url = '',
    this.mode = 'merged',
    this.videoFormatId,
    this.audioFormatId,
    this.convertToMp3 = false,
    required this.status,
    required this.phase,
    required this.progress,
    this.downloadedBytes = 0,
    this.totalBytes = 0,
    this.speedFormatted = '0 KB/s',
    this.etaFormatted = '--',
    required this.title,
    this.outputPath,
    this.error,
  });

  bool get isCompleted => status == 'completed';
  bool get isFailed => status == 'failed';
  bool get isCanceled => status == 'canceled';
  bool get isActive => !isCompleted && !isFailed && !isCanceled;

  factory DownloadTask.fromJson(Map<String, dynamic> json) {
    return DownloadTask(
      id: (json['id'] ?? '').toString(),
      url: (json['url'] ?? '').toString(),
      mode: (json['mode'] ?? 'merged').toString(),
      videoFormatId: json['videoFormatId']?.toString(),
      audioFormatId: json['audioFormatId']?.toString(),
      convertToMp3: json['convertToMp3'] == true,
      status: (json['status'] ?? 'queued').toString(),
      phase: (json['phase'] ?? 'Queued').toString(),
      progress: json['progress'] is num ? (json['progress'] as num).toInt() : 0,
      downloadedBytes: json['downloadedBytes'] is num
          ? (json['downloadedBytes'] as num).toInt()
          : 0,
      totalBytes:
          json['totalBytes'] is num ? (json['totalBytes'] as num).toInt() : 0,
      speedFormatted: (json['speedFormatted'] ?? '0 KB/s').toString(),
      etaFormatted: (json['etaFormatted'] ?? '--').toString(),
      title: (json['title'] ?? 'Preparing download...').toString(),
      outputPath: json['outputPath']?.toString(),
      error: json['error']?.toString(),
    );
  }

  DownloadTask mergeWith(DownloadTask update) {
    return DownloadTask(
      id: id,
      url: update.url.isNotEmpty ? update.url : url,
      mode: update.mode.isNotEmpty ? update.mode : mode,
      videoFormatId: update.videoFormatId ?? videoFormatId,
      audioFormatId: update.audioFormatId ?? audioFormatId,
      convertToMp3: update.convertToMp3 || convertToMp3,
      status: update.status,
      phase: update.phase,
      progress: update.progress,
      downloadedBytes: update.downloadedBytes,
      totalBytes: update.totalBytes,
      speedFormatted: update.speedFormatted,
      etaFormatted: update.etaFormatted,
      title: update.title.isNotEmpty ? update.title : title,
      outputPath: update.outputPath ?? outputPath,
      error: update.error,
    );
  }
}

class HistoryItem {
  final String id;
  final String title;
  final String mode;
  final String resolution;
  final String? outputPath;
  final String? fileName;
  final String fileSizeFormatted;
  final String? completedAt;
  final String status;

  const HistoryItem({
    required this.id,
    required this.title,
    required this.mode,
    required this.resolution,
    this.outputPath,
    this.fileName,
    required this.fileSizeFormatted,
    this.completedAt,
    required this.status,
  });

  factory HistoryItem.fromJson(Map<String, dynamic> json) {
    return HistoryItem(
      id: (json['id'] ?? '').toString(),
      title: (json['title'] ?? 'Untitled').toString(),
      mode: (json['mode'] ?? 'merged').toString(),
      resolution: (json['resolution'] ?? 'Standard').toString(),
      outputPath: json['outputPath']?.toString(),
      fileName: json['fileName']?.toString(),
      fileSizeFormatted: (json['fileSizeFormatted'] ?? '0 B').toString(),
      completedAt: json['completedAt']?.toString(),
      status: (json['status'] ?? 'completed').toString(),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'mode': mode,
        'resolution': resolution,
        'outputPath': outputPath,
        'fileName': fileName,
        'fileSizeFormatted': fileSizeFormatted,
        'completedAt': completedAt,
        'status': status,
      };
}
