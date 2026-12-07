import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../data/models/admin_mail.dart';

/// 来信正文和已读标记都留在本机。
class AdminMailStore {
  static const storageKey = 'admin_mailbox_v1';

  static Future<List<AdminMail>> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(storageKey);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      final mails = <AdminMail>[];
      for (final item in decoded) {
        if (item is! Map) continue;
        final mail = AdminMail.fromJson(Map<String, dynamic>.from(item));
        if (mail.id.isEmpty || mail.title.isEmpty) continue;
        mails.add(mail);
      }
      return sortedAdminMail(mails);
    } catch (_) {
      return const [];
    }
  }

  static Future<void> save(List<AdminMail> mails) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      storageKey,
      jsonEncode([for (final mail in mails) mail.toJson()]),
    );
  }
}
