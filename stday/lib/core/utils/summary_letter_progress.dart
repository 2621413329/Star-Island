import 'mood_period.dart';

/// 本月要有这么多个不同的日子写过日记，才能收成一封信。
const monthDiaryDayGoal = 7;

/// 月信写完之后，又新写这么多天，才允许重写。
const monthRewriteExtraDays = 3;

/// 普通年度：日记日。
const yearDiaryDayGoal = 24;

/// 普通年度：这些日子要落在几个不同的月份里。
const yearActiveMonthGoal = 4;

/// 今年 10 月及以后才开始用的人，走不满 4 个月，只看日记日。
const yearLateDiaryDayGoal = 12;

class SummaryUnlockView {
  const SummaryUnlockView({
    required this.period,
    required this.usesProgress,
    required this.unlocked,
    required this.lateYear,
    required this.diaryDays,
    required this.diaryDayGoal,
    required this.activeMonths,
    required this.activeMonthGoal,
    required this.waitingMessage,
    required this.readyMessage,
    required this.inviteMessage,
    required this.generateLabel,
    required this.cardTitle,
    required this.companionNote,
    required this.companionName,
  });

  final MoodStatusPeriod period;
  final bool usesProgress;
  final bool unlocked;
  final bool lateYear;
  final int diaryDays;
  final int diaryDayGoal;
  final int activeMonths;
  final int activeMonthGoal;
  final String waitingMessage;
  final String readyMessage;
  final String inviteMessage;
  final String generateLabel;
  final String cardTitle;
  final String companionNote;
  final String companionName;

  int get diaryDaysShown {
    if (diaryDayGoal <= 0 || diaryDays < diaryDayGoal) return diaryDays;
    return diaryDayGoal;
  }

  int get activeMonthsShown {
    if (activeMonthGoal <= 0 || activeMonths < activeMonthGoal) {
      return activeMonths;
    }
    return activeMonthGoal;
  }
}

/// 今年 10 月及以后注册，年度不再要求跨 4 个月。
bool summaryYearLateStart(DateTime? registeredAt, DateTime now) {
  if (registeredAt == null) return false;
  final local = registeredAt.toLocal();
  return local.year == now.year && local.month > 9;
}

String summaryLetterScopeKey(MoodStatusPeriod period, DateTime now) {
  final local = DateTime(now.year, now.month, now.day);
  switch (period) {
    case MoodStatusPeriod.month:
      return '${local.year}-${local.month.toString().padLeft(2, '0')}';
    case MoodStatusPeriod.year:
      return '${local.year}';
    case MoodStatusPeriod.week:
      final start = period.periodStart(local);
      return '${start.year}-${start.month.toString().padLeft(2, '0')}-${start.day.toString().padLeft(2, '0')}';
    case MoodStatusPeriod.today:
      return '${local.year}-${local.month.toString().padLeft(2, '0')}-${local.day.toString().padLeft(2, '0')}';
  }
}

String summaryLetterSlot(String userId, String period, String scopeKey) =>
    '$userId|$period|$scopeKey';

bool summaryLetterCanRewrite({
  required String period,
  required int diaryDays,
  required int diaryDaysAtWrite,
}) {
  if (period == 'month') {
    return diaryDays >= diaryDaysAtWrite + monthRewriteExtraDays;
  }
  if (period == 'year') {
    return diaryDays > diaryDaysAtWrite;
  }
  return false;
}

SummaryUnlockView evaluateSummaryUnlock({
  required MoodStatusPeriod period,
  required Iterable<DateTime> momentDates,
  required DateTime now,
  DateTime? registeredAt,
  required String companionName,
}) {
  final anchor = DateTime(now.year, now.month, now.day);
  final start = period.periodStart(anchor);
  final counted = _countDiaryDays(momentDates, start: start, end: anchor);
  final lateYear = period == MoodStatusPeriod.year &&
      summaryYearLateStart(registeredAt, anchor);
  final usesProgress =
      period == MoodStatusPeriod.month || period == MoodStatusPeriod.year;
  final dayGoal = switch (period) {
    MoodStatusPeriod.month => monthDiaryDayGoal,
    MoodStatusPeriod.year => lateYear ? yearLateDiaryDayGoal : yearDiaryDayGoal,
    _ => 0,
  };
  final monthGoal =
      period == MoodStatusPeriod.year && !lateYear ? yearActiveMonthGoal : 0;
  final daysOk = dayGoal <= 0 || counted.days >= dayGoal;
  final monthsOk = monthGoal <= 0 || counted.months >= monthGoal;
  final name = companionName.trim().isEmpty ? '小星仔' : companionName.trim();

  return SummaryUnlockView(
    period: period,
    usesProgress: usesProgress,
    unlocked: !usesProgress || (daysOk && monthsOk),
    lateYear: lateYear,
    diaryDays: counted.days,
    diaryDayGoal: dayGoal,
    activeMonths: counted.months,
    activeMonthGoal: monthGoal,
    waitingMessage: _waitingMessage(
      period: period,
      name: name,
      days: counted.days,
      dayGoal: dayGoal,
      months: counted.months,
      monthGoal: monthGoal,
    ),
    readyMessage: _readyMessage(period, name),
    inviteMessage: _inviteMessage(period, name),
    generateLabel: _generateLabel(period),
    cardTitle: _cardTitle(period),
    companionNote: _companionNote(name),
    companionName: name,
  );
}

