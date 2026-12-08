import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/models/mood_island_config.dart';
import '../core/models/user_companion.dart';
import '../core/notifications/story_reminder_service.dart';
import '../core/theme/mood_theme.dart';
import '../core/storage/user_app_preferences_sync.dart';
import '../core/constants/emotion_catalog.dart';
import '../core/growth/today_mood_display.dart';
import '../core/utils/mood_stats.dart';
import '../data/models/profile_models.dart';
import '../data/models/story_island_models.dart';
import '../data/repositories/app_repository.dart';
import 'auth_provider.dart';
import 'growth_observation_provider.dart';
import 'growth_tag_provider.dart';
import 'member_provider.dart';
import 'mood_report_check_in_provider.dart';
import 'mood_status_provider.dart';

final userAppPreferencesSyncProvider = Provider<UserAppPreferencesSync>((ref) {
  final auth = ref.watch(authProvider);
  if (!auth.isLoggedIn) {
    return UserAppPreferencesSync();
  }
  return UserAppPreferencesSync(
      patcher: ref.watch(userPreferencesRepositoryProvider));
});

final moodIslandRegistryProvider =
    AsyncNotifierProvider<MoodIslandRegistryNotifier, MoodIslandRegistry>(
  MoodIslandRegistryNotifier.new,
);

class MoodIslandRegistryNotifier extends AsyncNotifier<MoodIslandRegistry> {
  @override
  Future<MoodIslandRegistry> build() async {
    final auth = ref.read(authProvider);
    if (!auth.isLoggedIn) return MoodIslandRegistry.defaults();
    try {
      final rows =
          await ref.read(islandConfigRepositoryProvider).listIslandStyles();
      final map = <String, MoodIslandConfig>{};
      for (final row in rows) {
        final moodId = row['mood_id'] as String;
        map[moodId] = MoodIslandConfig.fromJson(moodId, row);
      }
      if (map.isEmpty) return MoodIslandRegistry.defaults();
      return MoodIslandRegistry(map);
    } catch (_) {
      return MoodIslandRegistry.defaults();
    }
  }

  Future<void> refresh() async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(() => build());
  }
}

final profileProvider =
    AsyncNotifierProvider<ProfileNotifier, UserProfileModel?>(
        ProfileNotifier.new);

final todayMomentsProvider =
    AsyncNotifierProvider<TodayMomentsNotifier, List<DailyMomentModel>>(
  TodayMomentsNotifier.new,
);

/// 全量近期日常（近一年）；重页面按需使用，首页勿直接 watch。
final recentStoryMomentsProvider =
    FutureProvider<List<DailyMomentModel>>((ref) async {
  ref.watch(todayMomentsProvider);
  return ref.read(momentRepositoryProvider).listRecentMoments(days: 365);
});

/// 首页故事拾光：仅近 21 天，够今日/昨日/旧日抽样，避免拉一年历史拖慢首屏。
final homeStoryFeedMomentsProvider =
    FutureProvider<List<DailyMomentModel>>((ref) async {
  ref.watch(todayMomentsProvider);
  return ref.read(momentRepositoryProvider).listRecentMoments(days: 21);
});

final storyIslandGroupsProvider = AsyncNotifierProvider<
    StoryIslandGroupsNotifier, List<StoryIslandCategoryModel>>(
  StoryIslandGroupsNotifier.new,
);

final growthMainIslandProvider =
    AsyncNotifierProvider<GrowthMainIslandNotifier, StoryIslandModel?>(
  GrowthMainIslandNotifier.new,
);

class GrowthMainIslandNotifier extends AsyncNotifier<StoryIslandModel?> {
  @override
  Future<StoryIslandModel?> build() async {
    final auth = ref.read(authProvider);
    if (!auth.isLoggedIn) return null;
    try {
      return await ref
          .read(storyIslandRepositoryProvider)
          .fetchGrowthMainIsland();
    } catch (_) {
      return null;
    }
  }

