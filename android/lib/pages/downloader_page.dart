import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/media_models.dart';
import '../services/api_service.dart';
import '../services/local_engine_service.dart';
import '../theme/app_theme.dart';
import '../widgets/inspection_skeleton.dart';

class DownloaderPage extends StatefulWidget {
  final bool useLocalEngine;
  final ApiService api;
  final LocalEngineService localEngine;
  final void Function(DownloadTask task) onDownloadStarted;
  final Future<DownloadTask> Function(DownloadTask task) onStartLocalDownload;

  const DownloaderPage({
    super.key,
    required this.useLocalEngine,
    required this.api,
    required this.localEngine,
    required this.onDownloadStarted,
    required this.onStartLocalDownload,
  });

  @override
  State<DownloaderPage> createState() => _DownloaderPageState();
}

class _DownloaderPageState extends State<DownloaderPage> {
  final _urlController = TextEditingController();
  final _filenameController = TextEditingController();

  bool _isLoading = false;
  bool _isStarting = false;
  String? _error;
  MediaMetadata? _metadata;

  String _mode = 'merged'; // 'merged' | 'video' | 'audio'
  MediaFormat? _selectedFormat;
  String? _selectedAudioLanguage;
  bool _convertToMp3 = false;

  @override
  void dispose() {
    _urlController.dispose();
    _filenameController.dispose();
    super.dispose();
  }

