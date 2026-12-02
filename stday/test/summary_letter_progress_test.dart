import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stday/core/storage/summary_letter_store.dart';
import 'package:stday/core/utils/mood_period.dart';
import 'package:stday/core/utils/summary_letter_progress.dart';

void main() {
  final now = DateTime(2026, 11, 30);

  SummaryUnlockView monthOf(List<DateTime> dates, {String name = '小星仔'}) {
    return evaluateSummaryUnlock(
      period: MoodStatusPeriod.month,
      momentDates: dates,
      now: now,
      companionName: name,
    );
  }

  SummaryUnlockView yearOf(
    List<DateTime> dates, {
    DateTime? registeredAt,
    String name = '小星仔',
  }) {
    return evaluateSummaryUnlock(
      period: MoodStatusPeriod.year,
      momentDates: dates,
      now: now,
      registeredAt: registeredAt,
      companionName: name,
    );
  }

  List<DateTime> daysInMonth(int count, {int month = 11}) {
    return [
      for (var day = 1; day <= count; day++) DateTime(2026, month, day),
    ];
  }

  test('同一天写很多条只算 1 天', () {
    final view = monthOf([
      DateTime(2026, 11, 2, 8),
      DateTime(2026, 11, 2, 21),
      DateTime(2026, 10, 31),
    ]);
    expect(view.diaryDays, 1);
    expect(view.unlocked, isFalse);
    expect(view.waitingMessage, contains('再写 6 天'));
    expect(view.waitingMessage, contains('小星仔'));
  });

  test('本月满 7 天才解锁，进度按已写天数封顶', () {
    final almost = monthOf(daysInMonth(4), name: '小光宝');
    expect(almost.diaryDaysShown, 4);
    expect(almost.diaryDayGoal, 7);
    expect(almost.unlocked, isFalse);
    expect(almost.waitingMessage, '本月再写 3 天，小光宝就能把这个月收成一封信。');
    expect(almost.companionNote, '不用赶，我在这儿等你。');

    final ready = monthOf(daysInMonth(9));
    expect(ready.unlocked, isTrue);
    expect(ready.diaryDaysShown, 7);
    expect(ready.readyMessage, contains('够写成一封信了'));
    expect(ready.generateLabel, '把这个月写成一封信');
  });

  test('本月一封信写完后，要再多 3 个日记日才能重写', () {
    expect(
      summaryLetterCanRewrite(
          period: 'month', diaryDays: 9, diaryDaysAtWrite: 7),
      isFalse,
    );
    expect(
      summaryLetterCanRewrite(
          period: 'month', diaryDays: 10, diaryDaysAtWrite: 7),
      isTrue,
    );
  });

  test('本年要 24 天并且跨 4 个月', () {
    final dates = [
      ...daysInMonth(10, month: 3),
      ...daysInMonth(8, month: 6),
      ...daysInMonth(6, month: 11),
    ];
    final view = yearOf(dates, name: '小愿');
    expect(view.diaryDays, 24);
    expect(view.activeMonths, 3);
    expect(view.unlocked, isFalse);
    expect(view.activeMonthGoal, 4);
    expect(view.waitingMessage, contains('再有 1 个月记下一笔'));
    expect(view.waitingMessage, contains('小愿'));
    expect(view.companionNote, contains('愿望'));
  });

  test('本年只差天数时不提月份', () {
    final dates = [
      ...daysInMonth(5, month: 1),
      ...daysInMonth(5, month: 4),
      ...daysInMonth(5, month: 8),
      ...daysInMonth(3, month: 11),
    ];
    final view = yearOf(dates);
    expect(view.diaryDays, 18);
    expect(view.activeMonths, 4);
    expect(view.unlocked, isFalse);
    expect(view.waitingMessage, contains('再写 6 天'));
    expect(view.waitingMessage, contains('月份也够了'));
    expect(view.waitingMessage.contains('再有'), isFalse);
  });

  test('本年两样都差时一起说', () {
    final view = yearOf([
      ...daysInMonth(10, month: 2),
      ...daysInMonth(8, month: 5),
    ]);
    expect(view.waitingMessage, contains('已写下 18 天'));
    expect(view.waitingMessage, contains('分布在 2 个月'));
    expect(view.waitingMessage, contains('再写 6 天'));
    expect(view.waitingMessage, contains('再有 2 个月'));
  });

  test('10 月及以后才注册，本年只看 12 天', () {
    final dates = daysInMonth(12);
    final late = yearOf(dates, registeredAt: DateTime(2026, 10, 1));
    expect(late.lateYear, isTrue);
    expect(late.activeMonthGoal, 0);
    expect(late.unlocked, isTrue);
    expect(late.waitingMessage, isNot(contains('个月')));

    final september = yearOf(
      dates,
      registeredAt: DateTime(2026, 9, 30),
    );
    expect(september.lateYear, isFalse);
    expect(september.unlocked, isFalse);
    expect(september.activeMonthGoal, 4);

    final lastYear = yearOf(
      dates,
      registeredAt: DateTime(2025, 11, 2),
    );
    expect(lastYear.lateYear, isFalse);
    expect(lastYear.diaryDayGoal, 24);
  });

  test('年信写完后，有新的日记日才能重写', () {
    expect(
      summaryLetterCanRewrite(
          period: 'year', diaryDays: 24, diaryDaysAtWrite: 24),
      isFalse,
    );
    expect(
      summaryLetterCanRewrite(
          period: 'year', diaryDays: 25, diaryDaysAtWrite: 24),
      isTrue,
    );
  });

  test('今天和本周不设进度门槛', () {
    final today = evaluateSummaryUnlock(
      period: MoodStatusPeriod.today,
      momentDates: const [],
      now: now,
      companionName: '小梦',
    );
    expect(today.usesProgress, isFalse);
    expect(today.unlocked, isTrue);
    expect(today.generateLabel, '写成今天的一段话');
    expect(today.inviteMessage, contains('小梦'));
    expect(today.companionNote, contains('留在这里'));
  });

  test('月信按月份分开保存', () async {
    SharedPreferences.setMockInitialValues({});
    const letter = SavedSummaryLetter(
      userId: 'u1',
      period: 'month',
      scopeKey: '2026-11',
      summary: '这个月你把搬家写完了。',
      aiGenerated: true,
      canRetry: false,
      totalMoments: 8,
      diaryDaysAtWrite: 7,
      activeMonthsAtWrite: 1,
    );
    await SummaryLetterStore.saveAll({letter.slot: letter});
    final loaded = await SummaryLetterStore.loadAll();
    expect(loaded[letter.slot]?.summary, letter.summary);
    expect(loaded[letter.slot]?.diaryDaysAtWrite, 7);
    expect(
      summaryLetterScopeKey(MoodStatusPeriod.month, now),
      '2026-11',
    );
  });
}