  Future<void> refresh() async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      final auth = ref.read(authProvider);
      if (!auth.isLoggedIn) return null;
      return ref.read(storyIslandRepositoryProvider).fetchGrowthMainIsland();
    });
  }

  void patchIsland(StoryIslandModel island) {
    state = AsyncData(island);
  }
}

const _fallbackStoryIslandCategories = [
  StoryIslandCategoryModel(
    id: 'work',
    label: '工作',
    icon: 'work',
    color: '#FF6658',
    sortOrder: 10,
  ),
  StoryIslandCategoryModel(
    id: 'study',
    label: '学业',
    icon: 'school',
    color: '#5DADEC',
    sortOrder: 20,
  ),
  StoryIslandCategoryModel(
    id: 'health',
    label: '健康',
    icon: 'eco',
    color: '#4DBA7A',
    sortOrder: 30,
  ),
  StoryIslandCategoryModel(
    id: 'social',
    label: '人际',
    icon: 'heart',
    color: '#F48FB1',
    sortOrder: 40,
  ),
  StoryIslandCategoryModel(
    id: 'life',
    label: '生活',
    icon: 'home',
    color: '#F4A261',
    sortOrder: 50,
  ),
  StoryIslandCategoryModel(
    id: 'finance',
    label: '财富',
    icon: 'shield',
    color: '#A1887F',
    sortOrder: 60,
  ),
];

List<StoryIslandCategoryModel> _storyIslandCategoriesWithFallback(
  List<StoryIslandCategoryModel> remote,
) {
  if (remote.isEmpty) return _fallbackStoryIslandCategories;
  final remoteIds = remote.map((group) => group.id).toSet();
  final missing = _fallbackStoryIslandCategories
      .where((group) => !remoteIds.contains(group.id))
      .toList();
  return [...remote, ...missing];
}

const storyIslandCategoryOrderKey = 'story_island_category_order';

List<String>? storyIslandCategoryOrderFromPrefs(Map<String, dynamic>? prefs) {
  if (prefs == null) return null;
  final raw = prefs[storyIslandCategoryOrderKey];
  if (raw is! List) return null;
  return [
    for (final item in raw)
      if (item is String && item.isNotEmpty) item,
  ];
}

List<StoryIslandCategoryModel> sortStoryIslandCategories(
  List<StoryIslandCategoryModel> categories,
  List<String>? order,
) {
  if (order == null || order.isEmpty) return categories;
  final byId = {for (final category in categories) category.id: category};
  final sorted = <StoryIslandCategoryModel>[];
  for (final id in order) {
    final category = byId.remove(id);
    if (category != null) sorted.add(category);
  }
  final remaining = byId.values.toList()
    ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
  sorted.addAll(remaining);
  return sorted;
}

class StorySeedAnimationRequest {
  StorySeedAnimationRequest({
    required this.momentId,
    required this.toIslandId,
    this.fromIslandId,
    this.toIslandName,
    this.fromIslandName,
    this.growthDelta,
    this.growthCapped = false,
    int? playToken,
  }) : playToken = playToken ?? DateTime.now().microsecondsSinceEpoch;

  final String momentId;
  final String toIslandId;
  final String? fromIslandId;
  final String? toIslandName;
  final String? fromIslandName;
  final int? growthDelta;

  /// 每次写入都换一个值，保证种入动画重新播放。
  final int playToken;

  /// 这条日常记到辅岛时，当天 50 点成长值已经用完。
  final bool growthCapped;
}

final pendingStorySeedAnimationProvider =
    StateProvider<StorySeedAnimationRequest?>((_) => null);

/// 通知右侧小人与岛上心情小人同一套心情：有今日日常用主导心情，否则用今日登陆心情。
String companionMoodIdForReminders({
  required UserProfileModel profile,
  required List<DailyMomentModel> moments,
}) {
  if (moments.isNotEmpty) {
    return dominantMoodId(moodCountsForMoments(moments)) ?? defaultEmotionId;
  }
  return resolveTodayLandingMoodId(profile: profile);
}

