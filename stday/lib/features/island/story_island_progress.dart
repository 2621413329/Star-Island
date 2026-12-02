import '../../core/constants/story_island_size.dart';
import '../../data/models/story_island_models.dart';

class StoryIslandLevelProgress {
  const StoryIslandLevelProgress({
    required this.progressToNext,
    required this.percentToNext,
    required this.currentBuildingName,
    required this.nextBuildingName,
    required this.remainToNext,
    required this.nextLevel,
    required this.isMaxLevel,
  });

  final double progressToNext;
  final int percentToNext;
  final String? currentBuildingName;
  final String? nextBuildingName;
  final int remainToNext;
  final int? nextLevel;
  final bool isMaxLevel;
}

/// 这一级是否已经达到。写日常只涨成长值，不一定写入 unlocked_at。
bool storyIslandLevelReached(
  StoryIslandModel island,
  StoryIslandProgressLevelModel level,
) {
  if (level.level > 0 && island.currentLevel >= level.level) return true;
  if (level.thresholdDay > 0 && island.growthValue >= level.thresholdDay) {
    return true;
  }
  return level.unlocked;
}

StoryIslandLevelProgress storyIslandLevelProgress(StoryIslandModel island) {
  final plan = island.progressionPlan;
  if (plan.isEmpty) {
    return const StoryIslandLevelProgress(
      progressToNext: 0,
      percentToNext: 0,
      currentBuildingName: null,
      nextBuildingName: null,
      remainToNext: 0,
      nextLevel: null,
      isMaxLevel: true,
    );
  }

  final growth = island.growthValue;
  final currentLevel = island.currentLevel;
  final currentBuilding = currentLevel > 0 && currentLevel <= plan.length
      ? plan[currentLevel - 1].buildingType
      : null;

  StoryIslandProgressLevelModel? nextLocked;
  for (final level in plan) {
    if (!storyIslandLevelReached(island, level)) {
      nextLocked = level;
      break;
    }
  }

  if (nextLocked == null) {
    return StoryIslandLevelProgress(
      progressToNext: 1,
      percentToNext: 100,
      currentBuildingName: currentBuilding ?? plan.last.buildingType,
      nextBuildingName: null,
      remainToNext: 0,
      nextLevel: null,
      isMaxLevel: true,
    );
  }

  final prevThreshold =
      currentLevel <= 0 ? 0 : plan[(currentLevel - 1).clamp(0, plan.length - 1)].thresholdDay;
  final nextThreshold = nextLocked.thresholdDay;
  final span = (nextThreshold - prevThreshold).clamp(1, 999999);
  final progress = ((growth - prevThreshold) / span).clamp(0.0, 1.0);

  return StoryIslandLevelProgress(
    progressToNext: progress,
    percentToNext: (progress * 100).round(),
    currentBuildingName: currentBuilding,
    nextBuildingName: nextLocked.buildingType,
    remainToNext: (nextThreshold - growth).clamp(0, 999999),
    nextLevel: nextLocked.level,
    isMaxLevel: false,
  );
}

String storyIslandNextLevelHint(
  StoryIslandLevelProgress progress, {
  String? sizeKind,
}) {
  if (progress.isMaxLevel) {
    final maxLevel = storyIslandMaxLevelFor(sizeKind ?? 'large');
    return '已达满级 Lv.$maxLevel，成长值可持续累加';
  }
  final nextBuilding = progress.nextBuildingName ?? '下一建筑';
  return '距离 Lv.${progress.nextLevel} $nextBuilding 还需 ${progress.remainToNext} 成长值';
}

/// 短等级文案：未开启 →「待开启」；已开启未达 Lv1 →「Lv.0」。
String storyIslandLevelBadge(StoryIslandModel island) {
  if (!island.isOpened) return '待开启';
  if (island.currentLevel <= 0) return 'Lv.0';
  return 'Lv.${island.currentLevel}';
}

/// HUD / 卡片用等级文案（含建筑名）；开启后未达 Lv1 显示 Lv.0。
String storyIslandLevelLabel(StoryIslandModel island) {
  if (!island.isOpened) return '待开启';
  if (island.currentLevel <= 0) return 'Lv.0';
  final progress = storyIslandLevelProgress(island);
  final building = progress.currentBuildingName;
  if (building == null || building.isEmpty) {
    return 'Lv.${island.currentLevel}';
  }
  return 'Lv.${island.currentLevel} $building';
}

/// 详情顶栏徽章：开启且未达 Lv1 时显示 Lv.0/满级。
String storyIslandHudLevelBadge(StoryIslandModel island) {
  if (!island.isOpened) return '待开启';
  final maxLevel = storyIslandMaxLevelFor(island.sizeKind);
  if (island.currentLevel <= 0) return 'Lv.0/$maxLevel';
  return storyIslandLevelLabel(island);
}