({int days, int months}) _countDiaryDays(
  Iterable<DateTime> momentDates, {
  required DateTime start,
  required DateTime end,
}) {
  final days = <DateTime>{};
  for (final raw in momentDates) {
    final local = raw.toLocal();
    final day = DateTime(local.year, local.month, local.day);
    if (day.isBefore(start) || day.isAfter(end)) continue;
    days.add(day);
  }
  final months = days.map((day) => day.year * 12 + day.month).toSet();
  return (days: days.length, months: months.length);
}

String _waitingMessage({
  required MoodStatusPeriod period,
  required String name,
  required int days,
  required int dayGoal,
  required int months,
  required int monthGoal,
}) {
  if (period == MoodStatusPeriod.month) {
    final left = dayGoal - days < 0 ? 0 : dayGoal - days;
    if (days <= 0) {
      return '这个月还是空白的。再写 $left 天，$name就能把这个月收成一封信。';
    }
    return '本月再写 $left 天，$name就能把这个月收成一封信。';
  }
  if (period != MoodStatusPeriod.year) return '';
  final dayLeft = dayGoal - days < 0 ? 0 : dayGoal - days;
  final monthLeft = monthGoal - months < 0 ? 0 : monthGoal - months;
  if (monthGoal <= 0) {
    if (days <= 0) {
      return '今年还是空白的。写下 $dayGoal 天，$name就能把这一年收成一封信。';
    }
    return '今年已写下 $days 天。再写 $dayLeft 天，$name就能把这一年收成一封信。';
  }
  if (days <= 0) {
    return '今年还是空白的。写下 $dayGoal 天，并让它们落在 $monthGoal 个不同的月份里，$name就能收成一封信。';
  }
  if (dayLeft > 0 && monthLeft > 0) {
    return '今年已写下 $days 天，分布在 $months 个月。再写 $dayLeft 天，并且再有 $monthLeft 个月记下一笔，$name就能把这一年收成一封信。';
  }
  if (dayLeft > 0) {
    return '今年已写下 $days 天，月份也够了。再写 $dayLeft 天，$name就能把这一年收成一封信。';
  }
  return '今年写下的日子已经够了。再有 $monthLeft 个月记下一笔，$name就能把这一年收成一封信。';
}

String _readyMessage(MoodStatusPeriod period, String name) {
  switch (period) {
    case MoodStatusPeriod.month:
      return '够写成一封信了。$name在等你点一下。';
    case MoodStatusPeriod.year:
      return '这一年够写成一封信了。$name在等你点一下。';
    case MoodStatusPeriod.today:
    case MoodStatusPeriod.week:
      return '';
  }
}

String _inviteMessage(MoodStatusPeriod period, String name) {
  switch (period) {
    case MoodStatusPeriod.today:
      return '$name在旁边。想看的话，可以把今天的记录收成一段轻轻的话。';
    case MoodStatusPeriod.week:
      return '$name在旁边。这一周的记录，可以收成一段轻轻的话。';
    case MoodStatusPeriod.month:
    case MoodStatusPeriod.year:
      return _readyMessage(period, name);
  }
}

String _generateLabel(MoodStatusPeriod period) {
  switch (period) {
    case MoodStatusPeriod.today:
      return '写成今天的一段话';
    case MoodStatusPeriod.week:
      return '写成本周的一段话';
    case MoodStatusPeriod.month:
      return '把这个月写成一封信';
    case MoodStatusPeriod.year:
      return '把这一年写成一封信';
  }
}

String _cardTitle(MoodStatusPeriod period) {
  switch (period) {
    case MoodStatusPeriod.today:
      return '今天的一段话';
    case MoodStatusPeriod.week:
      return '这周的一段话';
    case MoodStatusPeriod.month:
      return '这个月的信';
    case MoodStatusPeriod.year:
      return '这一年的信';
  }
}

String _companionNote(String name) {
  switch (name) {
    case '小光宝':
      return '不用赶，我在这儿等你。';
    case '小愿':
      return '这些日子，会让愿望近一点。';
    case '小梦':
      return '没写完的话，也可以先留在这里。';
    case '小星仔':
    default:
      return '你写下的小事，我都收着。';
  }
}
