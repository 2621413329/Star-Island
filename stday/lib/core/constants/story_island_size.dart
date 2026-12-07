import 'dart:math' as math;

/// 每日上限：副岛待办成长 15；日常入驻用户经验 20。
/// 辅岛日常成长按条累计：每记一条 +10，每座辅岛每天最多 50。
const storyIslandDailyTaskGrowthCap = 15;
const userDailyMainTaskXpCap = 15;
const storyIslandDailyMomentGrowthCap = 50;
const userDailyMomentXpCap = 20;
const storyIslandDailyRoutineGrowthCap = storyIslandDailyMomentGrowthCap;
const storyIslandDailyGrowthCap = storyIslandDailyTaskGrowthCap;

/// 单次完成待办：副岛 +5 岛屿成长 / 主岛 +5 用户经验。
const storyIslandTaskGrowthDelta = 5;

/// 单条日常入驻：+10 用户经验。辅岛另给这条日常 +10 岛屿成长，当天最多 50。
const storyIslandMomentGrowthDelta = 10;

/// 辅岛等级预览里的成长说明。主岛升级不走这条规则。
const storyIslandDailyGrowthHint =
    '每记一条日常，这座辅岛增加 10 点成长值。每天最多增加 50 点，达到上限后再记会提示，当天不再继续升级。把日常挪走时，这条加上的成长值会从原岛扣回；若因此降级，拍立得也会一起退回。';

/// 等级曲线第一档仍是 30。辅岛显示最低 Lv1，跨过这一档时数字不变。
const storyIslandGrowthPerLevel = 30;

/// 大岛满级累计成长值（兼容旧引用）。
const storyIslandMaxLevelGrowth = 2700;

const storyIslandSizeDayTargets = <String, int>{
  'small': 10,
  'medium': 30,
  'large': 90,
};

const storyIslandSizeGrowthTargets = <String, int>{
  'small': 300,
  'medium': 900,
  'large': 2700,
};

/// 小岛满级 Lv4，中岛 Lv7，大岛 Lv10。
const storyIslandSizeMaxLevels = <String, int>{
  'small': 4,
  'medium': 7,
  'large': 10,
};

class StoryIslandSizeOption {
  const StoryIslandSizeOption({
    required this.kind,
    required this.title,
    required this.dayHint,
    required this.growthTarget,
    required this.maxLevel,
  });

  final String kind;
  final String title;
  final String dayHint;
  final int growthTarget;
  final int maxLevel;

  String get cardTitle => '$title（$dayHint）';
}

const storyIslandSizeOptions = <StoryIslandSizeOption>[
  StoryIslandSizeOption(
    kind: 'small',
    title: '小岛',
    dayHint: '约10天满级 · 最高 Lv.4',
    growthTarget: 300,
    maxLevel: 4,
  ),
  StoryIslandSizeOption(
    kind: 'medium',
    title: '中岛',
    dayHint: '约30天满级 · 最高 Lv.7',
    growthTarget: 900,
    maxLevel: 7,
  ),
  StoryIslandSizeOption(
    kind: 'large',
    title: '大岛',
    dayHint: '约90天满级 · 最高 Lv.10',
    growthTarget: 2700,
    maxLevel: 10,
  ),
];

StoryIslandSizeOption storyIslandSizeOptionFor(String kind) {
  return storyIslandSizeOptions.firstWhere(
    (option) => option.kind == kind,
    orElse: () => storyIslandSizeOptions.last,
  );
}

int storyIslandGrowthTargetFor(String sizeKind) {
  return storyIslandSizeGrowthTargets[sizeKind] ??
      storyIslandSizeGrowthTargets['large']!;
}

int storyIslandMaxLevelFor(String sizeKind) {
  return storyIslandSizeMaxLevels[sizeKind] ??
      storyIslandSizeMaxLevels['large']!;
}

/// 按尺寸阈值推算辅岛显示等级。没有成长值时也是 Lv1。
int storyIslandLevelForGrowth(String sizeKind, int growthValue) {
  final growth = growthValue < 0 ? 0 : growthValue;
  var level = 0;
  for (final threshold in storyIslandThresholdsFor(sizeKind)) {
    if (growth >= threshold) {
      level += 1;
    } else {
      break;
    }
  }
  final capped = math.min(level, storyIslandMaxLevelFor(sizeKind));
  return capped < 1 ? 1 : capped;
}

/// 与后端一致的累计成长阈值。
List<int> storyIslandThresholdsFor(String sizeKind) {
  final maxLevel = storyIslandMaxLevelFor(sizeKind);
  final target = storyIslandGrowthTargetFor(sizeKind);
  if (maxLevel <= 1) return [target];

  final first = math.min(
    storyIslandGrowthPerLevel,
    math.max(storyIslandTaskGrowthDelta, target ~/ maxLevel),
  );
  final thresholds = <int>[first];
  final remaining = (target - first).clamp(0, target);
  for (var level = 2; level <= maxLevel; level++) {
    final desired =
        first + ((remaining * (level - 1)) / (maxLevel - 1)).round();
    thresholds.add(desired);
  }
  thresholds[thresholds.length - 1] = target;
  for (var i = 1; i < thresholds.length; i++) {
    final minNext = thresholds[i - 1] + storyIslandTaskGrowthDelta;
    if (thresholds[i] < minNext) thresholds[i] = minNext;
  }
  thresholds[thresholds.length - 1] = target;
  return thresholds;
}

int? storyIslandUserXpGrantFromPayload(Map<String, dynamic> visualPayload) {
  final userXp = visualPayload['user_xp_grant_delta'];
  if (userXp is int) return userXp;
  if (userXp is num) return userXp.round();
  return null;
}

int? storyIslandGrowthDeltaFromPayload(Map<String, dynamic> visualPayload) {
  final raw = visualPayload['story_island_growth_delta'];
  if (raw is int) return raw;
  if (raw is num) return raw.round();
  return null;
}

/// 这条日常因为辅岛当天 50 点上限而没有再加成长值。
bool storyIslandGrowthWasCapped(Map<String, dynamic> visualPayload) {
  final raw = visualPayload['story_island_growth_capped'];
  return raw == true || raw == 1 || raw == 'true';
}

/// 兼容旧调用：优先返回用户经验 grant，否则岛屿成长。
int? storyIslandMomentGrowthDeltaFromPayload(
  Map<String, dynamic> visualPayload,
) {
  return storyIslandUserXpGrantFromPayload(visualPayload) ??
      storyIslandGrowthDeltaFromPayload(visualPayload);
}
