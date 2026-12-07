import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:home_widget/home_widget.dart';

import 'island_widget_models.dart';
import '../core/constants/companion_base_asset.dart';
import '../data/models/story_island_models.dart';
import '../world/preview/story_island_building_icon.dart';

class IslandWidgetService {
  IslandWidgetService._();

  static const appGroupId = 'group.com.xiaoerlcx.app.island';
  static const payloadKey = 'island_widget_payload';
  static const catalogKey = 'island_widget_catalog';
  static const buildingThumbKey = 'island_widget_building_thumb';
  static const companionThumbKey = 'island_widget_companion_thumb';
  static const iosWidgetKind = 'IslandQuickTaskWidget';
  static const androidWidgetName = 'IslandWidgetProvider';
  static const urlScheme = 'stday';

  static bool get _supported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.android);

  static Future<void> initialize() async {
    if (!_supported) return;
    try {
      if (defaultTargetPlatform == TargetPlatform.iOS) {
        await HomeWidget.setAppGroupId(appGroupId);
      }
      await HomeWidget.registerInteractivityCallback(_backgroundCallback);
    } catch (e, st) {
      debugPrint('IslandWidget init failed: $e\n$st');
    }
  }

  @pragma('vm:entry-point')
  static Future<void> _backgroundCallback(Uri? uri) async {
    if (uri == null) return;
    debugPrint('IslandWidget background callback: $uri');
  }

  /// iOS 18+ 会在 UserDefaults 写入 NSNull 时直接 SIGABRT。
  /// home_widget 0.9.x 把 Dart null 原样传给 setValue，清空只能写空字符串。
  static Future<void> _clearWidgetKey(String key) {
    return HomeWidget.saveWidgetData<String>(key, '');
  }

  static Future<void> saveCatalog(List<Map<String, dynamic>> catalog) async {
    if (!_supported) return;
    try {
      if (defaultTargetPlatform == TargetPlatform.iOS) {
        await HomeWidget.setAppGroupId(appGroupId);
      }
      await HomeWidget.saveWidgetData<String>(
        catalogKey,
        jsonEncode(catalog),
      );
    } catch (e, st) {
      debugPrint('IslandWidget catalog save failed: $e\n$st');
    }
  }

  static Future<void> saveCatalogFromIslands({
    required List<StoryIslandModel> ordered,
    required String todayDate,
    int? mainIslandUserLevel,
  }) async {
    if (ordered.isEmpty) return;
    final catalog = ordered.asMap().entries.map((entry) {
      return buildIslandWidgetPayload(
        island: entry.value,
        todayDate: todayDate,
        islandIndex: entry.key,
        islandTotal: ordered.length,
        orderedIslandIds: ordered.map((e) => e.id).toList(),
        mainIslandUserLevel: mainIslandUserLevel,
      ).toJson();
    }).toList();
    await saveCatalog(catalog);
  }

  static Future<void> syncPayload(IslandWidgetPayload payload) async {
    if (!_supported) return;
    try {
      if (defaultTargetPlatform == TargetPlatform.iOS) {
        await HomeWidget.setAppGroupId(appGroupId);
      }
      final withBuilding = await _attachBuildingThumb(payload);
      final enriched = await _attachCompanion(withBuilding);
      await HomeWidget.saveWidgetData<String>(
        payloadKey,
        jsonEncode(enriched.toJson()),
      );
      await HomeWidget.updateWidget(
        iOSName: iosWidgetKind,
        androidName: androidWidgetName,
      );
    } catch (e, st) {
      debugPrint('IslandWidget sync failed: $e\n$st');
    }
  }

  static Future<IslandWidgetPayload> _attachBuildingThumb(
    IslandWidgetPayload payload,
  ) async {
    if (payload.isGrowthMain || payload.buildingPreviewLevel <= 0) {
      await _clearWidgetKey(buildingThumbKey);
      return payload.copyWith(resetBuildingThumbPath: true);
    }

    final assetPath = StoryIslandBuildingIcon.buildingAssetForLevel(
      payload.categoryId,
      payload.buildingPreviewLevel,
    );
    try {
      final data = await rootBundle.load(assetPath);
      final path = await HomeWidget.saveFile(
        buildingThumbKey,
        data.buffer.asUint8List(),
        extension: 'png',
        appGroupId: defaultTargetPlatform == TargetPlatform.iOS ? appGroupId : null,
      );
      return payload.copyWith(buildingThumbPath: path);
    } catch (e, st) {
      debugPrint('IslandWidget building thumb failed: $e\n$st');
      await _clearWidgetKey(buildingThumbKey);
      return payload.copyWith(resetBuildingThumbPath: true);
    }
  }

  /// 已记录用开心立绘，未记录用平静立绘。小组件只吃一张静态图。
  static Future<IslandWidgetPayload> _attachCompanion(
    IslandWidgetPayload payload,
  ) async {
    final mood = payload.todayMomentCount > 0 ? 'kai_xin' : 'ping_jing';
    final candidates = companionBaseAssetCandidates(
      gender: payload.companionGender,
      assetId: mood,
      includePlaceholder: true,
    );
    for (final assetPath in candidates) {
      try {
        final data = await rootBundle.load(assetPath);
        final path = await HomeWidget.saveFile(
          companionThumbKey,
          data.buffer.asUint8List(),
          extension: 'png',
          appGroupId:
              defaultTargetPlatform == TargetPlatform.iOS ? appGroupId : null,
        );
        await HomeWidget.saveWidgetData<String>(companionThumbKey, path ?? '');
        return payload.copyWith(companionThumbPath: path);
      } catch (_) {
        continue;
      }
    }
    debugPrint('IslandWidget companion thumb missing for $mood');
    await _clearWidgetKey(companionThumbKey);
    return payload.copyWith(resetCompanionThumbPath: true);
  }

  static Future<void> clear() async {
    if (!_supported) return;
    try {
      if (defaultTargetPlatform == TargetPlatform.iOS) {
        await HomeWidget.setAppGroupId(appGroupId);
      }
      await _clearWidgetKey(buildingThumbKey);
      await _clearWidgetKey(companionThumbKey);
      await _clearWidgetKey(catalogKey);
      await _clearWidgetKey(payloadKey);
      await HomeWidget.updateWidget(
        iOSName: iosWidgetKind,
        androidName: androidWidgetName,
      );
    } catch (e, st) {
      debugPrint('IslandWidget clear failed: $e\n$st');
    }
  }

  static String islandDeepLink({required String islandId}) {
    return '$urlScheme://widget/island?islandId=${Uri.encodeComponent(islandId)}';
  }

  static String cycleDeepLink({required String direction}) {
    return '$urlScheme://widget/cycle?direction=$direction';
  }

  static String quickRecordDeepLink({required String islandId}) {
    return '$urlScheme://widget/quick-record?islandId=${Uri.encodeComponent(islandId)}';
  }
}
