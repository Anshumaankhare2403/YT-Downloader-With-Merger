import '../config/update_config.dart';

class GitHubReleaseAsset {
  final String name;
  final String browserDownloadUrl;
  final int size;
  final String contentType;

  const GitHubReleaseAsset({
    required this.name,
    required this.browserDownloadUrl,
    required this.size,
    required this.contentType,
  });

  bool get isApk =>
      name.toLowerCase().endsWith('.apk') ||
      contentType.toLowerCase() == 'application/vnd.android.package-archive';

  factory GitHubReleaseAsset.fromJson(Map<String, dynamic> json) {
    return GitHubReleaseAsset(
      name: (json['name'] ?? '').toString(),
      browserDownloadUrl: (json['browser_download_url'] ?? '').toString(),
      size: json['size'] is num ? (json['size'] as num).toInt() : 0,
      contentType: (json['content_type'] ?? '').toString(),
    );
  }

  Map<String, dynamic> toJson() => {
        'name': name,
        'browser_download_url': browserDownloadUrl,
        'size': size,
        'content_type': contentType,
      };
}

class GitHubReleaseModel {
  final String tagName;
  final String name;
  final String body;
  final String htmlUrl;
  final DateTime? publishedAt;
  final List<GitHubReleaseAsset> assets;

  const GitHubReleaseModel({
    required this.tagName,
    required this.name,
    required this.body,
    required this.htmlUrl,
    this.publishedAt,
    required this.assets,
  });

  GitHubReleaseAsset? get apkAsset {
    final validApks = assets
        .where((a) => a.isApk && UpdateConfig.isTrustedGitHubUrl(a.browserDownloadUrl))
        .toList();
    if (validApks.isEmpty) return null;
    final namedAndroid = validApks.where(
      (a) => a.name.toLowerCase().contains('android'),
    );
    return namedAndroid.isNotEmpty ? namedAndroid.first : validApks.first;
  }

  factory GitHubReleaseModel.fromJson(Map<String, dynamic> json) {
    final rawAssets = json['assets'];
    final assets = rawAssets is List
        ? rawAssets
            .whereType<Map<String, dynamic>>()
            .map(GitHubReleaseAsset.fromJson)
            .toList()
        : const <GitHubReleaseAsset>[];

    return GitHubReleaseModel(
      tagName: (json['tag_name'] ?? '').toString(),
      name: (json['name'] ?? json['tag_name'] ?? '').toString(),
      body: (json['body'] ?? '').toString(),
      htmlUrl: (json['html_url'] ?? UpdateConfig.releasesPageUrl).toString(),
      publishedAt: DateTime.tryParse((json['published_at'] ?? '').toString()),
      assets: assets,
    );
  }

  Map<String, dynamic> toJson() => {
        'tag_name': tagName,
        'name': name,
        'body': body,
        'html_url': htmlUrl,
        'published_at': publishedAt?.toIso8601String(),
        'assets': assets.map((a) => a.toJson()).toList(),
      };
}
