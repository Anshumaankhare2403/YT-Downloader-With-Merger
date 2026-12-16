import 'package:flutter/material.dart';
import '../models/media_models.dart';
import '../theme/app_theme.dart';

class HistoryPage extends StatelessWidget {
  final bool useLocalEngine;
  final List<HistoryItem> history;
  final void Function(String id) onDeleteItem;
  final VoidCallback onClearHistory;
  final Future<void> Function(HistoryItem item) onSaveToPhone;
  final Future<void> Function(HistoryItem item) onOpenFile;

  const HistoryPage({
    super.key,
    required this.useLocalEngine,
    required this.history,
    required this.onDeleteItem,
    required this.onClearHistory,
    required this.onSaveToPhone,
    required this.onOpenFile,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? AppColors.inkCard : AppColors.canvasCard;
    final border = isDark ? AppColors.inkBorder : AppColors.canvasBorder;
    final text = isDark ? AppColors.inkText : AppColors.canvasText;
    final muted = isDark ? AppColors.inkMuted : AppColors.canvasMuted;

    if (history.isEmpty) {
      return Center(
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
              Icon(Icons.history_rounded, size: 42, color: muted),
              const SizedBox(height: 12),
              Text(
                'No Download History',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: text),
              ),
              const SizedBox(height: 6),
              Text(
                'Completed and recent downloads will appear here.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: muted),
              ),
            ],
          ),
        ),
      );
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '${history.length} item${history.length == 1 ? '' : 's'}',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: muted),
              ),
              TextButton.icon(
                onPressed: onClearHistory,
                icon: const Icon(Icons.delete_sweep_outlined, size: 16, color: AppColors.crimson),
                label: const Text('Clear All', style: TextStyle(color: AppColors.crimson)),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
            itemCount: history.length,
            separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (context, index) {
              final item = history[index];
              final isCompleted = item.status == 'completed';
              return Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            item.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: text,
                            ),
                          ),
                        ),
                        IconButton(
                          onPressed: () => onDeleteItem(item.id),
                          icon: Icon(Icons.delete_outline_rounded, size: 18, color: muted),
                          tooltip: 'Remove',
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${item.mode.toUpperCase()} • ${item.resolution} • ${item.fileSizeFormatted}',
                      style: TextStyle(
                        fontSize: 11,
                        color: muted,
                        fontFamily: 'monospace',
                      ),
                    ),
                    if (isCompleted && item.outputPath != null) ...[
                      const SizedBox(height: 10),
                      Align(
                        alignment: Alignment.centerRight,
                        child: OutlinedButton.icon(
                          onPressed: () => useLocalEngine
                              ? onOpenFile(item)
                              : onSaveToPhone(item),
                          icon: Icon(
                            useLocalEngine
                                ? Icons.open_in_new_rounded
                                : Icons.download_for_offline_outlined,
                            size: 16,
                          ),
                          label: Text(useLocalEngine ? 'Open File' : 'Save to Phone'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: text,
                            side: BorderSide(color: border),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
