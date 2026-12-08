import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/companion_roles.dart';
import '../../core/constants/story_island_size.dart';
import '../../core/constants/emotion_catalog.dart';
import '../../core/utils/moment_tags.dart';
import '../../design_system/moment_tag_chips.dart';
import '../../core/layout/app_layout.dart';
import '../../core/layout/main_shell_insets.dart';
import '../../core/models/user_companion.dart';
import '../../core/theme/app_fonts.dart';
import '../../core/theme/mood_theme.dart';
import '../../core/utils/moment_date_groups.dart';
import '../../data/models/profile_models.dart';
import '../../data/repositories/app_repository.dart';
import '../../design_system/app_feedback.dart';
import '../../design_system/island_chip.dart';
import '../../design_system/island_decorations.dart';
import '../../design_system/mood_face_icon.dart';
import '../../design_system/user_companion_view.dart';
import '../../providers/app_providers.dart';
import '../../providers/main_shell_tab_provider.dart';
import '../../providers/growth_tag_provider.dart';
import '../../providers/member_provider.dart';
import '../../providers/membership_feature_provider.dart';
import '../../providers/story_day_provider.dart';
import 'edit_moment_sheet.dart';
import 'edit_moment_tags_page.dart';
import 'moment_mood_picker.dart';
import 'moment_photo_gallery.dart';
import 'story_island_placement_sheet.dart';
import 'story_companion_floater.dart';
import 'widgets/story_voice_bubble.dart';
import '../more/widgets/more_subpage_header.dart';

Future<void> openMomentDetailPage(
  BuildContext context, {
  required DailyMomentModel moment,
}) {
  return Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => MomentDetailPage(moment: moment),
    ),
  );
}

class MomentDetailPage extends ConsumerStatefulWidget {
  const MomentDetailPage({
    super.key,
    required this.moment,
  });

  final DailyMomentModel moment;

  @override
  ConsumerState<MomentDetailPage> createState() => _MomentDetailPageState();
}

class _MomentDetailPageState extends ConsumerState<MomentDetailPage> {
  final GlobalKey<UserCompanionViewState> _companionKey = GlobalKey();
  late DailyMomentModel _moment;

  @override
  void initState() {
    super.initState();
    _moment = widget.moment;
  }

  bool get _editable => isMomentEditable(_moment);

  Future<void> _refreshMoment() async {
    await ref.read(storyDayViewProvider.notifier).refresh();
    await ref.read(todayMomentsProvider.notifier).refresh();
    if (!mounted) return;
    final view = ref.read(storyDayViewProvider).valueOrNull;
    final updated = view?.moments.where((m) => m.id == _moment.id).firstOrNull;
    if (updated != null) {
      setState(() => _moment = updated);
    }
  }

  Future<void> _openEditTags() async {
    final saved = await openEditMomentTagsPage(context, moment: _moment);
    if (saved == true && mounted) {
      await _refreshMoment();
      if (!mounted) return;
      AppFeedback.showWeak(context, '标签已更新');
    }
  }

  Future<void> _openMoodPicker() async {
    final saved = await showMomentMoodPicker(context, ref, moment: _moment);
    if (saved == true && mounted) {
      await _refreshMoment();
    }
  }

