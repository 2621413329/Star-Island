import 'package:flutter_test/flutter_test.dart';
import 'package:stday/core/utils/moment_tags.dart';
import 'package:stday/data/models/profile_models.dart';
import 'package:stday/data/models/story_island_models.dart';

void main() {
  test('改岛后展示名跟随岛屿编号，不用缓存里的旧岛名', () {
    final moment = DailyMomentModel(
      id: 'm1',
      eventTags: const ['生活'],
      emotionTag: 'calm',
      storyIslandId: 'island-new',
      companionScene: 'room',
      companionPose: 'breathing',
      momentDate: DateTime(2026, 12, 2),
      createdAt: DateTime(2026, 12, 2),
      visualPayload: const {
        'story_island_id': 'island-old',
        'story_island_name': '情绪',
      },
    );
    final groups = [
      StoryIslandCategoryModel(
        id: 'life',
        label: '生活',
        islands: const [
          StoryIslandModel(
            id: 'island-new',
            categoryId: 'life',
            name: '生活',
          ),
        ],
      ),
    ];

    expect(
      storyIslandDisplayLabel(moment, groups: groups),
      '生活岛',
    );
  });
}
