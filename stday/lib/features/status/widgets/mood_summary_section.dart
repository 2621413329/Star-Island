import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/companion_roles.dart';
import '../../../core/membership/vip_guard.dart';
import '../../../core/models/user_companion.dart';
import '../../../core/storage/summary_letter_store.dart';
import '../../../core/theme/mood_theme.dart';
import '../../../core/utils/mood_period.dart';
import '../../../core/utils/summary_letter_progress.dart';
import '../../../data/models/mood_report_models.dart';
import '../../../design_system/companion_loading.dart';
import '../../../design_system/island_decorations.dart';
import '../../../providers/mood_status_provider.dart';
import '../../../providers/summary_letter_provider.dart';

/// 心情状态页：今天 / 本周可随时写成一段话；本月 / 本年先看进度，够了才收成一封信。
class MoodSummarySection extends StatelessWidget {
  const MoodSummarySection({
    super.key,
    required this.palette,
    required this.period,
    required this.companion,
    required this.unlock,
    this.diaryLines = const [],
    required this.summaryAsync,
    this.requested = false,
    this.locked = false,
    this.progressLoading = false,
    this.letterBoxLoading = false,
    this.savedLetter,
    this.canRewrite = false,
    this.onGenerate,
    this.onRetry,
    this.onRewrite,
    this.onRegenerate,
  });

  final MoodPalette palette;
  final MoodStatusPeriod period;
  final UserCompanion companion;
  final SummaryUnlockView unlock;
  final List<String> diaryLines;
  final AsyncValue<MoodPeriodSummaryModel>? summaryAsync;
  final bool requested;
  final bool locked;
  final bool progressLoading;
  final bool letterBoxLoading;
  final SavedSummaryLetter? savedLetter;
  final bool canRewrite;
  final VoidCallback? onGenerate;
  final VoidCallback? onRetry;
  final VoidCallback? onRewrite;
  final VoidCallback? onRegenerate;

  @override
  Widget build(BuildContext context) {
    final live = summaryAsync?.asData?.value;
    final loading = requested && (summaryAsync?.isLoading ?? false);
    final failed = requested && (summaryAsync?.hasError ?? false);
    final liveText = live?.summary.trim() ?? '';
    final liveEmpty = _isEmptySummary(liveText);
    final showSaved = savedLetter != null && !loading;
    final showLiveLetter =
        !showSaved && requested && live != null && !liveEmpty && !failed;

    late final Widget content;
    var openToEveryone = false;
    if (!requested &&
        unlock.usesProgress &&
        savedLetter == null &&
        (progressLoading || letterBoxLoading)) {
      openToEveryone = true;
      content = _QuietCard(
        palette: palette,
        message: letterBoxLoading
            ? '正在把之前写下的信找出来…'
            : period == MoodStatusPeriod.year
                ? '正在数你今年写下的日子…'
                : '正在数你这个月写下的日子…',
      );
    } else if (loading) {
      content = _LoadingCard(
        palette: palette,
        period: period,
        companion: companion,
        lines: diaryLines,
      );
    } else if (failed && savedLetter == null) {
      content = _ErrorCard(palette: palette, onRetry: onRetry);
    } else if (showSaved || showLiveLetter) {
      final saved = savedLetter;
      final shortPeriod = period == MoodStatusPeriod.today ||
          period == MoodStatusPeriod.week;
      content = _LetterCard(
        palette: palette,
        title: unlock.cardTitle,
        summary: showSaved ? saved!.summary : liveText,
        totalMoments: showSaved ? saved!.totalMoments : live!.totalMoments,
        canRetry: failed || (showSaved ? saved!.canRetry : live!.canRetry),
        failureNote: failed ? '这次没能重写，上一封信还在。过一会儿可以再试一次。' : null,
        canRewrite: !failed && canRewrite,
        onRetry: onRetry,
        onRewrite: onRewrite,
        onRegenerate: !failed && shortPeriod ? onRegenerate : null,
      );
    } else if (requested && live != null && liveEmpty) {
      content = _QuietCard(
        palette: palette,
        message: '还没有可以收成一段话的日常。你写下一笔，这里就会开始长出来。',
      );
    } else if (unlock.usesProgress && !unlock.unlocked) {
      openToEveryone = true;
      content = _ProgressCard(palette: palette, unlock: unlock);
    } else {
      content = _GenerateSummaryCard(
        palette: palette,
        message:
            unlock.usesProgress ? unlock.readyMessage : unlock.inviteMessage,
        buttonLabel: unlock.generateLabel,
        onGenerate: onGenerate,
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '心情总结',
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: palette.accent,
          ),
        ),
        const SizedBox(height: 10),
        if (openToEveryone)
          content
        else
          VipFeatureMask(
            locked: locked,
            message: '开通会员后，伙伴可以把这些日子写成一封信',
            child: content,
          ),
      ],
    );
  }
}

