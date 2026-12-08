import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stday/core/storage/admin_mail_store.dart';
import 'package:stday/data/models/admin_mail.dart';
import 'package:stday/data/models/bundled_admin_mail.dart';
import 'package:stday/features/home/widgets/admin_mail_button.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final newer = DateTime(2026, 12, 6, 18, 20);
  final older = DateTime(2026, 11, 28, 20, 4);

  AdminMail mail({
    required String id,
    required String title,
    required DateTime sentAt,
    bool read = false,
    String body = '正文',
  }) {
    return AdminMail(
      id: id,
      title: title,
      body: body,
      sentAt: sentAt,
      read: read,
    );
  }

  setUpAll(() async {
    await initializeDateFormatting('zh_CN');
  });

  test('未读排在前面，读过的标记会写回本机', () async {
    SharedPreferences.setMockInitialValues({});
    await AdminMailStore.save([
      mail(id: 'old', title: '欢迎', sentAt: older, read: true),
      mail(id: 'new', title: '维护通知', sentAt: newer),
      mail(id: 'mid', title: '年卡', sentAt: DateTime(2026, 12, 4, 9), read: true),
    ]);

    final loaded = await AdminMailStore.load();
    expect(loaded.map((item) => item.id).toList(), ['new', 'mid', 'old']);

    await AdminMailStore.save(markAdminMailRead(loaded, 'new'));
    final again = await AdminMailStore.load();
    expect(again.firstWhere((item) => item.id == 'new').read, isTrue);
    expect(again.map((item) => item.id).toList(), ['new', 'mid', 'old']);
  });

  test('一键已读把未读全部置位', () {
    final marked = markAllAdminMailRead([
      mail(id: 'a', title: '甲', sentAt: newer),
      mail(id: 'b', title: '乙', sentAt: older, read: true),
    ]);
    expect(marked.every((item) => item.read), isTrue);
    expect(identical(markAllAdminMailRead(marked), marked), isTrue);
  });

  test('损坏的本地记录按空信箱处理', () async {
    SharedPreferences.setMockInitialValues({
      AdminMailStore.storageKey: '{not-a-list',
    });
    expect(await AdminMailStore.load(), isEmpty);
  });

  testWidgets('点开一封后标已读，时间在正文下面', (tester) async {
    SharedPreferences.setMockInitialValues({
      AdminMailStore.storageKey: jsonEncode([
        mail(
          id: 'keep',
          title: '维护通知',
          body: '周六停一会儿。',
          sentAt: newer,
        ).toJson(),
        mail(
          id: 'hello',
          title: '欢迎来到屿之迹',
          body: '先写一件小事。',
          sentAt: older,
          read: true,
        ).toJson(),
      ]),
    });

    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: Scaffold(body: Center(child: AdminMailButton())),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('admin-mail-unread')), findsOneWidget);

    await tester.tap(find.byType(AdminMailButton));
    await tester.pumpAndSettle();
    expect(find.text('一键已读'), findsOneWidget);
    expect(find.text('维护通知'), findsOneWidget);

    await tester.tap(find.text('维护通知'));
    await tester.pumpAndSettle();

    expect(find.text('周六停一会儿。'), findsOneWidget);
    expect(find.text('2026年12月6日 18:20'), findsOneWidget);
    expect(
      tester.getTopLeft(find.byKey(const Key('admin-mail-time'))).dy,
      greaterThan(tester.getTopLeft(find.text('周六停一会儿。')).dy),
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('admin-mail-unread')),
        matching: find.text('2'),
      ),
      findsOneWidget,
    );

    final saved = await AdminMailStore.load();
    expect(saved.firstWhere((item) => item.id == 'keep').read, isTrue);
  });

  testWidgets('一键已读清掉列表上的未读', (tester) async {
    SharedPreferences.setMockInitialValues({
      AdminMailStore.storageKey: jsonEncode([
        mail(id: 'a', title: '第一封', body: '甲', sentAt: newer).toJson(),
        mail(id: 'b', title: '第二封', body: '乙', sentAt: older).toJson(),
      ]),
    });

    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: Scaffold(body: Center(child: AdminMailButton())),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(AdminMailButton));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('admin-mail-mark-all')));
    await tester.pumpAndSettle();

    expect(find.text('一键已读'), findsNothing);
    expect(find.byKey(const Key('admin-mail-unread')), findsNothing);
    final saved = await AdminMailStore.load();
    expect(saved.every((item) => item.read), isTrue);
  });

  test('空信箱会补上官方群来信，已读不会被重置', () {
    final fresh = mergeBundledAdminMail(const []);
    expect(fresh.map((mail) => mail.id), contains(qqGroupMailId));
    expect(fresh.map((mail) => mail.id), contains(shareRewardMailId));
    final letter = fresh.firstWhere((mail) => mail.id == qqGroupMailId);
    expect(letter.title, '来官方群坐坐');
    expect(letter.body, contains('757814896'));
    expect(letter.body, isNot(contains('进群备注')));
    expect(letter.read, isFalse);

    final kept = mergeBundledAdminMail([letter.copyWith(read: true)]);
    final keptLetter = kept.firstWhere((mail) => mail.id == qqGroupMailId);
    expect(keptLetter.read, isTrue);
    expect(keptLetter.body, letter.body);
  });

  testWidgets('来信列表里能打开官方群通知', (tester) async {
    SharedPreferences.setMockInitialValues({});

    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: Scaffold(body: Center(child: AdminMailButton())),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byType(AdminMailButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('来官方群坐坐'));
    await tester.pumpAndSettle();

    expect(find.textContaining('757814896'), findsOneWidget);
    expect(find.textContaining('进群备注'), findsNothing);
    expect(find.text('2026年12月7日 11:20'), findsOneWidget);
    expect(
      tester.getTopLeft(find.byKey(const Key('admin-mail-time'))).dy,
      greaterThan(tester.getTopLeft(find.textContaining('群号：757814896')).dy),
    );
  });
}
