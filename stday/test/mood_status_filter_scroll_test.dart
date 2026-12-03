import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stday/core/models/user_companion.dart';
import 'package:stday/core/storage/summary_letter_store.dart';
import 'package:stday/core/theme/mood_theme.dart';
import 'package:stday/core/utils/mood_period.dart';
import 'package:stday/data/models/growth_tag_models.dart';
import 'package:stday/data/models/member_models.dart';
import 'package:stday/data/models/profile_models.dart';
import 'package:stday/features/status/mood_status_page.dart';
import 'package:stday/providers/app_providers.dart';
import 'package:stday/providers/growth_tag_provider.dart';
import 'package:stday/providers/member_provider.dart';
import 'package:stday/providers/mood_status_provider.dart';
import 'package:stday/providers/summary_letter_provider.dart';

const _laterTag = '靠后的标签';

void main() {
  testWidgets('选中靠后的标签时筛选条停在原位', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          moodPaletteProvider.overrideWithValue(defaultPalette),
          userCompanionProvider.overrideWithValue(const UserCompanion()),
          isVipProvider.overrideWithValue(false),
          memberProvider.overrideWith(_QuietMember.new),
          profileProvider.overrideWith(_QuietProfile.new),
          summaryLetterBoxProvider.overrideWith(_QuietLetters.new),
          growthTagCatalogProvider.overrideWith((ref) async => _categories()),
          moodStatusPeriodProvider.overrideWith((ref) => MoodStatusPeriod.week),
          moodStatusViewProvider.overrideWith(_SlowReloadView.new),
        ],
        child: const MaterialApp(home: MoodStatusPage()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('标签筛选'), findsOneWidget);
    final scrollable = tester.state<ScrollableState>(
      find.descendant(of: _categoryList(), matching: find.byType(Scrollable)),
    );
    scrollable.position.jumpTo(scrollable.position.maxScrollExtent);
    await tester.pump();
    final before = _categoryPixels(tester);
    expect(before, greaterThan(80));

    await tester.tap(find.descendant(
      of: _categoryList(),
      matching: find.text(_laterTag),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));

    expect(find.text('正在感受你的心情…'), findsNothing);
    _expectStillShowingLaterTag(tester);

    await tester.pump(const Duration(milliseconds: 400));
    _expectStillShowingLaterTag(tester);
  });
}

double _categoryPixels(WidgetTester tester) {
  return _categoryPosition(tester).pixels;
}

void _expectStillShowingLaterTag(WidgetTester tester) {
  final position = _categoryPosition(tester);
  expect(position.pixels, greaterThan(80));
  expect(position.maxScrollExtent - position.pixels, lessThan(24));
  expect(_laterTagStillVisible(tester), isTrue);
}

ScrollPosition _categoryPosition(WidgetTester tester) {
  return tester
      .state<ScrollableState>(
        find.descendant(of: _categoryList(), matching: find.byType(Scrollable)),
      )
      .position;
}

bool _laterTagStillVisible(WidgetTester tester) {
  final chip = tester.getRect(find.descendant(
    of: _categoryList(),
    matching: find.text(_laterTag),
  ));
  final list = tester.getRect(_categoryList());
  return chip.right > list.left + 8 && chip.left < list.right - 8;
}

Finder _categoryList() {
  return find.byWidgetPredicate((widget) {
    final key = widget.key;
    return widget is ListView &&
        key is PageStorageKey<String> &&
        key.value == 'mood-status-category-filter';
  });
}

List<GrowthTagCategoryModel> _categories() {
  return [
    for (var i = 0; i < 8; i++)
      GrowthTagCategoryModel(
        id: 'tag-$i',
        label: '前面的标签$i',
        icon: 'label',
        color: '#78909C',
        sortOrder: i,
        isActive: true,
        tags: const [],
      ),
    const GrowthTagCategoryModel(
      id: 'later',
      label: _laterTag,
      icon: 'label',
      color: '#78909C',
      sortOrder: 8,
      isActive: true,
      tags: [],
    ),
  ];
}

class _SlowReloadView extends MoodStatusViewNotifier {
  @override
  Future<MoodStatusViewState> build() async {
    final period = ref.watch(moodStatusPeriodProvider);
    final page = ref.watch(moodStatusPageProvider);
    final category = ref.watch(moodStatusCategoryFilterProvider);
    if (category != null) {
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    return MoodStatusViewState(
      period: period,
      moments: const [],
      reports: const [],
      page: page,
    );
  }
}

class _QuietMember extends MemberNotifier {
  @override
  Future<MemberMeModel?> build() async => null;
}

class _QuietProfile extends ProfileNotifier {
  @override
  Future<UserProfileModel?> build() async => null;
}

class _QuietLetters extends SummaryLetterBox {
  @override
  Future<Map<String, SavedSummaryLetter>> build() async => const {};
}
