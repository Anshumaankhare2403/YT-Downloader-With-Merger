import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

class ApkDownloadProgressWidget extends StatelessWidget {
  final int receivedBytes;
  final int totalBytes;
  final int percentage;
  final String phaseLabel;
  final VoidCallback? onCancel;

  const ApkDownloadProgressWidget({
    super.key,
    required this.receivedBytes,
    required this.totalBytes,
    required this.percentage,
    this.phaseLabel = 'Downloading update APK...',
    this.onCancel,
  });

  String _formatBytes(int bytes) {
    if (bytes <= 0) return '0 B';
    const units = ['B', 'KB', 'MB', 'GB'];
    var val = bytes.toDouble();
    var idx = 0;
    while (val >= 1024 && idx < units.length - 1) {
      val /= 1024;
      idx++;
    }
    return '${val.toStringAsFixed(idx == 0 ? 0 : 1)} ${units[idx]}';
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? AppColors.inkElevated : AppColors.canvasBg;
    final border = isDark ? AppColors.inkBorder : AppColors.canvasBorder;
    final text = isDark ? AppColors.inkText : AppColors.canvasText;
    final muted = isDark ? AppColors.inkMuted : AppColors.canvasMuted;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SizedBox(
                width: 15,
                height: 15,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: text,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  phaseLabel,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: text,
                  ),
                ),
              ),
              Text(
                '$percentage%',
                style: TextStyle(
                  fontSize: 12,
                  fontFamily: 'monospace',
                  fontWeight: FontWeight.w800,
                  color: text,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              minHeight: 7,
              value: totalBytes > 0 ? (percentage / 100.0).clamp(0.0, 1.0) : null,
              backgroundColor: isDark ? AppColors.inkBg : Colors.white,
              valueColor: AlwaysStoppedAnimation<Color>(text),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                totalBytes > 0
                    ? '${_formatBytes(receivedBytes)} / ${_formatBytes(totalBytes)}'
                    : '${_formatBytes(receivedBytes)} downloaded',
                style: TextStyle(
                  fontSize: 11,
                  fontFamily: 'monospace',
                  color: muted,
                ),
              ),
              if (onCancel != null)
                TextButton(
                  onPressed: onCancel,
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.crimson,
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Text(
                    'Cancel',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
