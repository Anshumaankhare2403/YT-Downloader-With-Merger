import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yt_downloader_mobile/models/media_models.dart';
import 'package:yt_downloader_mobile/widgets/download_progress_card.dart';

void main() {
  test('MediaMetadata parses audioLanguages and defaults to original language', () {
    final meta = MediaMetadata.fromJson({
      'id': 'vid1',
      'title': 'Multilingual Video',
      'durationFormatted': '3:20',
      'uploader': 'Creator',
      'webpage_url': 'https://youtube.com/watch?v=vid1',
      'defaultAudioLanguage': 'en',
      'audioLanguages': [
        {'code': 'en', 'label': 'English', 'isOriginal': true},
        {'code': 'es', 'label': 'Spanish', 'isOriginal': false},
      ],
      'formats': [],
      'videoFormats': [
        {
          'format_id': '137',
          'ext': 'mp4',
          'qualityLabel': '1080p',
          'vcodec': 'avc1.640028',
          'acodec': 'none',
          'hasVideo': true,
          'hasAudio': false,
        }
      ],
      'audioFormats': [
        {
          'format_id': '140-es',
          'ext': 'm4a',
          'qualityLabel': '192 kbps',
          'vcodec': 'none',
          'acodec': 'mp4a.40.2',
          'hasVideo': false,
          'hasAudio': true,
          'language': 'es',
          'languageLabel': 'Spanish',
          'isOriginalAudio': false,
        },
        {
          'format_id': '140-en',
          'ext': 'm4a',
          'qualityLabel': '128 kbps',
          'vcodec': 'none',
          'acodec': 'mp4a.40.2',
          'hasVideo': false,
          'hasAudio': true,
          'language': 'en',
          'languageLabel': 'English',
          'isOriginalAudio': true,
        },
      ],
    });

    expect(meta.defaultAudioLanguage, 'en');
    final matched = pickMatchingAudio(
      meta.videoFormats.first,
      meta.audioFormats,
      meta.defaultAudioLanguage,
    );
    expect(matched?.formatId, '140-en');
  });

  testWidgets('DownloadProgressCard hides progress bar once completed', (tester) async {
    const activeTask = DownloadTask(
      id: 't1',
      status: 'downloading',
      phase: 'Downloading video (1080p)...',
      progress: 45,
      speedFormatted: '6.2 MB/s',
      etaFormatted: '4s',
      title: 'Sample Video',
    );

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: DownloadProgressCard(task: activeTask)),
      ),
    );
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(find.text('45%'), findsOneWidget);

    const doneTask = DownloadTask(
      id: 't1',
      status: 'completed',
      phase: 'Download complete',
      progress: 100,
      title: 'Sample Video',
      outputPath: '/downloads/Sample Video.mp4',
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DownloadProgressCard(task: doneTask, onSaveToPhone: () {}),
        ),
      ),
    );
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(find.text('100%'), findsNothing);
    expect(find.text('Save to Phone'), findsOneWidget);
  });
}
