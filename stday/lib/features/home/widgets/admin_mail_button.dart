import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../providers/admin_mail_provider.dart';
import 'admin_mail_sheet.dart';

class AdminMailButton extends ConsumerWidget {
  const AdminMailButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mails = ref.watch(adminMailboxProvider).valueOrNull ?? const [];
    final unread = mails.where((mail) => !mail.read).length;
    final label = unread == 0 ? '来信' : '来信，$unread 封未读';
    return Semantics(
      button: true,
      label: label,
      child: Material(
        color: const Color(0xFFFFF7EF),
        shape: const CircleBorder(),
        elevation: 0,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: () => showAdminMailSheet(context),
          child: SizedBox(
            width: 44,
            height: 44,
            child: Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.center,
              children: [
                const Icon(
                  Icons.mail_outline_rounded,
                  size: 22,
                  color: Color(0xFF3D7EBF),
                ),
                if (unread > 0)
                  Positioned(
                    top: 4,
                    right: 2,
                    child: _UnreadSeal(count: unread),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _UnreadSeal extends StatelessWidget {
  const _UnreadSeal({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final label = count > 9 ? '9+' : '$count';
    return Container(
      key: const Key('admin-mail-unread'),
      constraints: const BoxConstraints(minWidth: 16, minHeight: 16),
      padding: const EdgeInsets.symmetric(horizontal: 4),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: const Color(0xFFC46B4A),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 10,
          fontWeight: FontWeight.w700,
          height: 1,
        ),
      ),
    );
  }
}
