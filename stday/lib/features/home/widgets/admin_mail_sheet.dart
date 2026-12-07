import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/theme/app_fonts.dart';
import '../../../data/models/admin_mail.dart';
import '../../../design_system/home_theme.dart';
import '../../../providers/admin_mail_provider.dart';

Future<void> showAdminMailSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: const Color(0xFFFFF8F1),
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (context) {
      final height = MediaQuery.sizeOf(context).height * 0.62;
      return SafeArea(
        child: SizedBox(
          height: height,
          child: const Padding(
            padding: EdgeInsets.fromLTRB(20, 12, 20, 16),
            child: _AdminMailSheetBody(),
          ),
        ),
      );
    },
  );
}

class _AdminMailSheetBody extends ConsumerStatefulWidget {
  const _AdminMailSheetBody();

  @override
  ConsumerState<_AdminMailSheetBody> createState() =>
      _AdminMailSheetBodyState();
}

class _AdminMailSheetBodyState extends ConsumerState<_AdminMailSheetBody> {
  String? _openId;

  @override
  Widget build(BuildContext context) {
    final asyncMails = ref.watch(adminMailboxProvider);
    final mails = asyncMails.valueOrNull ?? const <AdminMail>[];
    AdminMail? opened;
    for (final mail in mails) {
      if (mail.id == _openId) {
        opened = mail;
        break;
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: HomeTheme.textSecondary.withValues(alpha: 0.25),
              borderRadius: BorderRadius.circular(999),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Expanded(
          child: opened == null
              ? _MailList(
                  mails: mails,
                  loading:
                      asyncMails.isLoading && asyncMails.valueOrNull == null,
                  onOpen: (mail) {
                    setState(() => _openId = mail.id);
                    ref.read(adminMailboxProvider.notifier).markRead(mail.id);
                  },
                  onMarkAll: () {
                    ref.read(adminMailboxProvider.notifier).markAllRead();
                  },
                )
              : _MailDetail(
                  mail: opened,
                  onBack: () => setState(() => _openId = null),
                ),
        ),
      ],
    );
  }
}

class _MailList extends StatelessWidget {
  const _MailList({
    required this.mails,
    required this.loading,
    required this.onOpen,
    required this.onMarkAll,
  });

  final List<AdminMail> mails;
  final bool loading;
  final ValueChanged<AdminMail> onOpen;
  final VoidCallback onMarkAll;

  @override
  Widget build(BuildContext context) {
    final unread = mails.where((mail) => !mail.read).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '来信',
                style: appTextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: HomeTheme.textPrimary,
                ),
              ),
            ),
            if (unread > 0)
              TextButton(
                key: const Key('admin-mail-mark-all'),
                onPressed: onMarkAll,
                style: TextButton.styleFrom(
                  foregroundColor: HomeTheme.primary,
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: Text(
                  '一键已读',
                  style: appTextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: HomeTheme.primary,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          '管理员写给这个账号的话。',
          style: appTextStyle(
            fontSize: 12,
            color: HomeTheme.textSecondary,
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: loading
              ? const Center(child: CircularProgressIndicator())
              : mails.isEmpty
                  ? const _EmptyMailbox()
                  : ListView.separated(
                      itemCount: mails.length,
                      separatorBuilder: (_, __) => const Divider(
                        height: 1,
                        color: Color(0xFFEADFD4),
                      ),
                      itemBuilder: (context, index) {
                        final mail = mails[index];
                        return _MailRow(
                          mail: mail,
                          onTap: () => onOpen(mail),
                        );
                      },
                    ),
        ),
      ],
    );
  }
}

class _EmptyMailbox extends StatelessWidget {
  const _EmptyMailbox();

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topLeft,
      child: Padding(
        padding: const EdgeInsets.only(top: 28),
        child: Text(
          '还没有来信。管理员写给你的话，会停在这里。',
          style: appTextStyle(
            fontSize: 14,
            height: 1.5,
            color: HomeTheme.textSecondary,
          ),
        ),
      ),
    );
  }
}

class _MailRow extends StatelessWidget {
  const _MailRow({required this.mail, required this.onTap});

  final AdminMail mail;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final preview = mail.body.replaceAll(RegExp(r'\s+'), ' ').trim();
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!mail.read) ...[
              Container(
                width: 8,
                height: 8,
                margin: const EdgeInsets.only(top: 6, right: 8),
                decoration: const BoxDecoration(
                  color: Color(0xFFC46B4A),
                  shape: BoxShape.circle,
                ),
              ),
            ] else
              const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    mail.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: appTextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: HomeTheme.textPrimary,
                    ),
                  ),
                  if (preview.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      preview,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: appTextStyle(
                        fontSize: 13,
                        color: HomeTheme.textSecondary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              DateFormat('M月d日', 'zh_CN').format(mail.sentAt.toLocal()),
              style: appTextStyle(
                fontSize: 12,
                color: HomeTheme.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MailDetail extends StatelessWidget {
  const _MailDetail({required this.mail, required this.onBack});

  final AdminMail mail;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final timeLabel =
        DateFormat('yyyy年M月d日 HH:mm', 'zh_CN').format(mail.sentAt.toLocal());
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: onBack,
            style: TextButton.styleFrom(
              foregroundColor: HomeTheme.primary,
              padding: EdgeInsets.zero,
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: Text(
              '返回',
              style: appTextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: HomeTheme.primary,
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          mail.title,
          style: appTextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w700,
            height: 1.35,
            color: HomeTheme.textPrimary,
          ),
        ),
        const SizedBox(height: 14),
        Expanded(
          child: SingleChildScrollView(
            child: Text(
              mail.body,
              style: appTextStyle(
                fontSize: 15,
                height: 1.6,
                color: HomeTheme.textPrimary,
              ),
            ),
          ),
        ),
        const SizedBox(height: 16),
        Text(
          timeLabel,
          key: const Key('admin-mail-time'),
          textAlign: TextAlign.center,
          style: appTextStyle(
            fontSize: 13,
            color: HomeTheme.textSecondary,
          ),
        ),
      ],
    );
  }
}