final moodPaletteProvider = Provider<MoodPalette>((ref) {
  final profile = ref.watch(profileProvider).valueOrNull;
  final todayMoments = ref.watch(todayMomentsProvider).valueOrNull ?? const [];
  String? atmosphereMood;
  if (todayMoments.isNotEmpty) {
    final counts = moodCountsForMoments(todayMoments);
    final dominant = dominantMoodId(counts);
    if (dominant != null) {
      atmosphereMood = emotionById(dominant).legacyMoodId;
    }
  }
  atmosphereMood ??= profile?.todayMood != null
      ? emotionById(profile!.todayMood).legacyMoodId
      : null;
  return paletteForMood(atmosphereMood);
});

/// 当前登录用户的小人基础样貌，全应用统一引用此对象。
final userCompanionProvider = Provider<UserCompanion>((ref) {
  final profile = ref.watch(profileProvider).valueOrNull;
  return UserCompanion.fromProfile(profile);
});

class ProfileNotifier extends AsyncNotifier<UserProfileModel?> {
  Future<UserProfileModel?> _loadProfile() async {
    final auth = ref.read(authProvider);
    if (!auth.isLoggedIn) return null;
    final profile = await ref.read(profileRepositoryProvider).getProfile();
    await ref.read(userAppPreferencesSyncProvider).hydrateFromServer(
          profile.appPreferences,
          userId: profile.userId,
        );
    unawaited(_syncStoryReminders(profile));
    ref.invalidate(growthTagCatalogProvider);
    unawaited(ref.read(memberProvider.notifier).refresh(force: true));
    return profile;
  }

  Future<void> _syncStoryReminders(UserProfileModel profile) async {
    try {
      final service = ref.read(storyReminderServiceProvider);
      await service.ensureSchedulePermissions();
      final moments = ref.read(todayMomentsProvider).valueOrNull ?? const [];
      await service.scheduleFromPreferences(
        profile.appPreferences,
        moodId: companionMoodIdForReminders(profile: profile, moments: moments),
        companionRoleId: profile.companionRoleId,
        legacyGender: profile.gender,
      );
    } catch (e, st) {
      debugPrint('StoryReminder sync failed: $e\n$st');
    }
  }

  /// 今日日常的主导心情变了时，只在小人样子变了才重排提醒。
  Future<void> syncReminderCompanionFromMoments() async {
    final profile = state.valueOrNull;
    if (profile == null) return;
    try {
      final moments = ref.read(todayMomentsProvider).valueOrNull ?? const [];
      await ref.read(storyReminderServiceProvider).refreshScheduledCompanion(
            prefs: profile.appPreferences,
            moodId: companionMoodIdForReminders(
              profile: profile,
              moments: moments,
            ),
            companionRoleId: profile.companionRoleId,
            legacyGender: profile.gender,
          );
    } catch (e, st) {
      debugPrint('StoryReminder companion sync failed: $e\n$st');
    }
  }

  @override
  Future<UserProfileModel?> build() async {
    return _loadProfile();
  }

  Future<void> refresh() async {
    if (state.valueOrNull == null) {
      state = const AsyncLoading();
    }
    state = await AsyncValue.guard(_loadProfile);
  }

  Future<UserProfileModel> updateNickname(String nickname) async {
    final p =
        await ref.read(profileRepositoryProvider).updateNickname(nickname);
    state = AsyncData(p);
    return p;
  }

  Future<UserProfileModel> updateCompanionRole(String companionRoleId) async {
    final p = await ref
        .read(profileRepositoryProvider)
        .updateCompanionRole(companionRoleId);
    state = AsyncData(p);
    unawaited(_syncStoryReminders(p));
    return p;
  }

  Future<UserProfileModel> updateGender(String gender) async {
    final p = await ref.read(profileRepositoryProvider).updateGender(gender);
    state = AsyncData(p);
    unawaited(_syncStoryReminders(p));
    return p;
  }

  Future<UserProfileModel> updateCompanion(String style) async {
    final p = await ref.read(profileRepositoryProvider).updateCompanion(style);
    state = AsyncData(p);
    return p;
  }

