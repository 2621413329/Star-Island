import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// 已经写成的月信 / 年信。留在本机，避免每次打开都重新生成。
class SavedSummaryLetter {
  const SavedSummaryLetter({
    required this.userId,
    required this.period,
    required this.scopeKey,
    required this.summary,
    required this.aiGenerated,
    required this.canRetry,
    required this.totalMoments,
    required this.diaryDaysAtWrite,
    required this.activeMonthsAtWrite,
  });

  final String userId;
  final String period;
  final String scopeKey;
  final String summary;
  final bool aiGenerated;
  final bool canRetry;
  final int totalMoments;
  final int diaryDaysAtWrite;
  final int activeMonthsAtWrite;

  String get slot => '$userId|$period|$scopeKey';

  Map<String, dynamic> toJson() => {
        'user_id': userId,
        'period': period,
        'scope_key': scopeKey,
        'summary': summary,
        'ai_generated': aiGenerated,
        'can_retry': canRetry,
        'total_moments': totalMoments,
        'diary_days_at_write': diaryDaysAtWrite,
        'active_months_at_write': activeMonthsAtWrite,
      };

  factory SavedSummaryLetter.fromJson(Map<String, dynamic> json) {
    return SavedSummaryLetter(
      userId: '${json['user_id'] ?? ''}',
      period: '${json['period'] ?? ''}',
      scopeKey: '${json['scope_key'] ?? ''}',
      summary: '${json['summary'] ?? ''}'.trim(),
      aiGenerated: json['ai_generated'] == true,
      canRetry: json['can_retry'] == true,
      totalMoments: (json['total_moments'] as num?)?.toInt() ?? 0,
      diaryDaysAtWrite: (json['diary_days_at_write'] as num?)?.toInt() ?? 0,
      activeMonthsAtWrite:
          (json['active_months_at_write'] as num?)?.toInt() ?? 0,
    );
  }
}

class SummaryLetterStore {
  static const storageKey = 'summary_letters_v1';

  static Future<Map<String, SavedSummaryLetter>> loadAll() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(storageKey);
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return {};
      final out = <String, SavedSummaryLetter>{};
      for (final value in decoded.values) {
        if (value is! Map) continue;
        final letter = SavedSummaryLetter.fromJson(
          Map<String, dynamic>.from(value),
        );
        if (letter.userId.isEmpty || letter.summary.isEmpty) continue;
        out[letter.slot] = letter;
      }
      return out;
    } catch (_) {
      return {};
    }
  }

  static Future<void> saveAll(Map<String, SavedSummaryLetter> letters) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      storageKey,
      jsonEncode({
        for (final letter in letters.values) letter.slot: letter.toJson(),
      }),
    );
  }
}
