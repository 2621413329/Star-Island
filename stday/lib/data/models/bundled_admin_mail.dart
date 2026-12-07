import 'admin_mail.dart';

const qqGroupMailId = 'qq-group-757814896';

final bundledAdminMails = <AdminMail>[
  AdminMail(
    id: qqGroupMailId,
    title: '来官方群坐坐',
    body: '''
岛上的朋友，你好。

屿之迹的官方 QQ 群开了。下载了应用的朋友，都请来这里。

群里主要做三件事。

你希望岛上多出什么，可以直接说。比如想要的记录方式、小岛样子、提醒，或者一个还没出现的小功能。说得具体一点更好：你想在什么时候用到它。

用岛时碰到的问题，也放在这里。打不开、不知道点哪里、某座岛和你想的不一样，说一下当时在做什么，我们更好顺着找。

版本更新和小岛近况会先在群里说一声。新功能准备做什么、哪天会到，也可以先在群里看到。别人提出的想法就摆在群里，想附和、想补充，直接接在后面就行。

群号：757814896

进群之后不用自我介绍。想提一个功能就直接说，只想看看别人的想法也完全可以。

屿之迹
'''
        .trim(),
    sentAt: DateTime(2026, 12, 7, 11, 20),
    read: false,
  ),
];

/// 内置来信补进本机信箱。同一封已读过的，保持已读，正文跟随后续版本。
List<AdminMail> mergeBundledAdminMail(List<AdminMail> local) {
  final byId = {for (final mail in local) mail.id: mail};
  final merged = <AdminMail>[];
  final seen = <String>{};
  for (final bundled in bundledAdminMails) {
    seen.add(bundled.id);
    final existing = byId[bundled.id];
    merged.add(
      existing == null ? bundled : bundled.copyWith(read: existing.read),
    );
  }
  for (final mail in local) {
    if (!seen.contains(mail.id)) merged.add(mail);
  }
  return sortedAdminMail(merged);
}