bool _isEmptySummary(String text) {
  final cleaned = text.trim();
  return cleaned.isEmpty || cleaned.contains('还没有心情记录');
}

/// 月信 / 年信生成完成后留在本机，下次打开直接读。
class SummaryLetterPersist extends ConsumerStatefulWidget {
  const SummaryLetterPersist({
    super.key,
    required this.summaryKey,
    required this.userId,
    required this.period,
    required this.scopeKey,
    required this.diaryDays,
    required this.activeMonths,
    required this.progressReady,
  });

  final MoodSummaryKey summaryKey;
  final String? userId;
  final String period;
  final String scopeKey;
  final int diaryDays;
  final int activeMonths;
  final bool progressReady;

  @override
  ConsumerState<SummaryLetterPersist> createState() =>
      _SummaryLetterPersistState();
}

class _SummaryLetterPersistState extends ConsumerState<SummaryLetterPersist> {
  String? _lastSignature;

  @override
  Widget build(BuildContext context) {
    ref.listen(moodPeriodSummaryProvider(widget.summaryKey), (_, next) {
      final data = next.valueOrNull;
      if (data != null) _persist(data);
    });
    final current =
        ref.watch(moodPeriodSummaryProvider(widget.summaryKey)).valueOrNull;
    if (current != null) {
      final snapshot = current;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _persist(snapshot);
      });
    }
    return const SizedBox.shrink();
  }

  void _persist(MoodPeriodSummaryModel summary) {
    if (!widget.progressReady || widget.diaryDays <= 0) return;
    final userId = widget.userId;
    if (userId == null || userId.isEmpty) return;
    final text = summary.summary.trim();
    if (_isEmptySummary(text)) return;
    final signature =
        '$text|${widget.diaryDays}|${summary.canRetry}|${summary.totalMoments}';
    if (_lastSignature == signature) return;
    _lastSignature = signature;
    ref.read(summaryLetterBoxProvider.notifier).remember(
          SavedSummaryLetter(
            userId: userId,
            period: widget.period,
            scopeKey: widget.scopeKey,
            summary: text,
            aiGenerated: summary.aiGenerated,
            canRetry: summary.canRetry,
            totalMoments: summary.totalMoments,
            diaryDaysAtWrite: widget.diaryDays,
            activeMonthsAtWrite: widget.activeMonths,
          ),
        );
  }
}

class _QuietCard extends StatelessWidget {
  const _QuietCard({
    required this.palette,
    required this.message,
  });

  final MoodPalette palette;
  final String message;

  @override
  Widget build(BuildContext context) {
    return IslandGlassCard(
      palette: palette,
      padding: const EdgeInsets.all(16),
      child: Text(
        message,
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 13,
          height: 1.5,
          color: palette.primary.withValues(alpha: 0.66),
        ),
      ),
    );
  }
}

class _ErrorCard extends StatelessWidget {
  const _ErrorCard({
    required this.palette,
    this.onRetry,
  });

  final MoodPalette palette;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return IslandGlassCard(
      palette: palette,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '这次没能写好，过一会儿再试一次就好。',
            style: TextStyle(
              fontSize: 13,
              height: 1.5,
              color: palette.primary.withValues(alpha: 0.66),
            ),
          ),
          if (onRetry != null) ...[
            const SizedBox(height: 8),
            _SummaryTextButton(
              palette: palette,
              label: '再试一次',
              onPressed: onRetry!,
            ),
          ],
        ],
      ),
    );
  }
}

class _LetterCard extends StatelessWidget {
  const _LetterCard({
    required this.palette,
    required this.title,
    required this.summary,
    required this.totalMoments,
    required this.canRetry,
    required this.canRewrite,
    this.failureNote,
    this.onRetry,
    this.onRewrite,
    this.onRegenerate,
  });

