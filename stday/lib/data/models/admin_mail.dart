/// 管理员写给使用者的一封来信。已读状态留在本机。
class AdminMail {
  const AdminMail({
    required this.id,
    required this.title,
    required this.body,
    required this.sentAt,
    required this.read,
  });

  final String id;
  final String title;
  final String body;
  final DateTime sentAt;
  final bool read;

  AdminMail copyWith({bool? read}) {
    return AdminMail(
      id: id,
      title: title,
      body: body,
      sentAt: sentAt,
      read: read ?? this.read,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'body': body,
        'sent_at': sentAt.toIso8601String(),
        'read': read,
      };

  factory AdminMail.fromJson(Map<String, dynamic> json) {
    final sentRaw = '${json['sent_at'] ?? ''}'.trim();
    return AdminMail(
      id: '${json['id'] ?? ''}'.trim(),
      title: '${json['title'] ?? ''}'.trim(),
      body: '${json['body'] ?? ''}'.trim(),
      sentAt: DateTime.tryParse(sentRaw)?.toLocal() ??
          DateTime.fromMillisecondsSinceEpoch(0),
      read: json['read'] == true,
    );
  }
}

/// 未读在前，同一状态里较新的在前。
List<AdminMail> sortedAdminMail(Iterable<AdminMail> mails) {
  final copy = [...mails];
  copy.sort((a, b) {
    if (a.read != b.read) return a.read ? 1 : -1;
    return b.sentAt.compareTo(a.sentAt);
  });
  return copy;
}

List<AdminMail> markAdminMailRead(List<AdminMail> mails, String id) {
  var changed = false;
  final next = <AdminMail>[];
  for (final mail in mails) {
    if (mail.id == id && !mail.read) {
      changed = true;
      next.add(mail.copyWith(read: true));
    } else {
      next.add(mail);
    }
  }
  if (!changed) return mails;
  return sortedAdminMail(next);
}

List<AdminMail> markAllAdminMailRead(List<AdminMail> mails) {
  if (mails.every((mail) => mail.read)) return mails;
  return sortedAdminMail([
    for (final mail in mails) mail.read ? mail : mail.copyWith(read: true),
  ]);
}
