import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/weather/island_weather_service.dart';
import '../core/weather/real_weather_snapshot.dart';

final islandWeatherServiceProvider = Provider<IslandWeatherService>(
  (_) => IslandWeatherService(),
);

/// 为 false 时不触发 GPS/网络；首屏稳定后再开启。
final islandWeatherFetchEnabledProvider = StateProvider<bool>((ref) => false);

/// 当日真实天气；打开应用 / 回到前台时应主动 [IslandWeatherNotifier.refresh]。
/// 失败时尽量保留上次快照，并按本地时钟校正昼夜，避免隔夜仍显示夜晚。
final islandWeatherProvider =
    AsyncNotifierProvider<IslandWeatherNotifier, RealWeatherSnapshot?>(
  IslandWeatherNotifier.new,
);

class IslandWeatherNotifier extends AsyncNotifier<RealWeatherSnapshot?> {
  @override
  Future<RealWeatherSnapshot?> build() async {
    if (!ref.watch(islandWeatherFetchEnabledProvider)) {
      return null;
    }
    return _fetchWithRetry();
  }

  Future<RealWeatherSnapshot?> _fetchWithRetry() async {
    final service = ref.read(islandWeatherServiceProvider);
    var snapshot = await service.fetchToday();
    if (snapshot == null || snapshot.usedFallbackCoordinates) {
      await Future<void>.delayed(const Duration(milliseconds: 1500));
      final again = await service.fetchToday();
      if (again != null &&
          (snapshot == null || !again.usedFallbackCoordinates)) {
        snapshot = again;
      }
    }
    return snapshot;
  }

  /// [force] 为 true 时每次都重新请求（打开应用 / 回前台）。
  Future<void> refresh({bool force = true}) async {
    if (!ref.read(islandWeatherFetchEnabledProvider)) {
      ref.read(islandWeatherFetchEnabledProvider.notifier).state = true;
    }
    final previous = state.valueOrNull;
    if (!force &&
        previous != null &&
        previous.isFresh &&
        !_dayPhaseLikelyStale(previous)) {
      return;
    }
    final next = await _fetchWithRetry();
    if (next != null) {
      state = AsyncData(next);
      return;
    }
    if (previous != null) {
      state = AsyncData(_withLocalDayPhase(previous));
      return;
    }
    state = const AsyncData(null);
  }
}

/// 粗略本地昼夜：仅用于判断缓存是否可能过期，真正昼夜以天气接口为准。
bool _localIsDayApprox([DateTime? now]) {
  final hour = (now ?? DateTime.now()).hour;
  return hour >= 6 && hour < 18;
}

bool _dayPhaseLikelyStale(RealWeatherSnapshot snap) {
  return snap.isDay != _localIsDayApprox();
}

RealWeatherSnapshot _withLocalDayPhase(RealWeatherSnapshot snap) {
  final localDay = _localIsDayApprox();
  if (snap.isDay == localDay) return snap;
  return RealWeatherSnapshot(
    weatherCode: snap.weatherCode,
    windSpeedKmh: snap.windSpeedKmh,
    isDay: localDay,
    fetchedAt: DateTime.now(),
    latitude: snap.latitude,
    longitude: snap.longitude,
    locationName: snap.locationName,
    usedFallbackCoordinates: snap.usedFallbackCoordinates,
  );
}

/// 延迟开启天气拉取（GPS + Open-Meteo），移出首屏关键路径。
void scheduleDeferredIslandWeatherFetch(
  WidgetRef ref, {
  Duration delay = const Duration(milliseconds: 800),
}) {
  Future<void>.delayed(delay, () {
    if (ref.read(islandWeatherFetchEnabledProvider)) {
      // 已开启时仍主动刷新，覆盖隔夜未重建页面的缓存。
      ref.read(islandWeatherProvider.notifier).refresh(force: true);
      return;
    }
    ref.read(islandWeatherFetchEnabledProvider.notifier).state = true;
  });
}

/// 下拉刷新等场景：立即拉取天气。
void enableIslandWeatherFetch(WidgetRef ref) {
  ref.read(islandWeatherFetchEnabledProvider.notifier).state = true;
}