  final MoodPalette palette;
  final String title;
  final String summary;
  final int totalMoments;
  final bool canRetry;
  final bool canRewrite;
  final String? failureNote;
  final VoidCallback? onRetry;
  final VoidCallback? onRewrite;
  final VoidCallback? onRegenerate;

  @override
  Widget build(BuildContext context) {
    return IslandGlassCard(
      palette: palette,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: palette.accent,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            summary,
            style: TextStyle(
              fontSize: 14,
              height: 1.55,
              fontWeight: FontWeight.w600,
              color: palette.primary,
            ),
          ),
          if (totalMoments > 0) ...[
            const SizedBox(height: 6),
            Text(
              '从你写下的 $totalMoments 条日常里收来的',
              style: TextStyle(
                fontSize: 12,
                color: palette.primary.withValues(alpha: 0.5),
              ),
            ),
          ],
          if (failureNote != null) ...[
            const SizedBox(height: 6),
            Text(
              failureNote!,
              style: TextStyle(
                fontSize: 12,
                height: 1.4,
                color: palette.primary.withValues(alpha: 0.55),
              ),
            ),
          ] else if (canRetry) ...[
            const SizedBox(height: 4),
            Text(
              '这次有点慢，上面先放着整理好的一段。想再试一次也可以。',
              style: TextStyle(
                fontSize: 12,
                height: 1.4,
                color: palette.primary.withValues(alpha: 0.55),
              ),
            ),
          ],
          if ((failureNote != null || canRetry) && onRetry != null)
            _SummaryTextButton(
              palette: palette,
              label: '再试一次',
              onPressed: onRetry!,
            ),
          if (canRewrite && onRewrite != null)
            _SummaryTextButton(
              palette: palette,
              label: '日记又多了，可以重写',
              onPressed: onRewrite!,
            ),
          if (onRegenerate != null) ...[
            const SizedBox(height: 10),
            FilledButton(
              onPressed: onRegenerate,
              style: FilledButton.styleFrom(
                backgroundColor: palette.accent,
                foregroundColor: Colors.white,
                visualDensity: VisualDensity.compact,
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                ),
              ),
              child: const Text('重新进行心情总结'),
            ),
          ],
        ],
      ),
    );
  }
}

class _ProgressCard extends StatelessWidget {
  const _ProgressCard({
    required this.palette,
    required this.unlock,
  });

  final MoodPalette palette;
  final SummaryUnlockView unlock;

  @override
  Widget build(BuildContext context) {
    return AnimatedSize(
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: IslandGlassCard(
        palette: palette,
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              unlock.cardTitle,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: palette.accent,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              unlock.waitingMessage,
              style: TextStyle(
                fontSize: 13,
                height: 1.5,
                color: palette.primary.withValues(alpha: 0.78),
              ),
            ),
            const SizedBox(height: 14),
            _SoftMeter(
              palette: palette,
              label: '写下的日子',
              current: unlock.diaryDaysShown,
              goal: unlock.diaryDayGoal,
            ),
            if (unlock.activeMonthGoal > 0) ...[
              const SizedBox(height: 12),
              _SoftMeter(
                palette: palette,
                label: '记过日记的月份',
                current: unlock.activeMonthsShown,
                goal: unlock.activeMonthGoal,
                thickness: 6,
              ),
            ],
            const SizedBox(height: 10),
            Text(
              unlock.companionNote,
              style: TextStyle(
                fontSize: 12,
                height: 1.4,
                color: palette.primary.withValues(alpha: 0.55),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SoftMeter extends StatelessWidget {
  const _SoftMeter({
    required this.palette,
    required this.label,
    required this.current,
    required this.goal,
    this.thickness = 8,
  });

  final MoodPalette palette;
  final String label;
  final int current;
  final int goal;
  final double thickness;

  @override
  Widget build(BuildContext context) {
    final safeGoal = goal <= 0 ? 1 : goal;
    final ratio = (current / safeGoal).clamp(0.0, 1.0);
    return Semantics(
      label: '$label $current / $goal',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: palette.primary.withValues(alpha: 0.72),
                  ),
                ),
              ),
              Text(
                '$current / $goal',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: palette.accent,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: ratio),
            duration: const Duration(milliseconds: 700),
            curve: Curves.easeOutCubic,
            builder: (context, value, _) {
              return LayoutBuilder(
                builder: (context, constraints) {
                  final width = constraints.maxWidth * value.clamp(0.0, 1.0);
                  return Stack(
                    children: [
                      Container(
                        height: thickness,
                        decoration: BoxDecoration(
                          color:
                              palette.primaryContainer.withValues(alpha: 0.75),
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                      Container(
                        width: width,
                        height: thickness,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(999),
                          gradient: LinearGradient(
                            colors: [
                              palette.accent.withValues(alpha: 0.78),
                              palette.primary,
                            ],
                          ),
                        ),
                      ),
                    ],
                  );
                },
              );
            },
          ),
        ],
      ),
    );
  }
}

