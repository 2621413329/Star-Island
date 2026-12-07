import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stday/core/models/user_companion.dart';
import 'package:stday/core/theme/mood_theme.dart';
import 'package:stday/core/utils/mood_period.dart';
import 'package:stday/core/utils/summary_letter_progress.dart';
import 'package:stday/data/models/mood_report_models.dart';
import 'package:stday/design_system/island_decorations.dart';
import 'package:stday/design_system/user_companion_view.dart';
import 'package:stday/features/status/widgets/mood_summary_section.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final period in [MoodStatusPeriod.today, MoodStatusPeriod.week]) {
    testWidgets('${period.label}心情总结下方可以重新总结', (tester) async {
      var taps = 0;
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: MoodSummarySection(
                palette: defaultPalette,
                period: period,
                companion: const UserCompanion(),
                unlock: _unlock(period),
                summaryAsync: AsyncValue.data(
                  MoodPeriodSummaryModel(
                    period: period.apiValue,
                    summary: '今天的事被轻轻收好了。',
                    aiGenerated: true,
                    totalMoments: 2,
                    moodCounts: const {},
                  ),
                ),
                requested: true,
                onRegenerate: () => taps++,
              ),
            ),
          ),
        ),
      );

      expect(find.text('重新进行心情总结'), findsOneWidget);
      await tester.tap(find.text('重新进行心情总结'));
      expect(taps, 1);
    });
  }

  testWidgets('本月心情总结不出现重新总结按钮', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: MoodSummarySection(
              palette: defaultPalette,
              period: MoodStatusPeriod.month,
              companion: const UserCompanion(),
              unlock: _unlock(MoodStatusPeriod.month),
              summaryAsync: AsyncValue.data(
                MoodPeriodSummaryModel(
                  period: MoodStatusPeriod.month.apiValue,
                  summary: '这个月的信已经写好。',
                  aiGenerated: true,
                  totalMoments: 8,
                  moodCounts: const {},
                ),
              ),
              requested: true,
              onRegenerate: () {},
            ),
          ),
        ),
      ),
    );

    expect(find.text('重新进行心情总结'), findsNothing);
  });

  for (final period in [
    MoodStatusPeriod.week,
    MoodStatusPeriod.month,
    MoodStatusPeriod.year,
  ]) {
    testWidgets('${period.label}心情总结的卡片、小人和文字水平居中', (tester) async {
      const line = '今天去看了湖';
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 360,
                child: MoodSummarySection(
                  palette: defaultPalette,
                  period: period,
                  companion: const UserCompanion(),
                  unlock: _unlock(period),
                  diaryLines: const [line],
                  summaryAsync: AsyncValue<MoodPeriodSummaryModel>.loading(),
                  requested: true,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      final section = tester.getRect(find.byType(MoodSummarySection));
      final card = tester.getRect(find.byType(IslandGlassCard));
      final avatar = tester.getRect(find.byType(UserCompanionView));
      final caption = period == MoodStatusPeriod.week
          ? '小星仔正在观察你最近发生了什么~'
          : '小星仔正在翻看${period.label}的日常~';
      final captionBox = tester.getRect(find.text(caption));

      expect((card.center.dx - section.center.dx).abs(), lessThan(1));
      expect(card.width, closeTo(section.width, 1));
      expect((avatar.center.dx - card.center.dx).abs(), lessThan(1));
      expect((captionBox.center.dx - card.center.dx).abs(), lessThan(1));

      if (period != MoodStatusPeriod.week) {
        final lines = tester.renderObjectList<RenderParagraph>(find.text(line));
        expect(lines, isNotEmpty);
        for (final paragraph in lines) {
          expect(paragraph.textAlign, TextAlign.center);
        }
      }
    });
  }
}

SummaryUnlockView _unlock(MoodStatusPeriod period) {
  return SummaryUnlockView(
    period: period,
    usesProgress: period != MoodStatusPeriod.week,
    unlocked: true,
    lateYear: false,
    diaryDays: 0,
    diaryDayGoal: 0,
    activeMonths: 0,
    activeMonthGoal: 0,
    waitingMessage: '',
    readyMessage: '',
    inviteMessage: '',
    generateLabel: '',
    cardTitle: '',
    companionNote: '',
    companionName: '小星仔',
  );
}
