import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/constants/story_island_building_catalog.dart';
import '../../../core/constants/story_island_size.dart';
import '../../../core/theme/mood_theme.dart';
import '../../../data/models/story_island_models.dart';
import '../../../world/preview/story_island_building_icon.dart';
import '../story_island_progress.dart';

/// 辅岛等级线路图：已解锁显示建筑图，未解锁显示「？」。
Future<void> showStoryIslandLevelRoadmapSheet(
  BuildContext context, {
  required StoryIslandModel island,
  required MoodPalette palette,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (context) => _StoryIslandLevelRoadmapSheet(
      island: island,
      palette: palette,
    ),
  );
}

class _StoryIslandLevelRoadmapSheet extends StatelessWidget {
  const _StoryIslandLevelRoadmapSheet({
    required this.island,
    required this.palette,
  });

  final StoryIslandModel island;
  final MoodPalette palette;

  static const _columns = 4;

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    final sizeOption = storyIslandSizeOptionFor(island.sizeKind);
    final maxLevel = sizeOption.maxLevel;
    final current = math.min(island.currentLevel, maxLevel).clamp(0, maxLevel);
    final levels = List<int>.generate(maxLevel, (i) => i + 1);

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.78,
      ),
      decoration: const BoxDecoration(
        color: Color(0xFFF7F1E8),
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 10),
          Container(
            width: 42,
            height: 4,
            decoration: BoxDecoration(
              color: const Color(0xFFD9CBB8),
              borderRadius: BorderRadius.circular(99),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 12, 8),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${island.name} · 等级线路',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: palette.primary,
                          fontSize: 17,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        current <= 0
                            ? '${sizeOption.title}最高 Lv.$maxLevel · 还没有解锁建筑'
                            : '${sizeOption.title} · 当前 Lv.$current / $maxLevel',
                        style: TextStyle(
                          color: palette.primary.withValues(alpha: 0.58),
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '每天每个辅岛只有第一条日常增加成长值，新写或从别的岛挪来都算。挪走后原岛扣回；若因此升过级并拍了拍立得，等级和照片会一起退回。今天还没写过的岛会再加上。',
                        style: TextStyle(
                          color: palette.primary.withValues(alpha: 0.46),
                          fontSize: 11,
                          height: 1.35,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon: Icon(
                    Icons.close_rounded,
                    color: palette.primary.withValues(alpha: 0.7),
                  ),
                ),
              ],
            ),
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(16, 4, 16, 20 + bottom),
              child: Column(
                children: [
                  for (var rowStart = 0;
                      rowStart < levels.length;
                      rowStart += _columns) ...[
                    if (rowStart > 0) const SizedBox(height: 14),
                    _RoadmapRow(
                      levels: levels.sublist(
                        rowStart,
                        math.min(rowStart + _columns, levels.length),
                      ),
                      currentLevel: current,
                      island: island,
                      maxLevel: maxLevel,
                      columns: _columns,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RoadmapRow extends StatelessWidget {
  const _RoadmapRow({
    required this.levels,
    required this.currentLevel,
    required this.island,
    required this.maxLevel,
    required this.columns,
  });

  final List<int> levels;
  final int currentLevel;
  final StoryIslandModel island;
  final int maxLevel;
  final int columns;

  bool _unlocked(int level) {
    if (level > maxLevel) return false;
    if (currentLevel >= level) return true;
    for (final item in island.progressionPlan) {
      if (item.level != level || item.level > maxLevel) continue;
      return storyIslandLevelReached(island, item);
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        const arrowWidth = 18.0;
        // 单元格宽度按满行计算，保证与上行对齐；末行只渲染真实等级，
        // 不再补空白格和尾随箭头（中岛/大岛末行不足 columns 时的红框 bug）。
        final arrowCount = math.max(0, columns - 1);
        final cellWidth =
            (constraints.maxWidth - arrowWidth * arrowCount) / columns;
        final tiles = <Widget>[];
        final labels = <Widget>[];

        for (var i = 0; i < levels.length; i++) {
          if (i > 0) {
            tiles.add(
              SizedBox(
                width: arrowWidth,
                height: cellWidth,
                child: const Center(
                  child: Icon(
                    Icons.play_arrow_rounded,
                    size: 18,
                    color: Color(0xFFC9B59A),
                  ),
                ),
              ),
            );
            labels.add(const SizedBox(width: arrowWidth));
          }

          final level = levels[i];
          final unlocked = _unlocked(level);
          final current = unlocked && currentLevel == level;
          tiles.add(
            SizedBox(
              width: cellWidth,
              height: cellWidth,
              child: _RoadmapTile(
                unlocked: unlocked,
                current: current,
                assetPath: StoryIslandBuildingIcon.buildingAssetForLevel(
                  island.categoryId,
                  level,
                ),
                buildingName: StoryIslandBuildingCatalog.buildingName(
                  island.categoryId,
                  level,
                ),
              ),
            ),
          );
          labels.add(
            SizedBox(
              width: cellWidth,
              child: _RoadmapLabels(
                level: level,
                unlocked: unlocked,
                current: current,
                buildingName: StoryIslandBuildingCatalog.buildingName(
                  island.categoryId,
                  level,
                ),
              ),
            ),
          );
        }

        return Column(
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: tiles,
            ),
            const SizedBox(height: 6),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: labels,
            ),
          ],
        );
      },
    );
  }
}

class _RoadmapTile extends StatelessWidget {
  const _RoadmapTile({
    required this.unlocked,
    required this.current,
    required this.assetPath,
    required this.buildingName,
  });

  final bool unlocked;
  final bool current;
  final String assetPath;
  final String buildingName;

  @override
  Widget build(BuildContext context) {
    final fill = current ? const Color(0xFFD7E8C8) : const Color(0xFFEFE6DA);
    final border = current ? const Color(0xFFE8C35A) : const Color(0xFFE2D5C4);

    return DecoratedBox(
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: border,
          width: current ? 2.4 : 1.2,
        ),
        boxShadow: current
            ? [
                BoxShadow(
                  color: const Color(0xFFE8C35A).withValues(alpha: 0.28),
                  blurRadius: 10,
                  offset: const Offset(0, 3),
                ),
              ]
            : null,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: unlocked
            ? Padding(
                padding: const EdgeInsets.all(6),
                child: Image.asset(
                  assetPath,
                  fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) => Center(
                    child: Text(
                      buildingName,
                      textAlign: TextAlign.center,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF8C7B6B),
                      ),
                    ),
                  ),
                ),
              )
            : const Center(
                child: Text(
                  '?',
                  style: TextStyle(
                    fontSize: 34,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFFB7A894),
                    height: 1,
                  ),
                ),
              ),
      ),
    );
  }
}

class _RoadmapLabels extends StatelessWidget {
  const _RoadmapLabels({
    required this.level,
    required this.unlocked,
    required this.current,
    required this.buildingName,
  });

  final int level;
  final bool unlocked;
  final bool current;
  final String buildingName;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          'Lv.$level',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w800,
            color: current ? const Color(0xFF5F7A45) : const Color(0xFF8C7B6B),
          ),
        ),
        if (unlocked) ...[
          const SizedBox(height: 2),
          Text(
            buildingName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w600,
              color:
                  current ? const Color(0xFF5F7A45) : const Color(0xFFA09080),
            ),
          ),
        ],
      ],
    );
  }
}
