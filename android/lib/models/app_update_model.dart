import '../config/update_config.dart';

enum AppUpdateStatus {
  upToDate,
  optionalUpdate,
  mandatoryUpdate,
  error,
}

class SemanticVersion implements Comparable<SemanticVersion> {
  final int major;
  final int minor;
  final int patch;
  final String preRelease;

  const SemanticVersion(
    this.major,
    this.minor,
    this.patch, {
    this.preRelease = '',
  });

  static SemanticVersion parse(String raw) {
    var cleaned = raw.trim().replaceFirst(RegExp(r'^v', caseSensitive: false), '');
    final plusIdx = cleaned.indexOf('+');
    if (plusIdx >= 0) {
      cleaned = cleaned.substring(0, plusIdx);
    }

    var pre = '';
    final dashIdx = cleaned.indexOf('-');
    if (dashIdx >= 0) {
      pre = cleaned.substring(dashIdx + 1);
      cleaned = cleaned.substring(0, dashIdx);
    }

    final parts = cleaned.split('.');
    int readPart(int index) {
      if (index >= parts.length) return 0;
      return int.tryParse(parts[index].replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
    }

    return SemanticVersion(readPart(0), readPart(1), readPart(2), preRelease: pre);
  }

  static String normalize(String raw) {
    final v = parse(raw);
    return v.preRelease.isEmpty
        ? '${v.major}.${v.minor}.${v.patch}'
        : '${v.major}.${v.minor}.${v.patch}-${v.preRelease}';
  }

  static int compare(String versionA, String versionB) {
    return parse(versionA).compareTo(parse(versionB));
  }

  @override
  int compareTo(SemanticVersion other) {
    if (major != other.major) return major.compareTo(other.major);
    if (minor != other.minor) return minor.compareTo(other.minor);
    if (patch != other.patch) return patch.compareTo(other.patch);

    // Stable release (empty preRelease) > pre-release tag
    if (preRelease.isEmpty && other.preRelease.isNotEmpty) return 1;
    if (preRelease.isNotEmpty && other.preRelease.isEmpty) return -1;
    if (preRelease == other.preRelease) return 0;
    return preRelease.compareTo(other.preRelease);
  }
}

class AppVersionPolicy {
  final String latestVersion;
  final String minimumSupportedVersion;
  final bool forceUpdate;
  final String releaseNotes;
  final String downloadUrl;

  const AppVersionPolicy({
    this.latestVersion = '',
    this.minimumSupportedVersion = '',
    this.forceUpdate = false,
    this.releaseNotes = '',
    this.downloadUrl = '',
  });

  factory AppVersionPolicy.fromJson(Map<String, dynamic> json) {
    return AppVersionPolicy(
      latestVersion: (json['latestVersion'] ?? '').toString().trim(),
      minimumSupportedVersion:
          (json['minimumSupportedVersion'] ?? '').toString().trim(),
      forceUpdate: json['forceUpdate'] == true,
      releaseNotes: (json['releaseNotes'] ?? '').toString().trim(),
      downloadUrl: (json['downloadUrl'] ?? '').toString().trim(),
    );
  }
}

class AppUpdateInfo {
  final String installedVersion;
  final String installedBuildNumber;
  final String latestVersion;
  final String minimumSupportedVersion;
  final AppUpdateStatus status;
  final String releaseName;
  final String releaseNotes;
  final DateTime? releaseDate;
  final String releasePageUrl;
  final String? apkDownloadUrl;
  final String? apkFileName;
  final int apkFileSizeBytes;
  final DateTime checkedAt;
  final String? errorMessage;
  final bool fromCache;

  const AppUpdateInfo({
    required this.installedVersion,
    this.installedBuildNumber = '',
    required this.latestVersion,
    this.minimumSupportedVersion = '',
    required this.status,
    required this.releaseName,
    required this.releaseNotes,
    this.releaseDate,
    required this.releasePageUrl,
    this.apkDownloadUrl,
    this.apkFileName,
    this.apkFileSizeBytes = 0,
    required this.checkedAt,
    this.errorMessage,
    this.fromCache = false,
  });

  bool get isUpdateAvailable =>
      status == AppUpdateStatus.optionalUpdate ||
      status == AppUpdateStatus.mandatoryUpdate;

  bool get isMandatory => status == AppUpdateStatus.mandatoryUpdate;
  bool get hasApkAsset =>
      apkDownloadUrl != null && apkDownloadUrl!.trim().isNotEmpty;

  factory AppUpdateInfo.fromJson(Map<String, dynamic> json) {
    final statusStr = (json['status'] ?? 'upToDate').toString();
    final status = AppUpdateStatus.values.firstWhere(
      (s) => s.name == statusStr,
      orElse: () => AppUpdateStatus.upToDate,
    );

    return AppUpdateInfo(
      installedVersion: (json['installedVersion'] ?? '').toString(),
      installedBuildNumber: (json['installedBuildNumber'] ?? '').toString(),
      latestVersion: (json['latestVersion'] ?? '').toString(),
      minimumSupportedVersion:
          (json['minimumSupportedVersion'] ?? '').toString(),
      status: status,
      releaseName: (json['releaseName'] ?? '').toString(),
      releaseNotes: (json['releaseNotes'] ?? '').toString(),
      releaseDate: DateTime.tryParse((json['releaseDate'] ?? '').toString()),
      releasePageUrl:
          (json['releasePageUrl'] ?? UpdateConfig.releasesPageUrl).toString(),
      apkDownloadUrl: json['apkDownloadUrl']?.toString(),
      apkFileName: json['apkFileName']?.toString(),
      apkFileSizeBytes: json['apkFileSizeBytes'] is num
          ? (json['apkFileSizeBytes'] as num).toInt()
          : 0,
      checkedAt: DateTime.tryParse((json['checkedAt'] ?? '').toString()) ??
          DateTime.now(),
      errorMessage: json['errorMessage']?.toString(),
      fromCache: json['fromCache'] == true,
    );
  }

  Map<String, dynamic> toJson() => {
        'installedVersion': installedVersion,
        'installedBuildNumber': installedBuildNumber,
        'latestVersion': latestVersion,
        'minimumSupportedVersion': minimumSupportedVersion,
        'status': status.name,
        'releaseName': releaseName,
        'releaseNotes': releaseNotes,
        'releaseDate': releaseDate?.toIso8601String(),
        'releasePageUrl': releasePageUrl,
        'apkDownloadUrl': apkDownloadUrl,
        'apkFileName': apkFileName,
        'apkFileSizeBytes': apkFileSizeBytes,
        'checkedAt': checkedAt.toIso8601String(),
        'errorMessage': errorMessage,
        'fromCache': fromCache,
      };
}
