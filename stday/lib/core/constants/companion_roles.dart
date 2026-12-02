import '../../data/models/profile_models.dart';

/// 登岛伙伴角色 id（与 RBAC 权限角色无关）。
class CompanionRoles {
  CompanionRoles._();

  static const xiaoXingzai = 'xiao_xingzai';
  static const xiaoGuangbao = 'xiao_guangbao';
  static const yuan = 'yuan';
  static const meng = 'meng';

  static const defaultRoleId = xiaoXingzai;

  static const List<String> selectableRoleIds = [
    xiaoXingzai,
    xiaoGuangbao,
    yuan,
    meng,
  ];

  static const Set<String> premiumRoleIds = {yuan, meng};

  static const Map<String, String> displayNames = {
    xiaoXingzai: '小星仔',
    xiaoGuangbao: '小光宝',
    yuan: '小愿',
    meng: '小梦',
  };

  /// 选择页/注册页展示的简短介绍。
  static const Map<String, String> roleTaglines = {
    xiaoXingzai: '活泼小包子头 · 行动派成长搭子 · 把今天的小事一颗颗装进小岛',
    xiaoGuangbao: '温柔水滴头 · 倾听型心情伙伴 · 把心情擦亮，轻轻照亮每一天',
    yuan: '屿之迹会员专属的温柔伙伴',
    meng: '屿之迹会员专属的治愈伙伴',
  };

  static String taglineFor(String? roleId) =>
      roleTaglines[roleId] ?? roleTaglines[defaultRoleId]!;

  /// 角色性格关键词，用于选择卡补充介绍。
  static const Map<String, List<String>> roleTraits = {
    xiaoXingzai: ['活泼好奇', '行动派', '把小事当宝藏', '陪你坚持打卡', '会加油欢呼', '擅长开场'],
    xiaoGuangbao: ['细腻温柔', '善于倾听', '安抚情绪', '把光留给今天', '不催促', '懂你没说完的话'],
    yuan: ['珍藏心愿', '温柔守望', '见证坚持'],
    meng: ['守护梦想', '安静陪伴', '照进未来'],
  };

  static List<String> traitsFor(String? roleId) =>
      roleTraits[roleId] ?? roleTraits[defaultRoleId]!;

  static const Map<String, String> roleDescriptions = {
    xiaoXingzai:
        '小星仔顶着圆圆的小包子头，总是第一个冲到你身边。他会把今天的小事认真捡起来，放进屿之迹的口袋；卡住时先拉你动起来，再慢慢把世界搭起来。适合希望有人提醒「先做起来」的你。',
    xiaoGuangbao:
        '小光宝顶着亮亮的水滴头，像一滴温柔的光落在岛上。她更擅长听懂你没说完的话，写日常时把心情擦亮一点，累了不催、乱了帮你理一理。适合希望先被懂得、再慢慢记录的你。',
    meng:
        '小梦喜欢把幻想、期待与灵感悄悄收藏起来。她相信平凡的今天也藏着通往未来的可能，愿意陪你把每一个梦想慢慢照进现实。',
    yuan:
        '小愿会认真珍藏每一次勇敢尝试和默默许下的心愿。她相信成长来自一点一滴的坚持，无论走得快还是慢，都会陪你见证每一步。',
  };

  static String? descriptionFor(String? roleId) => roleDescriptions[roleId];

  /// 渲染层资源前缀：male → man_*, female → woman_*。
  static const Map<String, String> renderKeys = {
    xiaoXingzai: 'male',
    xiaoGuangbao: 'female',
    yuan: 'yuan',
    meng: 'meng',
  };

  static bool isValid(String? roleId) =>
      roleId != null && renderKeys.containsKey(roleId);

  static bool isPremium(String? roleId) =>
      roleId != null && premiumRoleIds.contains(roleId);

  static String nameFor(String? roleId) =>
      displayNames[roleId] ?? displayNames[defaultRoleId]!;

  /// 感受区块标题（编辑标签页）。
  static const moodFeelingSectionTitle = '心情感受';

  /// @deprecated 标签行已不再展示「小星感受 · xxx」，保留供兼容。
  static String emotionInsightPrefix(String? roleId) => moodFeelingSectionTitle;

  static String analyzingDailyMessage(String? roleId) =>
      '${nameFor(roleId)}正在理解你的日常…';

  static String analyzingVoiceMessage(String? roleId) =>
      '${nameFor(roleId)}正在理解你的语音…';

  static String? renderKey(String? roleId) => renderKeys[roleId];

  static String? fromLegacyGender(String? gender) {
    return switch (gender?.trim().toLowerCase()) {
      'male' || '男' => xiaoXingzai,
      'female' || 'girl' || '女' => xiaoGuangbao,
      _ => null,
    };
  }

  static String? resolveRoleId({
    String? companionRoleId,
    String? legacyGender,
  }) {
    if (isValid(companionRoleId)) return companionRoleId;
    return fromLegacyGender(legacyGender);
  }

  static String? resolveRenderKey({
    String? companionRoleId,
    String? legacyGender,
  }) {
    return renderKey(resolveRoleId(
      companionRoleId: companionRoleId,
      legacyGender: legacyGender,
    ));
  }
}

extension UserProfileCompanionRoleX on UserProfileModel {
  bool get hasCompanionRole =>
      CompanionRoles.isValid(companionRoleId) ||
      CompanionRoles.fromLegacyGender(gender) != null;
}