  Future<UserProfileModel> updateMood(String mood) async {
    final p = await ref.read(profileRepositoryProvider).updateMood(mood);
    state = AsyncData(p);
    unawaited(_syncStoryReminders(p));
    return p;
  }

  Future<void> completeOnboarding() async {
    final p = await ref.read(profileRepositoryProvider).completeOnboarding();
    state = AsyncData(p);
  }
}

class TodayMomentsNotifier extends AsyncNotifier<List<DailyMomentModel>> {
  @override
  Future<List<DailyMomentModel>> build() async {
    final auth = ref.read(authProvider);
    if (!auth.isLoggedIn) return [];
    return ref.read(momentRepositoryProvider).listTodayMoments();
  }

  void replaceMoment(DailyMomentModel moment) {
    final current = state.valueOrNull;
    if (current == null) return;
    if (!current.any((item) => item.id == moment.id)) return;
    state = AsyncData([
      for (final item in current)
        if (item.id == moment.id) moment else item,
    ]);
  }

  Future<void> refresh() async {
    state = await AsyncValue.guard(
        () => ref.read(momentRepositoryProvider).listTodayMoments());
    if (state.hasValue) {
      unawaited(
        ref.read(profileProvider.notifier).syncReminderCompanionFromMoments(),
      );
    }
  }

  Future<DailyMomentModel> add({
    required String note,
    required String clientEventId,
  }) async {
    final moment = await ref.read(momentRepositoryProvider).createMoment(
          note: note,
          clientEventId: clientEventId,
        );
    await refresh();
    await ref.read(profileProvider.notifier).refresh();
    final synced = state.valueOrNull ?? [];
    return synced.firstWhere((m) => m.id == moment.id, orElse: () => moment);
  }

  Future<DailyMomentModel> updateMoment({
    required String id,
    required String note,
  }) async {
    final moment = await ref.read(momentRepositoryProvider).updateMoment(
          id: id,
          note: note,
        );
    await refresh();
    await ref.read(profileProvider.notifier).refresh();
    final synced = state.valueOrNull ?? [];
    return synced.firstWhere((m) => m.id == moment.id, orElse: () => moment);
  }

  Future<void> remove(String id) async {
    final current = state.valueOrNull ?? [];

    await ref.read(momentRepositoryProvider).deleteMoment(id);

    // 后端确认删除后再更新 UI，避免“假删除”掩盖数据库删除失败。
    state = AsyncData(current.where((m) => m.id != id).toList());
    await refresh();
    await ref.read(profileProvider.notifier).refresh();
    _invalidateGrowthTrajectoryCaches();
    _syncDailyMoodReportAfterMomentChange();
  }

  void _invalidateGrowthTrajectoryCaches() {
    ref.invalidate(moodStatusViewProvider);
    ref.invalidate(moodReportCheckInProvider);
    ref.invalidate(moodPeriodSummaryProvider);
    ref.invalidate(weeklySummaryProvider);
    unawaited(ref.read(memberProvider.notifier).refresh(force: true));
  }

  void _syncDailyMoodReportAfterMomentChange() {
    final moments = state.valueOrNull ?? [];
    if (moments.isEmpty) return;
    unawaited(
      ref.read(moodRepositoryProvider).uploadDailyMoodReport().then((_) {
        ref.invalidate(moodReportCheckInProvider);
        ref.invalidate(moodStatusViewProvider);
        ref.invalidate(moodPeriodSummaryProvider);
      }).catchError((_) {}),
    );
  }
}

