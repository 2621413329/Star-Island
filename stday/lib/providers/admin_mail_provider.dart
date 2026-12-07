import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/storage/admin_mail_store.dart';
import '../data/models/admin_mail.dart';
import '../data/models/bundled_admin_mail.dart';

final adminMailboxProvider =
    AsyncNotifierProvider<AdminMailbox, List<AdminMail>>(AdminMailbox.new);

class AdminMailbox extends AsyncNotifier<List<AdminMail>> {
  @override
  Future<List<AdminMail>> build() async {
    return mergeBundledAdminMail(await AdminMailStore.load());
  }

  Future<void> markRead(String id) async {
    final current = state.valueOrNull;
    if (current == null) return;
    final next = markAdminMailRead(current, id);
    if (identical(next, current)) return;
    state = AsyncData(next);
    await AdminMailStore.save(next);
  }

  Future<void> markAllRead() async {
    final current = state.valueOrNull;
    if (current == null) return;
    final next = markAllAdminMailRead(current);
    if (identical(next, current)) return;
    state = AsyncData(next);
    await AdminMailStore.save(next);
  }
}
