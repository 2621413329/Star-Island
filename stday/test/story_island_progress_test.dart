import 'package:flutter_test/flutter_test.dart';
import 'package:stday/data/models/story_island_models.dart';
import 'package:stday/features/island/story_island_progress.dart';

StoryIslandModel _island({
  int growthValue = 0,
  int storyCount = 0,
  int currentLevel = 0,
}) {
  return StoryIslandModel(
    id: 'i1',
    categoryId: 'work',
    name: '工作角',
    growthValue: growthValue,
    storyCount: storyCount,
    currentLevel: currentLevel,
  );
}

void main() {
  group('StoryIsland opened / level badge', () {
    test('no content stays closed', () {
      final island = _island();
      expect(island.isOpened, isFalse);
      expect(storyIslandLevelBadge(island), '待开启');
      expect(storyIslandHudLevelBadge(island), '待开启');
    });

    test('growth > 0 opens island as Lv.0 before Lv1', () {
      final island = _island(growthValue: 5, storyCount: 1, currentLevel: 0);
      expect(island.isOpened, isTrue);
      expect(storyIslandLevelBadge(island), 'Lv.0');
      expect(storyIslandHudLevelBadge(island), 'Lv.0/10');
      expect(storyIslandLevelLabel(island), 'Lv.0');
    });

    test('small island hud uses Lv.0/4', () {
      final island = StoryIslandModel(
        id: 'i1',
        categoryId: 'work',
        name: '工作角',
        sizeKind: 'small',
        growthValue: 5,
        storyCount: 1,
        currentLevel: 0,
      );
      expect(storyIslandHudLevelBadge(island), 'Lv.0/4');
    });

    test('storyCount alone opens island', () {
      final island = _island(storyCount: 1, currentLevel: 0);
      expect(island.isOpened, isTrue);
      expect(storyIslandLevelBadge(island), 'Lv.0');
    });

    test('meets Lv1 shows level number', () {
      final island = _island(growthValue: 30, storyCount: 2, currentLevel: 1);
      expect(storyIslandLevelBadge(island), 'Lv.1');
    });
  });

  group('story island level reached without unlock time', () {
    StoryIslandModel islandAt(int growth, int level) {
      return StoryIslandModel(
        id: 'i1',
        categoryId: 'work',
        name: '工作角',
        growthValue: growth,
        storyCount: 3,
        currentLevel: level,
        progressionPlan: List.generate(
          10,
          (index) => StoryIslandProgressLevelModel(
            level: index + 1,
            thresholdDay: (index + 1) * 30,
            buildingType: '建筑${index + 1}',
            ring: 'outer',
          ),
        ),
      );
    }

    test('growth already at Lv3 advances the next level', () {
      final progress = storyIslandLevelProgress(islandAt(90, 3));
      expect(storyIslandLevelReached(islandAt(90, 3), islandAt(90, 3).progressionPlan[2]), isTrue);
      expect(progress.isMaxLevel, isFalse);
      expect(progress.nextLevel, 4);
      expect(progress.remainToNext, 30);
      expect(storyIslandNextLevelHint(progress), contains('Lv.4'));
    });

    test('enough growth is reached even when unlocked_at is missing', () {
      final island = islandAt(60, 2);
      expect(storyIslandLevelReached(island, island.progressionPlan[0]), isTrue);
      expect(storyIslandLevelReached(island, island.progressionPlan[1]), isTrue);
      expect(storyIslandLevelReached(island, island.progressionPlan[2]), isFalse);
    });
  });
}