class StoryIslandGroupsNotifier
    extends AsyncNotifier<List<StoryIslandCategoryModel>> {
  @override
  Future<List<StoryIslandCategoryModel>> build() async {
    final auth = ref.read(authProvider);
    if (!auth.isLoggedIn) return _fallbackStoryIslandCategories;
    try {
      final groups =
          await ref.read(storyIslandRepositoryProvider).listStoryIslands();
      final merged = _storyIslandCategoriesWithFallback(groups);
      final profile = ref.read(profileProvider).valueOrNull;
      final order = storyIslandCategoryOrderFromPrefs(profile?.appPreferences);
      return sortStoryIslandCategories(merged, order);
    } catch (_) {
      return _fallbackStoryIslandCategories;
    }
  }

  void _patchIsland(StoryIslandModel updated) {
    final groups = state.valueOrNull;
    if (groups == null) return;
    state = AsyncData([
      for (final group in groups)
        StoryIslandCategoryModel(
          id: group.id,
          label: group.label,
          icon: group.icon,
          color: group.color,
          sortOrder: group.sortOrder,
          islands: [
            for (final island in group.islands)
              if (island.id == updated.id) updated else island,
          ],
        ),
    ]);
  }

  Future<void> refresh() async {
    state = await AsyncValue.guard(() => build());
  }

  Future<void> reorderCategories(List<String> order) async {
    final auth = ref.read(authProvider);
    if (!auth.isLoggedIn) return;
    final current = state.valueOrNull;
    if (current == null) return;
    state = AsyncData(sortStoryIslandCategories(current, order));
    await ref
        .read(userAppPreferencesSyncProvider)
        .saveStoryIslandCategoryOrder(order);
    unawaited(ref.read(profileProvider.notifier).refresh());
  }

  Future<StoryIslandModel> createIsland({
    required String categoryId,
    required String name,
    String sizeKind = 'large',
  }) async {
    final island =
        await ref.read(storyIslandRepositoryProvider).createStoryIsland(
              categoryId: categoryId,
              name: name,
              sizeKind: sizeKind,
            );
    await refresh();
    return island;
  }

  Future<StoryIslandModel> updateIsland({
    required String id,
    String? name,
    String? sizeKind,
    int? sortOrder,
    Map<String, dynamic>? backgroundConfig,
    String? coverImageKey,
    bool? isArchived,
  }) async {
    final island =
        await ref.read(storyIslandRepositoryProvider).updateStoryIsland(
              id: id,
              name: name,
              sizeKind: sizeKind,
              sortOrder: sortOrder,
              backgroundConfig: backgroundConfig,
              coverImageKey: coverImageKey,
              isArchived: isArchived,
            );
    await refresh();
    return island;
  }

  Future<void> reorderIslands(List<StoryIslandModel> ordered) async {
    final repo = ref.read(storyIslandRepositoryProvider);
    for (var i = 0; i < ordered.length; i++) {
      final targetOrder = (i + 1) * 10;
      if (ordered[i].sortOrder != targetOrder) {
        await repo.updateStoryIsland(
          id: ordered[i].id,
          sortOrder: targetOrder,
        );
      }
    }
    await refresh();
  }

  Future<void> createTask({
    required String islandId,
    required String title,
    required bool isDaily,
  }) async {
    await ref.read(storyIslandRepositoryProvider).createTask(
          islandId: islandId,
          title: title,
          isDaily: isDaily,
        );
    await refresh();
  }

  Future<void> updateTask({
    required String islandId,
    required String taskId,
    String? title,
    bool? isDaily,
  }) async {
    await ref.read(storyIslandRepositoryProvider).updateTask(
          islandId: islandId,
          taskId: taskId,
          title: title,
          isDaily: isDaily,
        );
    await refresh();
  }

  Future<void> deleteTask({
    required String islandId,
    required String taskId,
  }) async {
    await ref.read(storyIslandRepositoryProvider).deleteTask(
          islandId: islandId,
          taskId: taskId,
        );
    await refresh();
  }

  Future<StoryIslandModel> completeTask({
    required String islandId,
    required String taskId,
  }) async {
    final updated = await ref.read(storyIslandRepositoryProvider).completeTask(
          islandId: islandId,
          taskId: taskId,
        );
    _patchIsland(updated);
    return updated;
  }

  Future<StoryIslandModel> uncompleteTask({
    required String islandId,
    required String taskId,
  }) async {
    final updated =
        await ref.read(storyIslandRepositoryProvider).uncompleteTask(
              islandId: islandId,
              taskId: taskId,
            );
    _patchIsland(updated);
    return updated;
  }
}
