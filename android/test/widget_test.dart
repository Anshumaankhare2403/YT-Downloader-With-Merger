import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:yt_downloader_mobile/models/media_models.dart';
import 'package:yt_downloader_mobile/services/local_engine_service.dart';
import 'package:yt_downloader_mobile/theme/app_theme.dart';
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

  testWidgets('DownloadProgressCard displays CONVERTING stage pipeline and progress', (tester) async {
    const convertingTask = DownloadTask(
      id: 't2',
      mode: 'merged',
      status: 'merging',
      phase: 'Converting & merging streams... (53%)',
      progress: 89,
      speedFormatted: '0 KB/s',
      etaFormatted: '--',
      title: '4K Test Video',
    );

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: DownloadProgressCard(task: convertingTask)),
      ),
    );

    expect(find.text('CONVERTING'), findsOneWidget);
    expect(find.text('89%'), findsOneWidget);
    expect(find.text('Download'), findsOneWidget);
    expect(find.text('Convert'), findsOneWidget);
    expect(find.text('Save'), findsOneWidget);
    expect(find.textContaining('Converting & merging media'), findsOneWidget);
    expect(find.textContaining('Speed: 0 KB/s'), findsNothing);
  });

  test('LocalEngineService filters invalid URLs and parses VISIONOS streams', () async {
    final mockClient = MockClient((request) async {
      if (request.url.path == '/watch') {
        return http.Response(
          '<html>"VISITOR_DATA":"VIS123","STS":20800001</html>',
          200,
          headers: {'set-cookie': 'YSC=abc123; Path=/; HttpOnly'},
        );
      }
      if (request.url.path == '/youtubei/v1/player') {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['context']['client']['clientName'], 'VISIONOS');
        return http.Response(
          jsonEncode({
            'playabilityStatus': {'status': 'OK'},
            'videoDetails': {
              'title': 'APIs Explained',
              'author': 'Aced',
              'lengthSeconds': '237',
              'thumbnail': {
                'thumbnails': [
                  {'url': 'https://i.ytimg.com/vi/bxuYDT-BWaI/maxresdefault.jpg', 'width': 1280}
                ]
              }
            },
            'streamingData': {
              'adaptiveFormats': [
                {
                  'itag': 18,
                  'url': '', // Empty URL like WEB/safari client would return; must be ignored!
                  'mimeType': 'video/mp4; codecs="avc1.42001E, mp4a.40.2"',
                },
                {
                  'itag': 399,
                  'url': 'https://rr1.googlevideo.com/videoplayback?itag=399',
                  'mimeType': 'video/mp4; codecs="av01.0.08M.08"',
                  'width': 1920,
                  'height': 1080,
                  'fps': 30,
                  'bitrate': 1200000,
                  'contentLength': '13670894',
                },
                {
                  'itag': 137,
                  'url': 'https://rr1.googlevideo.com/videoplayback?itag=137',
                  'mimeType': 'video/mp4; codecs="avc1.640028"',
                  'width': 1920,
                  'height': 1080,
                  'fps': 30,
                  'bitrate': 2500000,
                  'contentLength': '23001428',
                },
                {
                  'itag': 140,
                  'url': 'https://rr1.googlevideo.com/videoplayback?itag=140&lang=hi',
                  'mimeType': 'audio/mp4; codecs="mp4a.40.2"',
                  'bitrate': 129000,
                  'contentLength': '3833897',
                  'audioTrack': {'id': 'hi.10', 'displayName': 'Hindi', 'audioIsDefault': false},
                },
                {
                  'itag': 140,
                  'url': 'https://rr1.googlevideo.com/videoplayback?itag=140&lang=en',
                  'mimeType': 'audio/mp4; codecs="mp4a.40.2"',
                  'bitrate': 129000,
                  'contentLength': '3833084',
                  'audioTrack': {'id': 'en-US.4', 'displayName': 'English (US) original', 'audioIsDefault': true},
                },
                {
                  'itag': 251,
                  'url': 'https://rr1.googlevideo.com/videoplayback?itag=251&lang=en',
                  'mimeType': 'audio/webm; codecs="opus"',
                  'bitrate': 160000,
                  'contentLength': '4200000',
                  'audioTrack': {'id': 'en-US.4', 'displayName': 'English (US) original', 'audioIsDefault': true},
                },
              ]
            },
          }),
          200,
        );
      }
      return http.Response('Not Found', 404);
    });

    final service = LocalEngineService(httpClient: mockClient);
    final meta = await service.fetchMetadata('https://youtu.be/bxuYDT-BWaI?si=XkjA495VSHzxJmuB');

    expect(meta.id, 'bxuYDT-BWaI');
    expect(meta.title, 'APIs Explained');
    expect(meta.videoFormats.length, 2);
    // H.264 (avc1 itag 137) is sorted ahead of AV1 (av01 itag 399) at 1080p for MediaMuxer reliability
    expect(meta.videoFormats.first.formatId, '137');
    expect(meta.defaultAudioLanguage, 'en-US.4');
    expect(meta.audioFormats.first.language, 'en-US.4');
  });

  test('LocalEngineService falls back to IOS client when VISIONOS returns LOGIN_REQUIRED', () async {
    final mockClient = MockClient((request) async {
      if (request.url.path == '/watch') {
        return http.Response('<html>"VISITOR_DATA":"VIS999"</html>', 200);
      }
      if (request.url.path == '/youtubei/v1/player') {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final clientName = body['context']['client']['clientName'];
        if (clientName == 'VISIONOS') {
          return http.Response(
            jsonEncode({'playabilityStatus': {'status': 'LOGIN_REQUIRED', 'reason': 'Sign in'}}),
            200,
          );
        }
        if (clientName == 'IOS') {
          return http.Response(
            jsonEncode({
              'playabilityStatus': {'status': 'OK'},
              'videoDetails': {'title': 'Fallback Video', 'author': 'Creator', 'lengthSeconds': '60'},
              'streamingData': {
                'adaptiveFormats': [
                  {
                    'itag': 136,
                    'url': 'https://rr1.googlevideo.com/videoplayback?itag=136',
                    'mimeType': 'video/mp4; codecs="avc1.4D401F"',
                    'width': 1280,
                    'height': 720,
                    'fps': 30,
                    'bitrate': 1000000,
                    'contentLength': '5000000',
                  },
                  {
                    'itag': 140,
                    'url': 'https://rr1.googlevideo.com/videoplayback?itag=140',
                    'mimeType': 'audio/mp4; codecs="mp4a.40.2"',
                    'bitrate': 128000,
                    'contentLength': '900000',
                  },
                ]
              },
            }),
            200,
          );
        }
      }
      return http.Response('Not Found', 404);
    });

    final service = LocalEngineService(httpClient: mockClient);
    final meta = await service.fetchMetadata('https://www.youtube.com/watch?v=aqz-KE-bpKQ');
    expect(meta.title, 'Fallback Video');
    expect(meta.videoFormats.single.formatId, '136');
    expect(meta.audioFormats.single.ext, 'm4a');
  });

  test('LocalEngineService parses Instagram shortcode and extracts Reel without PC mode', () async {
    expect(
      LocalEngineService.parseInstagramShortcode(
        'https://www.instagram.com/reel/Dhf_PyySaZ2/?utm_source=ig_web_button_share_sheet',
      ),
      'Dhf_PyySaZ2',
    );
    expect(
      LocalEngineService.parseInstagramShortcode('https://www.instagram.com/p/C123abcXYZ/'),
      'C123abcXYZ',
    );
    expect(
      LocalEngineService.parseInstagramShortcode('https://www.instagram.com/stories/user/123/'),
      isNull,
    );
    expect(
      LocalEngineService.shortcodeToMediaId('Dhf_PyySaZ2'),
      '4062243551164606070',
    );

    final mockClient = MockClient((request) async {
      if (request.url.host == 'www.instagram.com' && request.url.path == '/') {
        return http.Response(
          '<html><script>["LSD",[],{"token":"LSD_TEST_TOKEN"}]</script></html>',
          200,
          headers: {'set-cookie': 'csrftoken=CSRF_TEST_123; Path=/; Secure'},
        );
      }
      if (request.url.path == '/api/v1/web/get_ruling_for_content/') {
        return http.Response(jsonEncode({'status': 'ok'}), 200);
      }
      if (request.url.path == '/api/graphql') {
        expect(request.headers['X-CSRFToken'], 'CSRF_TEST_123');
        expect(request.headers['X-FB-LSD'], 'LSD_TEST_TOKEN');
        expect(
          request.headers['X-FB-Friendly-Name'],
          'PolarisLoggedOutDesktopWWWPostRootContentQuery',
        );
        return http.Response(
          jsonEncode({
            'data': {
              'xig_polaris_media': {
                'if_not_gated_logged_out': {
                  'user': {'username': 'carlyjfrei', 'full_name': 'carly jordan frei'},
                  'caption': {'text': 'Life update xx'},
                  'display_uri': 'https://scontent.cdninstagram.com/thumb.jpg',
                  'video_versions': [
                    {
                      'type': 101,
                      'width': 720,
                      'height': 1280,
                      'url': 'https://instagram.fblr8-1.fna.fbcdn.net/reel_720.mp4',
                    },
                  ],
                  'video_dash_manifest': '''<?xml version="1.0" encoding="UTF-8"?>
<MPD mediaPresentationDuration="PT71.800003S">
  <Period id="0">
    <AdaptationSet id="0" contentType="video">
      <Representation id="v1" bandwidth="1709504" codecs="vp09.00.40.08" mimeType="video/mp4" FBContentLength="15342800" width="1080" height="1920" FBQualityLabel="1080p">
        <BaseURL>https://instagram.fblr8-1.fna.fbcdn.net/dash_1080_vp9.mp4</BaseURL>
      </Representation>
    </AdaptationSet>
    <AdaptationSet id="1" contentType="audio">
      <Representation id="a1" bandwidth="52423" codecs="mp4a.40.5" mimeType="audio/mp4" FBContentLength="471595">
        <BaseURL>https://instagram.fblr8-1.fna.fbcdn.net/dash_audio.mp4</BaseURL>
      </Representation>
    </AdaptationSet>
  </Period>
</MPD>''',
                },
              },
            },
          }),
          200,
        );
      }
      if (request.method == 'HEAD' && request.url.path == '/reel_720.mp4') {
        return http.Response('', 200, headers: {'content-length': '11363185'});
      }
      return http.Response('Not Found', 404);
    });

    final service = LocalEngineService(httpClient: mockClient);
    final meta = await service.fetchMetadata(
      'https://www.instagram.com/reel/Dhf_PyySaZ2/?utm_source=ig_web_button_share_sheet',
    );

    expect(meta.id, 'Dhf_PyySaZ2');
    expect(meta.title, 'Life update xx');
    expect(meta.uploader, 'carly jordan frei (@carlyjfrei)');
    expect(meta.durationFormatted, '1:12');
    expect(meta.webpageUrl, 'https://www.instagram.com/reel/Dhf_PyySaZ2/');
    expect(meta.videoFormats.length, 1);
    expect(meta.videoFormats.first.type, 'muxed');
    expect(meta.videoFormats.first.qualityLabel, '720p');
    expect(meta.videoFormats.first.filesize, 11363185);
    expect(meta.videoFormats.first.sizeFormatted, '10.84 MB');
    expect(meta.audioFormats.single.ext, 'm4a');
    expect(meta.audioFormats.single.filesize, 471595);

    await expectLater(
      service.fetchMetadata('https://www.instagram.com/stories/user/123/'),
      throwsA(isA<UnsupportedError>()),
    );
  });

  test('LocalEngineService parses Facebook Watch URL and extracts HD/SD MP4 + DASH audio without PC mode', () async {
    expect(
      LocalEngineService.parseFacebookVideoId('https://www.facebook.com/watch/?v=846382125018055'),
      '846382125018055',
    );
    expect(
      LocalEngineService.parseFacebookVideoId('https://fb.watch/abcXYZ123/'),
      'abcXYZ123',
    );
    expect(
      LocalEngineService.parseFacebookVideoId('https://www.facebook.com/reel/846382125018055/'),
      '846382125018055',
    );
    expect(
      LocalEngineService.parseFacebookVideoId('https://www.facebook.com/zuck'),
      isNull,
    );

    final mockClient = MockClient((request) async {
      if (request.url.host == 'www.facebook.com' && request.url.path == '/watch/') {
        expect(request.url.queryParameters['v'], '846382125018055');
        const dashXml = r'''<?xml version="1.0" encoding="UTF-8"?>
<MPD mediaPresentationDuration="PT14.547881S">
  <Period id="0">
    <AdaptationSet id="0" contentType="video">
      <Representation id="1378839453835333v" bandwidth="3373016" codecs="av01.0.08M.08" mimeType="video/mp4" width="1080" height="1920" FBQualityLabel="1080p">
        <BaseURL>https://video.fblr8-1.fna.fbcdn.net/dash_1080_av1.mp4</BaseURL>
      </Representation>
    </AdaptationSet>
    <AdaptationSet id="1" contentType="audio">
      <Representation id="1352894095709294a" bandwidth="76014" codecs="mp4a.40.5" mimeType="audio/mp4">
        <BaseURL>https://video.fblr8-1.fna.fbcdn.net/dash_fb_audio.mp4</BaseURL>
      </Representation>
    </AdaptationSet>
  </Period>
</MPD>''';
        final encodedDash = jsonEncode(dashXml);
        return http.Response(
          '''
<html>
<head>
<title>Me directing a reel for my bestie | Facebook</title>
<meta property="og:image" content="https://scontent.fblr8-1.fna.fbcdn.net/thumb_fb.jpg?a=1&amp;b=2" />
</head>
<body>
<script>
{"video_id":"846382125018055","playable_duration_in_ms":14547,"actors":[{"__typename":"User","name":"Facebook"}],"creation_story":{"message":{"text":"Me directing a reel for my bestie"}},"browser_native_hd_url":"https://video.fblr8-1.fna.fbcdn.net/fb_hd.mp4","browser_native_sd_url":"https://video.fblr8-1.fna.fbcdn.net/fb_sd.mp4","videoDeliveryLegacyFields":{"dash_manifest_xml_string":$encodedDash}}
</script>
</body>
</html>
''',
          200,
        );
      }
      if (request.method == 'HEAD' && request.url.path == '/fb_hd.mp4') {
        return http.Response('', 200, headers: {'content-length': '3402323'});
      }
      if (request.method == 'HEAD' && request.url.path == '/fb_sd.mp4') {
        return http.Response('', 200, headers: {'content-length': '776626'});
      }
      if (request.method == 'HEAD' && request.url.path == '/dash_fb_audio.mp4') {
        return http.Response('', 200, headers: {'content-length': '142000'});
      }
      return http.Response('Not Found', 404);
    });

    final service = LocalEngineService(httpClient: mockClient);
    final meta = await service.fetchMetadata(
      'https://www.facebook.com/watch/?v=846382125018055',
    );

    expect(meta.id, '846382125018055');
    expect(meta.title, 'Me directing a reel for my bestie');
    expect(meta.uploader, 'Facebook');
    expect(meta.durationFormatted, '0:15');
    expect(meta.thumbnail, 'https://scontent.fblr8-1.fna.fbcdn.net/thumb_fb.jpg?a=1&b=2');
    expect(meta.videoFormats.length, 2);
    expect(meta.videoFormats[0].qualityLabel, '720p (HD)');
    expect(meta.videoFormats[0].type, 'muxed');
    expect(meta.videoFormats[0].filesize, 3402323);
    expect(meta.videoFormats[1].qualityLabel, '360p (SD)');
    expect(meta.videoFormats[1].filesize, 776626);
    expect(meta.audioFormats.single.ext, 'm4a');
    expect(meta.audioFormats.single.filesize, 142000);

    await expectLater(
      service.fetchMetadata('https://www.facebook.com/zuck'),
      throwsA(isA<UnsupportedError>()),
    );
  });

  test('AppTheme uses monochrome indicator and tap overlay colors without teal fallback', () {
    final dark = AppTheme.dark();
    expect(dark.colorScheme.secondaryContainer, AppColors.inkText);
    expect(dark.colorScheme.onSecondaryContainer, AppColors.inkBg);
    expect(dark.navigationBarTheme.indicatorColor, AppColors.inkText);

    final light = AppTheme.light();
    expect(light.colorScheme.secondaryContainer, AppColors.canvasText);
    expect(light.colorScheme.onSecondaryContainer, Colors.white);
    expect(light.navigationBarTheme.indicatorColor, AppColors.canvasText);
  });
}