class _GenerateSummaryCard extends StatelessWidget {
  const _GenerateSummaryCard({
    required this.palette,
    required this.message,
    required this.buttonLabel,
    this.onGenerate,
  });

  final MoodPalette palette;
  final String message;
  final String buttonLabel;
  final VoidCallback? onGenerate;

  @override
  Widget build(BuildContext context) {
    return IslandGlassCard(
      palette: palette,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            message,
            style: TextStyle(
              fontSize: 13,
              height: 1.5,
              color: palette.primary.withValues(alpha: 0.75),
            ),
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: onGenerate,
            style: FilledButton.styleFrom(
              backgroundColor: palette.accent,
              foregroundColor: Colors.white,
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
              ),
            ),
            child: Text(buttonLabel),
          ),
        ],
      ),
    );
  }
}

class _SummaryTextButton extends StatelessWidget {
  const _SummaryTextButton({
    required this.palette,
    required this.label,
    required this.onPressed,
  });

  final MoodPalette palette;
  final String label;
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
        child: Text(label),
      ),
    );
  }
}

class _LoadingCard extends StatelessWidget {
  const _LoadingCard({
    required this.palette,
    required this.period,
    required this.companion,
    required this.lines,
  });

  final MoodPalette palette;
  final MoodStatusPeriod period;
  final UserCompanion companion;
  final List<String> lines;

  @override
  Widget build(BuildContext context) {
    return IslandGlassCard(
      palette: palette,
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
      child: period == MoodStatusPeriod.month || period == MoodStatusPeriod.year
          ? _DiaryWritingLoading(
              palette: palette,
              companion: companion,
              lines: lines,
              periodLabel: period.label,
            )
          : CompanionLoadingView(
              palette: palette,
              companion: companion,
              size: 92,
              loopMotion: false,
              message:
                  '${CompanionRoles.nameFor(companion.resolvedRoleId)}正在观察你最近发生了什么~',
            ),
    );
  }
}

class _DiaryWritingLoading extends StatefulWidget {
  const _DiaryWritingLoading({
    required this.palette,
    required this.companion,
    required this.lines,
    required this.periodLabel,
  });

  final MoodPalette palette;
  final UserCompanion companion;
  final List<String> lines;
  final String periodLabel;

  @override
  State<_DiaryWritingLoading> createState() => _DiaryWritingLoadingState();
}

class _DiaryWritingLoadingState extends State<_DiaryWritingLoading>
    with SingleTickerProviderStateMixin {
  late final AnimationController _scroll = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 9000),
  )..repeat();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final name = CompanionRoles.nameFor(widget.companion.resolvedRoleId);
    final lines = widget.lines.isEmpty
        ? ['翻开${widget.periodLabel}的日常…', '一页一页看你写下的事…']
        : widget.lines;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        CompanionLoadingView(
          palette: widget.palette,
          companion: widget.companion,
          size: 92,
          loopMotion: false,
          message: '$name正在翻看${widget.periodLabel}的日常~',
        ),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: ColoredBox(
            color: widget.palette.primary.withValues(alpha: 0.05),
            child: SizedBox(
              height: 72,
              child: AnimatedBuilder(
                animation: _scroll,
                builder: (context, _) {
                  final travel = lines.length * 28.0;
                  final offset = _scroll.value * travel;
                  return Stack(
                    children: [
                      for (var copy = 0; copy < 2; copy++)
                        Positioned(
                          left: 12,
                          right: 12,
                          top: copy * travel - offset,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              for (final line in lines)
                                Padding(
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 4),
                                  child: Text(
                                    line,
                                    textAlign: TextAlign.center,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 13,
                                      height: 1.3,
                                      color: widget.palette.primary
                                          .withValues(alpha: 0.72),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ],
    );
  }
}
