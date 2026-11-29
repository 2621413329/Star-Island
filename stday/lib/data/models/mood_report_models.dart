String _briefText(String text, [int maxLen = 30]) {
  final cleaned = text.replaceAll(RegExp(r'\s+'), '');
  if (cleaned.length <= maxLen) return cleaned;
  return cleaned.substring(0, maxLen);
}

class MoodPeriodSummaryModel {
  MoodPeriodSummaryModel({
    required this.period,
    required this.summary,
    required this.aiGenerated,
    required this.totalMoments,
    required this.moodCounts,
    this.canRetry = false,
    this.categoryFilter,
    this.dominantMood,
  });

  final String period;
  final String? categoryFilter;
  final String summary;
  final bool aiGenerated;
  final bool canRetry;
  final int totalMoments;
  final Map<String, int> moodCounts;
  final String? dominantMood;

  factory MoodPeriodSummaryModel.fromJson(Map<String, dynamic> json) {
    return MoodPeriodSummaryModel(
      period: json['period'] as String? ?? 'today',
      categoryFilter: json['category_filter'] as String?,
      summary: (json['summary'] as String? ?? '').trim(),
      aiGenerated: json['ai_generated'] as bool? ?? false,
      canRetry: json['can_retry'] as bool? ?? false,
      totalMoments: json['total_moments'] as int? ?? 0,
      moodCounts: (json['mood_counts'] as Map<String, dynamic>? ?? {})
          .map((k, v) => MapEntry(k, (v as num).toInt())),
      dominantMood: json['dominant_mood'] as String?,
    );
  }
}

class DailyMoodReportModel {
  DailyMoodReportModel({
    required this.reportDate,
    required this.moodCounts,
    required this.radarScores,
    required this.momentCount,
    required this.insightSummary,
    required this.warmSuggestion,
    required this.concernLabel,
    required this.aiGenerated,
    required this.analysisSource,
    required this.uploadedAt,
    this.weeklyHint = '',
    this.weeklyTrendLabel = '',
    this.categoryFilter,
  });

  final String reportDate;
  final String? categoryFilter;
  final Map<String, int> moodCounts;
  final Map<String, double> radarScores;
  final int momentCount;
  final String insightSummary;
  final String warmSuggestion;
  final String concernLabel;
  final bool aiGenerated;
  final String analysisSource;
  final String uploadedAt;
  final String weeklyHint;
  final String weeklyTrendLabel;

  factory DailyMoodReportModel.fromJson(Map<String, dynamic> json) {
    return DailyMoodReportModel(
      reportDate: json['report_date'] as String? ?? '',
      categoryFilter: json['category_filter'] as String?,
      moodCounts: (json['mood_counts'] as Map<String, dynamic>? ?? {})
          .map((k, v) => MapEntry(k, (v as num).toInt())),
      radarScores: (json['radar_scores'] as Map<String, dynamic>? ?? {})
          .map((k, v) => MapEntry(k, (v as num).toDouble())),
      momentCount: json['moment_count'] as int? ?? 0,
      insightSummary: (json['insight_summary'] as String? ?? '').trim(),
      warmSuggestion: (json['warm_suggestion'] as String? ?? '').trim(),
      concernLabel: json['concern_label'] as String? ?? '状态平稳',
      aiGenerated: json['ai_generated'] as bool? ?? false,
      analysisSource: json['analysis_source'] as String? ?? 'unknown',
      uploadedAt: json['uploaded_at'] as String? ?? '',
      weeklyHint: (json['weekly_hint'] as String? ?? '').trim(),
      weeklyTrendLabel: json['weekly_trend_label'] as String? ?? '',
    );
  }
}