  Future<void> _pasteFromClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (data?.text != null && data!.text!.trim().isNotEmpty) {
      setState(() {
        _urlController.text = data.text!.trim();
        _error = null;
      });
    }
  }

  Future<void> _inspectUrl() async {
    final raw = _urlController.text.trim();
    if (raw.isEmpty || (!raw.startsWith('http://') && !raw.startsWith('https://'))) {
      setState(() {
        _error = 'Please enter a valid http:// or https:// media URL.';
      });
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      final meta = widget.useLocalEngine
          ? await widget.localEngine.fetchMetadata(raw)
          : await widget.api.fetchMetadata(raw);
      if (!mounted) return;
      setState(() {
        _metadata = meta;
        _filenameController.text = meta.title;
        _selectedAudioLanguage = meta.defaultAudioLanguage ??
            (meta.audioLanguages.isNotEmpty ? meta.audioLanguages.first.code : null);
        _selectedFormat = _mode == 'audio'
            ? (meta.audioFormats.isNotEmpty ? meta.audioFormats.first : null)
            : (meta.videoFormats.isNotEmpty ? meta.videoFormats.first : null);
      });
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _error = err.toString().replaceFirst('Exception: ', '');
        _metadata = null;
      });
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  void _changeMode(String newMode) {
    setState(() {
      _mode = newMode;
      final meta = _metadata;
      if (meta == null) return;
      _selectedFormat = newMode == 'audio'
          ? (meta.audioFormats.isNotEmpty ? meta.audioFormats.first : null)
          : (meta.videoFormats.isNotEmpty ? meta.videoFormats.first : null);
    });
  }

  List<MediaFormat> _uniqueVideoResolutions(List<MediaFormat> videos) {
    final seen = <String>{};
    final result = <MediaFormat>[];
    for (final v in videos) {
      final key = (v.height ?? v.resolution).toString();
      if (seen.add(key)) {
        result.add(v);
      }
    }
    return result;
  }

  Future<void> _startDownload() async {
    final meta = _metadata;
    final selected = _selectedFormat;
    if (meta == null || selected == null) return;

    setState(() {
      _isStarting = true;
      _error = null;
    });

    try {
      final mergedAudio = _mode == 'merged'
          ? pickMatchingAudio(selected, meta.audioFormats, _selectedAudioLanguage)
          : null;

      final targetUrl =
          meta.webpageUrl.isNotEmpty ? meta.webpageUrl : _urlController.text.trim();
      final chosenName = _filenameController.text.trim().isNotEmpty
          ? _filenameController.text.trim()
          : meta.title;
      final audioId = _mode == 'audio'
          ? selected.formatId
          : (_mode == 'merged' ? mergedAudio?.formatId : null);

      if (widget.useLocalEngine) {
        final localTask = DownloadTask(
          id: 'task_${DateTime.now().millisecondsSinceEpoch}',
          url: targetUrl,
          mode: _mode,
          videoFormatId: _mode != 'audio' ? selected.formatId : null,
          audioFormatId: audioId,
          convertToMp3: false,
          status: 'queued',
          phase: 'Starting on-device download...',
          progress: 0,
          title: chosenName,
        );
        widget.onDownloadStarted(localTask);
        unawaited(widget.onStartLocalDownload(localTask));
      } else {
        final task = await widget.api.startDownload(
          url: targetUrl,
          mode: _mode,
          videoFormatId: _mode != 'audio' ? selected.formatId : null,
          audioFormatId: audioId,
          customFilename: chosenName,
          title: meta.title,
          thumbnail: meta.thumbnail,
          convertToMp3: _mode == 'audio' ? _convertToMp3 : false,
        );

        if (!mounted) return;
        widget.onDownloadStarted(task);
      }
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _error = err.toString().replaceFirst('Exception: ', '');
      });
    } finally {
      if (mounted) {
        setState(() {
          _isStarting = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? AppColors.inkCard : AppColors.canvasCard;
    final border = isDark ? AppColors.inkBorder : AppColors.canvasBorder;
    final text = isDark ? AppColors.inkText : AppColors.canvasText;
    final muted = isDark ? AppColors.inkMuted : AppColors.canvasMuted;

    final meta = _metadata;
    final matchedAudio = (_mode == 'merged' && meta != null && _selectedFormat != null)
        ? pickMatchingAudio(_selectedFormat, meta.audioFormats, _selectedAudioLanguage)
        : null;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
      children: [
        // URL Input Card
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: border, width: 1.5),
          ),
          child: Column(
            children: [
              Row(
                children: [
                  Icon(Icons.link_rounded, size: 20, color: muted),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _urlController,
                      enabled: !_isLoading,
                      style: TextStyle(fontSize: 14, color: text),
                      decoration: InputDecoration(
                        hintText: 'Paste YouTube, Instagram, or Facebook URL...',
                        hintStyle: TextStyle(color: muted, fontSize: 14),
                        border: InputBorder.none,
                        isDense: true,
                      ),
                      onSubmitted: (_) => _inspectUrl(),
                    ),
                  ),
                  if (_urlController.text.isNotEmpty)
                    IconButton(
                      onPressed: _isLoading
                          ? null
                          : () => setState(() {
                                _urlController.clear();
                                _error = null;
                              }),
                      icon: Icon(Icons.close_rounded, size: 18, color: muted),
                      tooltip: 'Clear',
                    ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  OutlinedButton.icon(
                    onPressed: _isLoading ? null : _pasteFromClipboard,
                    icon: const Icon(Icons.content_paste_rounded, size: 16),
                    label: const Text('Paste'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: text,
                      side: BorderSide(color: border),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _isLoading ? null : _inspectUrl,
                      icon: _isLoading
                          ? SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: isDark ? AppColors.inkBg : Colors.white,
                              ),
                            )
                          : const Icon(Icons.search_rounded, size: 18),
                      label: Text(
                        _isLoading ? 'Inspecting...' : 'Inspect Media',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      style: FilledButton.styleFrom(
                        backgroundColor: text,
                        foregroundColor: isDark ? AppColors.inkBg : Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),

        if (_error != null) ...[
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.crimson.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.crimson.withValues(alpha: 0.35)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.error_outline_rounded, color: AppColors.crimson, size: 18),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    _error!,
                    style: const TextStyle(color: AppColors.crimson, fontSize: 13),
                  ),
                ),
              ],
            ),
          ),
        ],

        if (_isLoading) ...[
          const SizedBox(height: 18),
          const InspectionSkeleton(),
        ],

        if (!_isLoading && meta != null) ...[
          const SizedBox(height: 18),
          // Video Preview Card
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (meta.thumbnail.isNotEmpty)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Stack(
                      children: [
                        AspectRatio(
                          aspectRatio: 16 / 9,
                          child: Image.network(
                            meta.thumbnail,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => Container(
                              color: isDark ? AppColors.inkBg : AppColors.canvasBg,
                              child: Icon(Icons.movie_outlined, size: 42, color: muted),
                            ),
                          ),
                        ),
                        Positioned(
                          right: 8,
                          bottom: 8,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.78),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              meta.durationFormatted,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontFamily: 'monospace',
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 12),
                Text(
                  meta.title,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: text,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${meta.uploader} • ${meta.formats.length} formats',
                  style: TextStyle(fontSize: 12, color: muted),
                ),
              ],
            ),
          ),

          const SizedBox(height: 16),
          Text(
            'Select Download Mode',
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: text),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              _ModeCard(
                title: 'Video + Audio',
                subtitle: 'Merged',
                icon: Icons.movie_creation_outlined,
                selected: _mode == 'merged',
                onTap: () => _changeMode('merged'),
              ),
              const SizedBox(width: 8),
              _ModeCard(
                title: 'Video Only',
                subtitle: 'Silent',
                icon: Icons.videocam_outlined,
                selected: _mode == 'video',
                onTap: () => _changeMode('video'),
              ),
              const SizedBox(width: 8),
              _ModeCard(
                title: 'Audio Only',
                subtitle: 'Music / MP3',
                icon: Icons.music_note_outlined,
                selected: _mode == 'audio',
                onTap: () => _changeMode('audio'),
              ),
            ],
          ),

          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _mode == 'audio' ? 'Select Audio Stream' : 'Available Resolutions',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: text),
                ),
                if (_mode == 'audio' && !widget.useLocalEngine) ...[
                  const SizedBox(height: 6),
                  Material(
                    type: MaterialType.transparency,
                    child: SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        'Convert to MP3 (256 kbps)',
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: text),
                      ),
                      value: _convertToMp3,
                      onChanged: (v) => setState(() => _convertToMp3 = v),
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: (_mode == 'audio'
                          ? meta.audioFormats
                          : _uniqueVideoResolutions(meta.videoFormats))
                      .map((fmt) {
                    final isSelected = _selectedFormat?.formatId == fmt.formatId;
                    return ChoiceChip(
                      selected: isSelected,
                      onSelected: (_) => setState(() => _selectedFormat = fmt),
                      selectedColor: text,
                      backgroundColor: isDark ? AppColors.inkBg : AppColors.canvasBg,
                      side: BorderSide(color: isSelected ? text : border),
                      label: Text(
                        _mode == 'audio'
                            ? '${fmt.qualityLabel} (${fmt.languageLabel ?? fmt.ext}) • ${fmt.sizeFormatted}'
                            : '${fmt.qualityLabel} (${fmt.ext.toUpperCase()}) • ${fmt.sizeFormatted}',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: isSelected
                              ? (isDark ? AppColors.inkBg : Colors.white)
                              : text,
                        ),
                      ),
                    );
                  }).toList(),
                ),
                if (_mode == 'merged') ...[
                  const SizedBox(height: 16),
                  Divider(color: border, height: 1),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.translate_rounded, size: 16, color: text),
                          const SizedBox(width: 6),
                          Text(
                            'Audio Language',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                              color: text,
                            ),
                          ),
                        ],
                      ),
                      if (matchedAudio != null)
                        Text(
                          '${matchedAudio.acodec.split('.').first}${matchedAudio.abr != null ? ' • ${matchedAudio.abr} kbps' : ''}',
                          style: TextStyle(
                            fontSize: 11,
                            color: muted,
                            fontFamily: 'monospace',
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (meta.audioLanguages.isNotEmpty)
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: meta.audioLanguages.map((lang) {
                        final active =
                            (_selectedAudioLanguage ?? meta.defaultAudioLanguage) == lang.code;
                        return ChoiceChip(
                          selected: active,
                          onSelected: (_) => setState(() => _selectedAudioLanguage = lang.code),
                          selectedColor: text,
                          backgroundColor: isDark ? AppColors.inkBg : AppColors.canvasBg,
                          side: BorderSide(color: active ? text : border),
                          label: Text(
                            lang.isOriginal ? '${lang.label} • Original' : lang.label,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: active
                                  ? (isDark ? AppColors.inkBg : Colors.white)
                                  : text,
                            ),
                          ),
                        );
                      }).toList(),
                    )
                  else
                    Chip(
                      backgroundColor: text,
                      label: Text(
                        '${meta.originalLanguageLabel ?? 'Original (Default Track)'} • Original',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: isDark ? AppColors.inkBg : Colors.white,
                        ),
                      ),
                    ),
                ],
              ],
            ),
          ),

          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Output File Name',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: muted),
                ),
                const SizedBox(height: 6),
                TextField(
                  controller: _filenameController,
                  style: TextStyle(fontSize: 14, color: text),
                  decoration: InputDecoration(
                    filled: true,
                    fillColor: isDark ? AppColors.inkBg : AppColors.canvasBg,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: border),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: border),
                    ),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: (_isStarting || _selectedFormat == null) ? null : _startDownload,
                    icon: const Icon(Icons.download_rounded, size: 18),
                    label: Text(
                      _isStarting
                          ? 'Preparing...'
                          : 'Download ${_selectedFormat?.qualityLabel ?? ''}',
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    style: FilledButton.styleFrom(
                      backgroundColor: text,
                      foregroundColor: isDark ? AppColors.inkBg : Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _ModeCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  const _ModeCard({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = selected
        ? (isDark ? AppColors.inkElevated : AppColors.canvasCard)
        : (isDark ? AppColors.inkCard : AppColors.canvasCard.withValues(alpha: 0.8));
    final border = selected
        ? (isDark ? AppColors.inkText : AppColors.canvasText)
        : (isDark ? AppColors.inkBorder : AppColors.canvasBorder);
    final text = isDark ? AppColors.inkText : AppColors.canvasText;
    final muted = isDark ? AppColors.inkMuted : AppColors.canvasMuted;

    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: border, width: selected ? 2 : 1),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 20, color: text),
              const SizedBox(height: 8),
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: text),
              ),
              Text(
                subtitle,
                style: TextStyle(fontSize: 11, color: muted),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
