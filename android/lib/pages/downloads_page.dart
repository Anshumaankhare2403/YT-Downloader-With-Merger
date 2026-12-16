import 'package:flutter/material.dart';
import '../models/media_models.dart';
import '../theme/app_theme.dart';
import '../widgets/download_progress_card.dart';

class DownloadsPage extends StatefulWidget {
  final bool useLocalEngine;
  final List<DownloadTask> tasks;
  final void Function(String taskId) onCancelTask;
  final void Function(DownloadTask task) onRetryTask;
  final Future<void> Function(DownloadTask task) onSaveToPhone;
  final Future<void> Function(DownloadTask task) onOpenFile;
  final Set<String> savingTaskIds;

  const DownloadsPage({
    super.key,
    required this.useLocalEngine,
    required this.tasks,
    required this.onCancelTask,
    required this.onRetryTask,
    required this.onSaveToPhone,
    required this.onOpenFile,
    required this.savingTaskIds,
  });

  @override
  State<DownloadsPage> createState() => _DownloadsPageState();
}

class _DownloadsPageState extends State<DownloadsPage> {
  String _filter = 'all';

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? AppColors.inkCard : AppColors.canvasCard;
    final border = isDark ? AppColors.inkBorder : AppColors.canvasBorder;
    final text = isDark ? AppColors.inkText : AppColors.canvasText;
    final muted = isDark ? AppColors.inkMuted : AppColors.canvasMuted;

    final filtered = widget.tasks.where((t) {
      if (_filter == 'active') return t.isActive;
      if (_filter == 'completed') return t.isCompleted;
      if (_filter == 'failed') return t.isFailed || t.isCanceled;
      return true;
    }).toList();

    final activeCount = widget.tasks.where((t) => t.isActive).length;

    return Column(
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Row(
            children: [
              _FilterChipButton(
                label: 'All (${widget.tasks.length})',
                selected: _filter == 'all',
                onTap: () => setState(() => _filter = 'all'),
              ),
              const SizedBox(width: 8),
              _FilterChipButton(
                label: 'Active ($activeCount)',
                selected: _filter == 'active',
                onTap: () => setState(() => _filter = 'active'),
              ),
              const SizedBox(width: 8),
              _FilterChipButton(
                label: 'Completed',
                selected: _filter == 'completed',
                onTap: () => setState(() => _filter = 'completed'),
              ),
              const SizedBox(width: 8),
              _FilterChipButton(
                label: 'Failed',
                selected: _filter == 'failed',
                onTap: () => setState(() => _filter = 'failed'),
              ),
            ],
          ),
        ),
        Expanded(
          child: filtered.isEmpty
              ? Center(
                  child: Container(
                    margin: const EdgeInsets.all(24),
                    padding: const EdgeInsets.all(28),
                    decoration: BoxDecoration(
                      color: cardBg,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: border),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.cloud_download_outlined, size: 42, color: muted),
                        const SizedBox(height: 12),
                        Text(
                          'No Downloads Found',
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: text),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          _filter == 'active'
                              ? 'There are currently no downloads in progress.'
                              : 'Paste a media URL on the Downloader tab to start.',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 12, color: muted),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
                  itemCount: filtered.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 12),
                  itemBuilder: (context, index) {
                    final task = filtered[index];
                    return DownloadProgressCard(
                      task: task,
                      isSavingToPhone: widget.savingTaskIds.contains(task.id),
                      onCancel: task.isActive ? () => widget.onCancelTask(task.id) : null,
                      onRetry: task.isFailed ? () => widget.onRetryTask(task) : null,
                      onOpenFile: (task.isCompleted &&
                              widget.useLocalEngine &&
                              task.outputPath != null)
                          ? () => widget.onOpenFile(task)
                          : null,
                      onSaveToPhone: (task.isCompleted && !widget.useLocalEngine)
                          ? () => widget.onSaveToPhone(task)
                          : null,
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _FilterChipButton extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _FilterChipButton({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final text = isDark ? AppColors.inkText : AppColors.canvasText;
    final border = isDark ? AppColors.inkBorder : AppColors.canvasBorder;

    return ChoiceChip(
      label: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: selected ? (isDark ? AppColors.inkBg : Colors.white) : text,
        ),
      ),
      selected: selected,
      onSelected: (_) => onTap(),
      selectedColor: text,
      backgroundColor: isDark ? AppColors.inkCard : AppColors.canvasCard,
      side: BorderSide(color: selected ? text : border),
    );
  }
}