  Future<void> _openStoryIslandPicker() async {
    await ref.read(storyIslandGroupsProvider.notifier).refresh();
    final groups = ref.read(storyIslandGroupsProvider).valueOrNull ?? const [];
    if (groups.isEmpty || !mounted) return;
    final previousId = _moment.storyIslandId;
    final previousName = _moment.visualPayload['story_island_name'] as String?;
    final selectedId = await showStoryIslandPlacementSheet(
      context: context,
      moment: _moment,
      groups: groups,
    );
    if (selectedId == null || !mounted) return;
    var selectedName = '';
    for (final group in groups) {
      for (final island in group.islands) {
        if (island.id == selectedId) selectedName = island.name;
      }
    }
    final updated =
        await ref.read(momentRepositoryProvider).updateMomentStoryIsland(
              momentId: _moment.id,
              storyIslandId: selectedId,
            );
    String? categoryId;
    for (final group in groups) {
      for (final island in group.islands) {
        if (island.id == selectedId) categoryId = group.id;
      }
    }
    final assigned = momentAssignedToIsland(
      updated,
      islandId: selectedId,
      islandName: selectedName.isEmpty
          ? (updated.visualPayload['story_island_name'] as String? ?? '')
          : selectedName,
      categoryId: categoryId,
    );
    ref.read(storyDayViewProvider.notifier).replaceMoment(assigned);
    ref.read(todayMomentsProvider.notifier).replaceMoment(assigned);
    setState(() => _moment = assigned);
    final islandGrowthDelta =
        storyIslandGrowthDeltaFromPayload(assigned.visualPayload);
    ref.read(pendingStorySeedAnimationProvider.notifier).state =
        StorySeedAnimationRequest(
      momentId: _moment.id,
      fromIslandId: previousId,
      fromIslandName: previousName,
      toIslandId: selectedId,
      toIslandName: selectedName.isEmpty ? null : selectedName,
      growthDelta: islandGrowthDelta != null && islandGrowthDelta > 0
          ? islandGrowthDelta
          : null,
      growthCapped: storyIslandGrowthWasCapped(assigned.visualPayload),
    );
    await ref.read(storyIslandGroupsProvider.notifier).refresh();
    await refreshAfterMomentMutation(
      ref,
      momentDay: momentCalendarDate(assigned),
    );
    if (!mounted) return;
    final fresh = _momentFromCaches(assigned.id);
    final synced = fresh != null && fresh.storyIslandId == selectedId
        ? momentAssignedToIsland(
            fresh,
            islandId: selectedId,
            islandName: selectedName.isEmpty
                ? (fresh.visualPayload['story_island_name'] as String? ?? '')
                : selectedName,
            categoryId: categoryId,
          )
        : assigned;
    ref.read(storyDayViewProvider.notifier).replaceMoment(synced);
    ref.read(todayMomentsProvider.notifier).replaceMoment(synced);
    setState(() => _moment = synced);
    final placedName = selectedName.isEmpty
        ? '新的岛屿'
        : formatStoryIslandName(selectedName);
    AppFeedback.showWeak(
      context,
      storyIslandGrowthWasCapped(synced.visualPayload)
          ? '已放入$placedName。这座辅岛今天的成长值已到 $storyIslandDailyMomentGrowthCap 点上限，这条不会再增加成长值'
          : '已放入$placedName',
    );
  }

  DailyMomentModel? _momentFromCaches(String id) {
    final day = ref.read(storyDayViewProvider).valueOrNull?.moments;
    final fromDay = day?.where((item) => item.id == id).firstOrNull;
    if (fromDay != null) return fromDay;
    final today = ref.read(todayMomentsProvider).valueOrNull;
    return today?.where((item) => item.id == id).firstOrNull;
  }

  Future<void> _openEdit() async {
    final saved = await showEditMomentSheet(context, ref, moment: _moment);
    if (saved == true && mounted) {
      await _refreshMoment();
      if (!mounted) return;
      AppFeedback.showWeak(context, '日常已更新');
    }
  }

