import 'package:flutter/material.dart';
import '../models/media_models.dart';
import '../theme/app_theme.dart';

class DownloadProgressCard extends StatelessWidget {
  final DownloadTask task;
  final VoidCallback? onCancel;
  final VoidCallback? onRetry;
  final VoidCallback? onSaveToPhone;
  final VoidCallback? onOpenFile;
  final bool isSavingToPhone;

  const DownloadProgressCard({
    super.key,
    required this.task,
    this.onCancel,
    this.onRetry,
    this.onSaveToPhone,
    this.onOpenFile,
    this.isSavingToPhone = false,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? AppColors.inkCard : AppColors.canvasCard;
    final border = isDark ? AppColors.inkBorder : AppColors.canvasBorder;
    final text = isDark ? AppColors.inkText : AppColors.canvasText;
    final muted = isDark ? AppColors.inkMuted : AppColors.canvasMuted;

    Color badgeBg;
    Color badgeFg;
    IconData badgeIcon;
    String badgeLabel;

    if (task.isCompleted) {
      badgeBg = AppColors.emerald.withValues(alpha: 0.15);
      badgeFg = AppColors.emerald;
      badgeIcon = Icons.check_circle_outline_rounded;
      badgeLabel = 'FINISHED';
    } else if (task.isFailed) {
      badgeBg = AppColors.crimson.withValues(alpha: 0.15);
      badgeFg = AppColors.crimson;
      badgeIcon = Icons.error_outline_rounded;
      badgeLabel = 'FAILED';
    } else if (task.isCanceled) {
      badgeBg = muted.withValues(alpha: 0.15);
      badgeFg = muted;
      badgeIcon = Icons.cancel_outlined;
      badgeLabel = 'CANCELED';
    } else {
      badgeBg = isDark ? const Color(0xFF222226) : const Color(0xFFF0ECE4);
      badgeFg = text;
      badgeIcon = Icons.bolt_rounded;
      badgeLabel = 'ACTIVE';
    }

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: badgeBg,
                  borderRadius: BorderRadius.circular(99),
                  border: Border.all(color: badgeFg.withValues(alpha: 0.3)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(badgeIcon, size: 13, color: badgeFg),
                    const SizedBox(width: 4),
                    Text(
                      badgeLabel,
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        color: badgeFg,
                        letterSpacing: 0.6,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  task.phase,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: muted,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            task.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: text,
            ),
          ),
          if (!task.isCompleted) ...[
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: LinearProgressIndicator(
                minHeight: 8,
                value: (task.progress.clamp(0, 100)) / 100.0,
                backgroundColor: isDark ? AppColors.inkBg : const Color(0xFFECE8DF),
                color: task.isFailed
                    ? AppColors.crimson
                    : task.isCanceled
                        ? muted
                        : text,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 10,
              runSpacing: 4,
              children: [
                Text(
                  '${task.progress}%',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: text,
                    fontFamily: 'monospace',
                  ),
                ),
                if (task.isActive && task.speedFormatted.isNotEmpty)
                  Text(
                    '• Speed: ${task.speedFormatted}',
                    style: TextStyle(fontSize: 12, color: muted, fontFamily: 'monospace'),
                  ),
                if (task.isActive && task.etaFormatted != '--')
                  Text(
                    '• ETA: ${task.etaFormatted}',
                    style: TextStyle(fontSize: 12, color: muted, fontFamily: 'monospace'),
                  ),
              ],
            ),
          ],
          if (task.error != null && task.error!.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              'Error: ${task.error}',
              style: const TextStyle(fontSize: 12, color: AppColors.crimson),
            ),
          ],
          if (task.isActive && onCancel != null) ...[
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerRight,
              child: OutlinedButton.icon(
                onPressed: onCancel,
                icon: const Icon(Icons.close_rounded, size: 16, color: AppColors.crimson),
                label: const Text('Cancel', style: TextStyle(color: AppColors.crimson)),
                style: OutlinedButton.styleFrom(
                  side: BorderSide(color: AppColors.crimson.withValues(alpha: 0.4)),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
              ),
            ),
          ],
          if (task.isFailed && onRetry != null) ...[
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerRight,
              child: OutlinedButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh_rounded, size: 16, color: AppColors.amber),
                label: const Text('Retry', style: TextStyle(color: AppColors.amber)),
                style: OutlinedButton.styleFrom(
                  side: BorderSide(color: AppColors.amber.withValues(alpha: 0.4)),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
              ),
            ),
          ],
          if (task.isCompleted && (onOpenFile != null || onSaveToPhone != null)) ...[
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerRight,
              child: onOpenFile != null
                  ? FilledButton.icon(
                      onPressed: onOpenFile,
                      icon: const Icon(Icons.open_in_new_rounded, size: 16),
                      label: const Text('Open File'),
                      style: FilledButton.styleFrom(
                        backgroundColor: text,
                        foregroundColor: isDark ? AppColors.inkBg : Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                    )
                  : FilledButton.icon(
                      onPressed: isSavingToPhone ? null : onSaveToPhone,
                      icon: isSavingToPhone
                          ? SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: isDark ? AppColors.inkBg : Colors.white,
                              ),
                            )
                          : const Icon(Icons.download_for_offline_outlined, size: 16),
                      label: Text(isSavingToPhone ? 'Saving...' : 'Save to Phone'),
                      style: FilledButton.styleFrom(
                        backgroundColor: text,
                        foregroundColor: isDark ? AppColors.inkBg : Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
            ),
          ],
        ],
      ),
    );
  }
}
