import 'package:flutter/material.dart';

import '../constants/emotion_catalog.dart';
import '../../data/models/growth_tag_models.dart';
import '../../data/models/profile_models.dart';
import '../../data/models/story_island_models.dart';

/// 日常一级分类（优先 AI 字段，兼容旧 event_tags）。
String? momentPrimaryCategory(DailyMomentModel moment) {
  final primary = moment.primaryTag?.trim();
  if (primary != null && primary.isNotEmpty) return primary;
  if (moment.eventTags.isEmpty) return null;
  return moment.eventTags.first;
}

List<String> momentSecondaryTags(DailyMomentModel moment) {
  if (moment.secondaryTags.isNotEmpty) return moment.secondaryTags;
  if (moment.eventTags.length <= 1) return const [];
  return moment.eventTags.sublist(1);
}

/// 日常全部标签文案（一级 + 二级），兼容旧 event_tags。
List<String> momentAllTagLabels(DailyMomentModel moment) {
  final primary = momentPrimaryCategory(moment);
  final secondary = momentSecondaryTags(moment);
  if (primary == null) return secondary;
  return [primary, ...secondary];
}

bool momentHasGrowthTags(DailyMomentModel moment) {
  return momentPrimaryCategory(moment) != null ||
      momentSecondaryTags(moment).isNotEmpty;
}

List<String> momentGrowthPoints(DailyMomentModel moment) {
  if (moment.growthPoints.isNotEmpty) return moment.growthPoints;
  final fromPayload = moment.visualPayload['growth_points'];
  if (fromPayload is List) {
    return fromPayload.map((e) => '$e').where((e) => e.isNotEmpty).toList();
  }
  return const [];
}

/// 日常存放的具体岛屿展示名，例如「高考岛」。
/// 已保存的岛屿编号优先于缓存里的旧名字，避免改岛后详情仍显示上一座岛。
String storyIslandDisplayLabel(
  DailyMomentModel moment, {
  Iterable<StoryIslandCategoryModel> groups = const [],
}) {
  final islandId = moment.storyIslandId ??
      moment.visualPayload['story_island_id'] as String?;
  if (islandId != null && islandId.isNotEmpty) {
    for (final group in groups) {
      for (final island in group.islands) {
        if (island.id == islandId) {
          return formatStoryIslandName(island.name);
        }
      }
    }
  }
  return formatStoryIslandName(
    moment.visualPayload['story_island_name'] as String?,
  );
}

String formatStoryIslandName(String? name) {
  final trimmed = name?.trim() ?? '';
  if (trimmed.isEmpty) return '未选择';
  if (trimmed.endsWith('岛')) return trimmed;
  return '$trimmed岛';
}

/// 把一条日常标成刚选中的岛，详情和列表不用等下一次整页刷新。
DailyMomentModel momentAssignedToIsland(
  DailyMomentModel moment, {
  required String islandId,
  required String islandName,
  String? categoryId,
}) {
  final visual = Map<String, dynamic>.from(moment.visualPayload);
  visual['story_island_id'] = islandId;
  visual['story_island_name'] = islandName;
  if (categoryId != null && categoryId.isNotEmpty) {
    visual['story_island_category_id'] = categoryId;
  }
  return moment.copyWith(
    storyIslandId: islandId,
    visualPayload: visual,
  );
}

String momentDisplayTitle(DailyMomentModel moment) {
  return momentPrimaryCategory(moment) ?? '成长记录';
}

/// 日常正文：文字备注或语音转写。
String momentStoryNote(DailyMomentModel moment) {
  final note = moment.note?.trim();
  if (note != null && note.isNotEmpty) return note;
  final speech = moment.speechText?.trim();
  if (speech != null && speech.isNotEmpty) return speech;
  return '';
}

/// 卡片/详情展示用的心情文案：优先保留 AI 原文，否则用映射后的标准感受名。
String momentMoodDisplayLabel(DailyMomentModel moment) {
  final ai = momentAiEmotionLabel(moment);
  if (ai != null && ai.isNotEmpty) return ai;
  return effectiveEmotionForMoment(moment).label;
}

String? momentAiEmotionLabel(DailyMomentModel moment) {
  final ai = moment.aiEmotion?.trim();
  if (ai != null && ai.isNotEmpty) return ai;
  final fromPayload = moment.visualPayload['ai_emotion'];
  if (fromPayload is String && fromPayload.trim().isNotEmpty) {
    return fromPayload.trim();
  }
  return null;
}

bool momentMatchesCategory(DailyMomentModel moment, String? categoryLabel) {
  if (categoryLabel == null) return true;
  return momentPrimaryCategory(moment) == categoryLabel;
}

GrowthTagCategoryModel? findCategoryByLabel(
  List<GrowthTagCategoryModel> categories,
  String? label,
) {
  if (label == null) return null;
  for (final category in categories) {
    if (category.label == label) return category;
  }
  return null;
}

GrowthTagCategoryModel? findCategoryById(
  List<GrowthTagCategoryModel> categories,
  String id,
) {
  for (final category in categories) {
    if (category.id == id) return category;
  }
  return null;
}

/// 编辑页「心情感受」中不展示的标签。
const excludedMoodFeelingLabels = {'自我觉察', '身体关怀'};

/// 标签库「情绪」分类下的二级标签，供 AI 感受编辑使用。
List<String> emotionLabelsFromCatalog(List<GrowthTagCategoryModel> catalog) {
  final emotionCategory = findCategoryById(catalog, 'emotion') ??
      findCategoryByLabel(catalog, '情绪');
  if (emotionCategory == null || !emotionCategory.isActive) {
    return const [];
  }
  return emotionCategory.tags
      .where((tag) => tag.isActive)
      .map((tag) => tag.label)
      .toList();
}

/// 「心情感受」可选标签（排除自我觉察、身体关怀）。
List<String> moodFeelingLabelsFromCatalog(
  List<GrowthTagCategoryModel> catalog,
) {
  return emotionLabelsFromCatalog(catalog)
      .where((label) => !excludedMoodFeelingLabels.contains(label))
      .toList();
}

Color parseHexColor(String hex, {Color fallback = const Color(0xFF78909C)}) {
  var value = hex.replaceAll('#', '').trim();
  if (value.length == 6) value = 'FF$value';
  if (value.length != 8) return fallback;
  final parsed = int.tryParse(value, radix: 16);
  if (parsed == null) return fallback;
  return Color(parsed);
}

IconData growthTagIcon(String iconName) {
  return switch (iconName) {
    'briefcase' => Icons.work_outline_rounded,
    'book' => Icons.menu_book_outlined,
    'fitness_center' => Icons.fitness_center_outlined,
    'groups' => Icons.groups_outlined,
    'home' => Icons.home_outlined,
    'palette' => Icons.palette_outlined,
    'account_balance_wallet' => Icons.account_balance_wallet_outlined,
    'emoji_events' => Icons.emoji_events_outlined,
    'sentiment_satisfied' => Icons.sentiment_satisfied_alt_outlined,
    'lightbulb' => Icons.lightbulb_outline_rounded,
    'celebration' => Icons.celebration_outlined,
    _ => Icons.label_outline_rounded,
  };
}
