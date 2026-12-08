import 'admin_mail.dart';

const qqGroupMailId = 'qq-group-757814896';
const shareRewardMailId = 'share-reward-monthly-202612';

final bundledAdminMails = <AdminMail>[
  AdminMail(
    id: shareRewardMailId,
    title: '转发满 30，领一个月会员',
    body: '''
岛上的朋友，你好。

把屿之迹分享出去，攒满 30 个回应，就能换一个月会员，解锁更多内容。

可以发在抖音、小红书或微信。点赞满 30，或者评论满 30，都算数。两个数字不用加在一起。

领会员时，请按这几步来：

先把帖子发出去，等赞或评论达到 30。截一张图，画面里要能看清是哪个平台、发了什么，以及赞或评论的数量。

然后加入官方 QQ 群，把截图私聊发给群主。核对之后，我们为你开通一个月会员。

群号：757814896

屿之迹
'''
        .trim(),
    sentAt: DateTime(2026, 12, 8, 10, 0),
    read: false,
  ),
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
