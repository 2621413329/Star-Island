import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/mood_theme.dart';
import '../../../core/utils/mood_period.dart';
import '../../../data/models/mood_report_models.dart';
import '../../../design_system/island_decorations.dart';
import '../../../core/membership/vip_guard.dart';

/// 心情状态页：当前筛选周期下的总体 AI 心情总结（约 100 字，完整展示不截断）。
class MoodSummarySection extends StatelessWidget {
  const MoodSummarySection({
    super.key,
    required this.palette,
    required this.period,
    required this.summaryAsync,
    this.locked = false,
    this.onRetry,
  });

  final MoodPalette palette;
  final MoodStatusPeriod period;
  final AsyncValue<MoodPeriodSummaryModel> summaryAsync;
  final bool locked;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '心情总结',
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: palette.accent,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          '${period.label} · 总体概览',
          style: TextStyle(
            fontSize: 12,
            color: palette.primary.withValues(alpha: 0.55),
          ),
        ),
        const SizedBox(height: 10),
        VipFeatureMask(
          locked: locked,
          message: '开通 VIP 查看 AI 心情总结',
          child: locked
              ? _LockedMoodSummaryPreview(palette: palette, period: period)
              : summaryAsync.when(
                  loading: () => IslandGlassCard(
                    palette: palette,
                    padding: const EdgeInsets.all(16),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: palette.accent,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Text(
                          '正在生成${period.label}心情总结…',
                          style: TextStyle(
                            fontSize: 13,
                            color: palette.primary.withValues(alpha: 0.65),
                          ),
                        ),
                      ],
                    ),
                  ),
                  error: (_, __) => IslandGlassCard(
                    palette: palette,
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '暂时无法生成${period.label}总结，请稍后下拉刷新',
                          style: TextStyle(
                            fontSize: 13,
                            height: 1.45,
                            color: palette.primary.withValues(alpha: 0.6),
                          ),
                        ),
                        if (onRetry != null) ...[
                          const SizedBox(height: 8),
                          _SummaryRetryButton(
                            palette: palette,
                            onPressed: onRetry!,
                          ),
                        ],
                      ],
                    ),
                  ),
                  data: (summary) {
                    final summaryText = summary.summary.trim();
                    if (summaryText.isEmpty ||
                        summaryText.contains('还没有心情记录')) {
                      return IslandGlassCard(
                        palette: palette,
                        padding: const EdgeInsets.all(16),
                        child: Text(
                          summaryText.isEmpty
                              ? '${period.label}还没有心情记录\n记下日常后这里会出现总体总结'
                              : summaryText,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 13,
                            height: 1.45,
                            color: palette.primary.withValues(alpha: 0.6),
                          ),
                        ),
                      );
                    }
                    return IslandGlassCard(
                      palette: palette,
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${period.label}总结',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: palette.accent,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            summary.summary,
                            style: TextStyle(
                              fontSize: 14,
                              height: 1.5,
                              fontWeight: FontWeight.w600,
                              color: palette.primary,
                            ),
                          ),
                          if (summary.totalMoments > 0) ...[
                            const SizedBox(height: 6),
                            Text(
                              '基于 ${summary.totalMoments} 条心情记录',
                              style: TextStyle(
                                fontSize: 12,
                                color: palette.primary.withValues(alpha: 0.5),
                              ),
                            ),
                          ],
                          if (summary.canRetry && onRetry != null) ...[
                            const SizedBox(height: 4),
                            Text(
                              '这次生成超时了，上面是先整理好的总结。',
                              style: TextStyle(
                                fontSize: 12,
                                height: 1.4,
                                color: palette.primary.withValues(alpha: 0.55),
                              ),
                            ),
                            _SummaryRetryButton(
                              palette: palette,
                              onPressed: onRetry!,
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

class _SummaryRetryButton extends StatelessWidget {
  const _SummaryRetryButton({
    required this.palette,
    required this.onPressed,
  });

  final MoodPalette palette;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: TextButton(
        onPressed: onPressed,
        style: TextButton.styleFrom(
          foregroundColor: palette.accent,
          padding: const EdgeInsets.symmetric(horizontal: 0, vertical: 4),
          minimumSize: Size.zero,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        child: const Text('重新生成'),
      ),
    );
  }
}

class _LockedMoodSummaryPreview extends StatelessWidget {
  const _LockedMoodSummaryPreview({
    required this.palette,
    required this.period,
  });

  final MoodPalette palette;
  final MoodStatusPeriod period;

  @override
  Widget build(BuildContext context) {
    return IslandGlassCard(
      palette: palette,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${period.label}总结',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: palette.accent,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            '这段时间的情绪起伏已经被整理成温柔的观察摘要，会结合日常内容、心情分布和成长标签给出更完整的回顾。',
            style: TextStyle(
              fontSize: 14,
              height: 1.5,
              fontWeight: FontWeight.w600,
              color: palette.primary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '基于最近的心情记录生成',
            style: TextStyle(
              fontSize: 12,
              color: palette.primary.withValues(alpha: 0.5),
            ),
          ),
        ],
      ),
    );
  }
}
