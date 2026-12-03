import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stday/core/l10n/locale_controller.dart';
import 'package:stday/data/models/profile_models.dart';
import 'package:stday/core/theme/mood_theme.dart';
import 'package:stday/features/today/write_story_page.dart';
import 'package:stday/l10n/app_localizations.dart';
import 'package:stday/providers/app_providers.dart';
import 'package:stday/providers/main_shell_tab_provider.dart';
import 'package:stday/providers/member_provider.dart';

void main() {
  testWidgets('记录面板跟着手指上下移动', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          moodPaletteProvider.overrideWithValue(paletteForMood(null)),
          isVipProvider.overrideWithValue(false),
          profileProvider.overrideWith(_StillProfile.new),
          localeControllerProvider.overrideWith(_ZhLocale.new),
        ],
        child: const MaterialApp(
          locale: Locale('zh', 'CN'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: WriteStoryPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final title = find.text('今天发生了什么？');
    expect(title, findsWidgets);
    final before = tester.getRect(title.first).top;
    final gesture = await tester.startGesture(
      tester.getCenter(title.first),
    );
    await gesture.moveBy(const Offset(0, 180));
    await tester.pump();
    final during = tester.getRect(title.first).top;
    expect(during - before, greaterThan(120));

    await gesture.moveBy(const Offset(0, -140));
    await tester.pump();
    final back = tester.getRect(title.first).top;
    expect(before + 50, greaterThan(back));
    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('下滑到底后关闭记录面板', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          moodPaletteProvider.overrideWithValue(paletteForMood(null)),
          isVipProvider.overrideWithValue(false),
          profileProvider.overrideWith(_StillProfile.new),
          localeControllerProvider.overrideWith(_ZhLocale.new),
        ],
        child: MaterialApp(
          locale: const Locale('zh', 'CN'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const WriteStoryPage(),
                      ),
                    );
                  },
                  child: const Text('打开记录'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('打开记录'));
    await tester.pumpAndSettle();

    expect(find.text('今天发生了什么？'), findsWidgets);
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('今天发生了什么？').first),
    );
    await gesture.moveBy(const Offset(0, 700));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.text('今天发生了什么？'), findsNothing);
    expect(find.text('记录并分析'), findsNothing);
    expect(find.text('打开记录'), findsOneWidget);
  });

  testWidgets('键盘弹出时背后页面不缩小，记录按钮留在键盘上方', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetViewInsets);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          moodPaletteProvider.overrideWithValue(paletteForMood(null)),
          isVipProvider.overrideWithValue(false),
          profileProvider.overrideWith(_StillProfile.new),
          localeControllerProvider.overrideWith(_ZhLocale.new),
        ],
        child: MaterialApp(
          locale: const Locale('zh', 'CN'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Consumer(
            builder: (context, ref, _) {
              final composerOpen = ref.watch(storyComposerOpenProvider);
              return Scaffold(
                resizeToAvoidBottomInset: !composerOpen,
                extendBody: true,
                body: const Stack(
                  children: [
                    Positioned.fill(
                      child: ColoredBox(
                        key: Key('story-background'),
                        color: Color(0xFFE8F3E4),
                      ),
                    ),
                    WriteStoryPage(),
                  ],
                ),
                bottomNavigationBar: const SizedBox(
                  key: Key('main-nav'),
                  height: 70,
                ),
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    const keyboard = 340.0;
    tester.view.viewInsets = const FakeViewPadding(bottom: keyboard);
    await tester.pumpAndSettle();

    final screenHeight =
        tester.view.physicalSize.height / tester.view.devicePixelRatio;
    final background = tester.getRect(find.byKey(const Key('story-background')));
    expect(background.bottom, closeTo(screenHeight, 1));

    final nav = tester.getRect(find.byKey(const Key('main-nav')));
    expect(nav.bottom, closeTo(screenHeight, 1));

    final button = tester.getRect(find.text('记录并分析'));
    expect(button.bottom, lessThanOrEqualTo(screenHeight - keyboard + 1));
    expect(button.top, greaterThan(0));

    final title = tester.getRect(find.text('今天发生了什么？').first);
    expect(title.top, greaterThanOrEqualTo(0));
    expect(title.bottom, lessThan(screenHeight - keyboard));

    expect(tester.takeException(), isNull);

    tester.view.viewInsets = FakeViewPadding.zero;
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final buttonAfter = tester.getRect(find.text('记录并分析'));
    expect(buttonAfter.bottom, greaterThan(button.bottom));
  });

  testWidgets('长日记可以滚到标题和记录按钮', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          moodPaletteProvider.overrideWithValue(paletteForMood(null)),
          isVipProvider.overrideWithValue(false),
          profileProvider.overrideWith(_StillProfile.new),
          localeControllerProvider.overrideWith(_ZhLocale.new),
        ],
        child: const MaterialApp(
          locale: Locale('zh', 'CN'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: WriteStoryPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), '今天的湖面很安静。' * 40);
    await tester.pumpAndSettle();

    final screenHeight = tester.view.physicalSize.height;
    final title = find.text('今天发生了什么？');
    expect(tester.getRect(title.first).top, greaterThanOrEqualTo(0));
    expect(tester.getRect(title.first).bottom, lessThan(screenHeight));

    final button = find.text('记录并分析');
    final sheetList = find.byType(SingleChildScrollView);
    await tester.drag(sheetList, const Offset(0, -520));
    await tester.pumpAndSettle();
    final buttonRect = tester.getRect(button);
    expect(buttonRect.top, greaterThanOrEqualTo(0));
    expect(buttonRect.bottom, lessThanOrEqualTo(screenHeight));

    await tester.drag(sheetList, const Offset(0, 520));
    await tester.pumpAndSettle();
    expect(tester.getRect(title.first).top, greaterThanOrEqualTo(0));
    expect(tester.getRect(title.first).bottom, lessThan(screenHeight));
  });
}

class _StillProfile extends ProfileNotifier {
  @override
  Future<UserProfileModel?> build() async => null;
}

class _ZhLocale extends LocaleController {
  @override
  Future<LocaleSettings> build() async {
    return const LocaleSettings(
      locale: Locale('zh', 'CN'),
      defaultLocaleTag: 'zh_CN',
    );
  }
}
