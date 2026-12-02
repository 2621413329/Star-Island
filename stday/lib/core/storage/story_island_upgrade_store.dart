import 'package:shared_preferences/shared_preferences.dart';

/// 辅岛某一级的升级动作是否已经在这台设备上放过。
class StoryIslandUpgradeStore {
  StoryIslandUpgradeStore();

  static const _key = 'story_island_upgrade_celebrated_v1';

  static String slot(String islandId, int level) => '$islandId:$level';

  Future<bool> hasCelebrated(String islandId, int level) async {
    if (islandId.isEmpty || level <= 0) return true;
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getStringList(_key) ?? const <String>[];
    return saved.contains(slot(islandId, level));
  }

  Future<void> markCelebrated(String islandId, int level) async {
    if (islandId.isEmpty || level <= 0) return;
    final prefs = await SharedPreferences.getInstance();
    final saved = [...?prefs.getStringList(_key)];
    final key = slot(islandId, level);
    if (saved.contains(key)) return;
    saved.add(key);
    await prefs.setStringList(_key, saved);
  }
}