  @override
  Widget build(BuildContext context) {
    final companion = ref.watch(userCompanionProvider);
    final tagCatalog =
        ref.watch(growthTagCatalogProvider).valueOrNull ?? const [];
    final storyIslandGroups =
        ref.watch(storyIslandGroupsProvider).valueOrNull ?? const [];
    final storyIslandLabel =
        storyIslandDisplayLabel(_moment, groups: storyIslandGroups);
    final nickname = ref.watch(profileProvider).valueOrNull?.nickname;
    final voiceAnalyzingMessage = CompanionRoles.analyzingVoiceMessage(
      companion.companionRoleId,
    );
    final emotion = effectiveEmotionForMoment(_moment);
    // 详情背景跟这条日常当前心情走，改心情后立即换色。
    final palette = paletteForMood(emotion.id);
    final moodDisplayLabel = momentMoodDisplayLabel(_moment);
    final storyDay = momentCalendarDate(_moment);

    const companionBottomInset = 8.0;
    const companionReserve = 48.0;

    return Scaffold(
      resizeToAvoidBottomInset: !ref.watch(storyComposerOpenProvider),
      body: IslandScaffold(
        palette: palette,
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              MoreSubpageHeader(
                title: '日常详情',
                onBack: () => Navigator.of(context).maybePop(),
                actions: [
                  if (_editable)
                    TextButton.icon(
                      onPressed: _openEdit,
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      label: const Text('编辑'),
                      style: TextButton.styleFrom(
                        foregroundColor: palette.accent,
                      ),
                    ),
                ],
              ),
              Expanded(
                child: Stack(
                  children: [
                    ListView(
                      physics: const AlwaysScrollableScrollPhysics(
                        parent: BouncingScrollPhysics(),
                      ),
                      padding: EdgeInsets.fromLTRB(
                        AppLayout.pageHorizontal,
                        8,
                        AppLayout.pageHorizontal,
                        MainShellInsets.bottom(context) + companionReserve,
                      ),
                      children: [
                        _MoodMetaRow(
                          emotion: emotion,
                          displayLabel: moodDisplayLabel,
                          palette: palette,
                          gender: companion.gender,
                        ),
                        const SizedBox(height: 10),
                        MomentTagChipRow(
                          moment: _moment,
                          palette: palette,
                          catalog: tagCatalog,
                          maxSecondary: 6,
                          hidePrimary: false,
                        ),
                        const SizedBox(height: 10),
                        _StoryIslandStorageRow(
                          label: storyIslandLabel,
                          palette: palette,
                          editable: _editable,
                          onTap: _editable ? _openStoryIslandPicker : null,
                        ),
                        if (_editable) ...[
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              TextButton.icon(
                                onPressed: _openEditTags,
                                icon: const Icon(Icons.sell_outlined, size: 18),
                                label: const Text('编辑标签'),
                                style: TextButton.styleFrom(
                                  foregroundColor: palette.accent,
                                  textStyle: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              TextButton.icon(
                                onPressed: _openMoodPicker,
                                icon: const Icon(
                                  Icons.mood_outlined,
                                  size: 18,
                                ),
                                label: const Text('修改心情感受'),
                                style: TextButton.styleFrom(
                                  foregroundColor: palette.accent,
                                  textStyle: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                        if (_moment.photos.isNotEmpty) ...[
                          const SizedBox(height: 14),
                          MomentPhotoThumbnailStrip(photos: _moment.photos),
                        ],
                        const SizedBox(height: 20),
                        _StoryBodyCard(
                          palette: palette,
                          moment: _moment,
                          voiceAnalyzingMessage: voiceAnalyzingMessage,
                        ),
                        const SizedBox(height: 20),
                        _RecordMetaRow(
                          palette: palette,
                          storyDayLabel: formatMomentDateLabel(storyDay),
                          recordTime: formatMomentRecordTime(_moment),
                        ),
                        if (_editable) ...[
                          const SizedBox(height: 24),
                          IslandPrimaryAction(
                            label: '编辑这条日常',
                            palette: palette,
                            onPressed: _openEdit,
                          ),
                          const SizedBox(height: 16),
                        ],
                      ],
                    ),
                    Positioned(
                      right: AppLayout.pageHorizontal,
                      bottom: companionBottomInset,
                      child: StoryCompanionFloater(
                        palette: palette,
                        companionKey: _companionKey,
                        companion: companion,
                        story: CompanionStoryContext.fromMoment(_moment),
                        size: 120,
                        expandedSize: 188,
                        summaryLines: _moment.storySummaryLinesFor(nickname),
                        blockedDialogueText: '每日仅支持一篇日常互动哦，如需更多请开通 VIP',
                        onMoodEdit: _editable ? _openMoodPicker : null,
                        onDialogueRequest: () async {
                          if (ref.read(isVipProvider)) return true;
                          final recent = ref
                                  .read(recentStoryMomentsProvider)
                                  .valueOrNull ??
                              const [];
                          final dayMoments = ref
                                  .read(storyDayViewProvider)
                                  .valueOrNull
                                  ?.moments ??
                              const [];
                          final pool = recent.isNotEmpty ? recent : dayMoments;
                          if (canUseFreeCompanionDialogue(
                            moment: _moment,
                            recentMoments: pool,
                          )) {
                            return true;
                          }
                          return false;
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StoryIslandStorageRow extends StatelessWidget {
  const _StoryIslandStorageRow({
    required this.label,
    required this.palette,
    required this.editable,
    this.onTap,
  });

  final String label;
  final MoodPalette palette;
  final bool editable;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final content = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          Icons.landscape_rounded,
          size: 18,
          color: palette.accent,
        ),
        const SizedBox(width: 6),
        Text(
          '存放岛屿：$label',
          style: TextStyle(
            color: palette.primary,
            fontSize: 14,
            fontWeight: FontWeight.w800,
          ),
        ),
        if (editable) ...[
          const SizedBox(width: 2),
          Icon(
            Icons.chevron_right_rounded,
            size: 20,
            color: palette.accent,
          ),
        ],
      ],
    );

    final chip = DecoratedBox(
      decoration: BoxDecoration(
        color: palette.accent.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: palette.accent.withValues(alpha: 0.32)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: content,
      ),
    );

    if (!editable || onTap == null) {
      return Align(alignment: Alignment.centerLeft, child: chip);
    }

    return Align(
      alignment: Alignment.centerLeft,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: chip,
        ),
      ),
    );
  }
}

class _MoodMetaRow extends StatelessWidget {
  const _MoodMetaRow({
    required this.emotion,
    required this.displayLabel,
    required this.palette,
    this.gender,
  });

  final EmotionDefinition emotion;
  final String displayLabel;
  final MoodPalette palette;
  final String? gender;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 28,
          height: 28,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: emotion.color.withValues(alpha: 0.12),
          ),
          child: MoodFaceIcon(
            type: emotion.faceType,
            color: emotion.color,
            size: 28,
            strokeWidth: 2,
            moodId: emotion.id,
            gender: gender,
          ),
        ),
        const SizedBox(width: 8),
        Text(
          '感受 · $displayLabel',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: emotion.color,
          ),
        ),
      ],
    );
  }
}

class _StoryBodyCard extends StatelessWidget {
  const _StoryBodyCard({
    required this.palette,
    required this.moment,
    required this.voiceAnalyzingMessage,
  });

  final MoodPalette palette;
  final DailyMomentModel moment;
  final String voiceAnalyzingMessage;

  @override
  Widget build(BuildContext context) {
    final note = moment.note?.trim();
    final hasNote = note != null && note.isNotEmpty;
    final hasVoice = moment.isVoice &&
        moment.voiceUrl != null &&
        moment.voiceDuration != null;

    return Container(
      padding: const EdgeInsets.fromLTRB(22, 22, 22, 24),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        color: palette.card.withValues(alpha: 0.96),
        border: Border.all(color: Colors.white.withValues(alpha: 0.75)),
        boxShadow: [
          BoxShadow(
            color: palette.accent.withValues(alpha: 0.1),
            blurRadius: 28,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '我的记录',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              letterSpacing: 1.2,
              color: palette.accent.withValues(alpha: 0.75),
            ),
          ),
          const SizedBox(height: 12),
          if (hasVoice) ...[
            StoryVoiceBubble(
              key: ValueKey(moment.voiceUrl ?? moment.id),
              voiceUrl: moment.voiceUrl!,
              durationSec: moment.voiceDuration!,
              accentColor: palette.accent,
              expanded: true,
            ),
            if (moment.speechText != null &&
                moment.speechText!.trim().isNotEmpty) ...[
              const SizedBox(height: 12),
              _MomentRecordParagraphs(
                text: moment.speechText!.trim(),
                style: appTextStyle(
                  fontSize: 16,
                  height: 1.65,
                  color: const Color(0xFF4A3F36),
                  fontWeight: FontWeight.w500,
                ),
              ),
            ] else if (moment.speechStatus == 'pending') ...[
              const SizedBox(height: 12),
              Text(
                voiceAnalyzingMessage,
                style: appTextStyle(
                  fontSize: 13,
                  color: palette.primary.withValues(alpha: 0.55),
                ),
              ),
            ],
          ] else if (hasNote)
            _MomentRecordParagraphs(
              text: note,
              style: appTextStyle(
                fontSize: 18,
                height: 1.7,
                color: const Color(0xFF4A3F36),
                fontWeight: FontWeight.w500,
              ),
            )
          else
            Text(
              '这一刻没有写下文字，但心情已经被小岛记住了。',
              style: appTextStyle(
                fontSize: 16,
                height: 1.6,
                color: palette.primary.withValues(alpha: 0.45),
                fontStyle: FontStyle.italic,
              ),
            ),
        ],
      ),
    );
  }
}

/// 记录按换行拆成段落。连续空行并成一段间距。
List<String> momentRecordParagraphs(String raw) {
  return raw
      .replaceAll('\r\n', '\n')
      .split(RegExp(r'\n+'))
      .map((line) => line.trim())
      .where((line) => line.isNotEmpty)
      .toList();
}

class _MomentRecordParagraphs extends StatelessWidget {
  const _MomentRecordParagraphs({
    required this.text,
    required this.style,
  });

  final String text;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final lines = momentRecordParagraphs(text);
    if (lines.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < lines.length; i++) ...[
          if (i > 0) const SizedBox(height: 12),
          SelectableText(lines[i], style: style),
        ],
      ],
    );
  }
}

class _RecordMetaRow extends StatelessWidget {
  const _RecordMetaRow({
    required this.palette,
    required this.storyDayLabel,
    required this.recordTime,
  });

  final MoodPalette palette;
  final String storyDayLabel;
  final String recordTime;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(
          Icons.schedule_rounded,
          size: 15,
          color: palette.primary.withValues(alpha: 0.45),
        ),
        const SizedBox(width: 6),
        Text(
          '$storyDayLabel · $recordTime',
          style: TextStyle(
            fontSize: 13,
            color: palette.primary.withValues(alpha: 0.55),
          ),
        ),
      ],
    );
  }
}
