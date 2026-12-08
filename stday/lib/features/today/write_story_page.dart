import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/achievement/growth_reward_actions.dart';
import '../../core/audio/app_audio_assets.dart';
import '../../core/constants/moment_limits.dart';
import '../../core/constants/story_island_size.dart';
import '../../core/constants/companion_roles.dart';
import '../../core/l10n/l10n_extension.dart';
import '../../core/l10n/locale_controller.dart';
import '../../core/theme/mood_theme.dart';
import '../../core/sync/client_event_id.dart';
import '../../core/voice/story_voice_recorder.dart';
import '../../core/voice/voice_file_io_export.dart';
import '../../data/models/profile_models.dart';
import '../../data/repositories/app_repository.dart';
import '../../design_system/app_feedback.dart';
import '../../design_system/pressable_feedback.dart';
import '../shared/widgets/mood_companion_loading.dart';
import '../../island/providers/growth_summary_provider.dart';
import '../../providers/app_providers.dart';
import '../../providers/app_audio_provider.dart';
import '../../providers/main_shell_tab_provider.dart';
import '../../providers/mood_report_check_in_provider.dart';
import '../../providers/mood_status_provider.dart';
import '../../providers/story_day_provider.dart';
import '../../providers/member_provider.dart';
import '../../core/membership/vip_guard.dart';
import '../../core/utils/moment_date_groups.dart';
import 'moment_form_widgets.dart';
import 'moment_photo_section.dart';
import 'story_island_placement_sheet.dart';
import 'widgets/story_voice_bubble.dart';
import 'widgets/story_voice_input_panel.dart';
import 'voice_analysis_poll.dart';
import 'write_story_draft_store.dart';

enum StoryInputMode { text, voice }

const _collapsedSheetFactor = 0.16;
const _maxSheetHeightFactor = 0.92;

/// 键盘弹出时，输入框会让外层滚动把整张面板顶出屏幕，只剩底色。
/// 关掉隐式滚动后，光标对齐不再带动这张面板。
class _KeepSheetScrollPhysics extends ClampingScrollPhysics {
  const _KeepSheetScrollPhysics({super.parent});

  @override
  bool get allowImplicitScrolling => false;

  @override
  _KeepSheetScrollPhysics applyTo(ScrollPhysics? ancestor) {
    return _KeepSheetScrollPhysics(parent: buildParent(ancestor));
  }
}

Future<bool?> showWriteStoryPage(
  BuildContext context,
  WidgetRef ref, {
  DailyMomentModel? editing,
  DateTime? targetDay,
  String? forcedStoryIslandId,
  String? forcedStoryIslandName,
}) {
  return Navigator.of(context).push<bool>(
    PageRouteBuilder<bool>(
      opaque: false,
      transitionDuration: const Duration(milliseconds: 420),
      pageBuilder: (_, __, ___) => WriteStoryPage(
        editing: editing,
        targetDay: targetDay,
        forcedStoryIslandId: forcedStoryIslandId,
        forcedStoryIslandName: forcedStoryIslandName,
      ),
      transitionsBuilder: (_, animation, __, child) {
        return FadeTransition(
          opacity:
              CurvedAnimation(parent: animation, curve: Curves.easeOutCubic),
          child: child,
        );
      },
    ),
  );
}

class WriteStoryPage extends ConsumerStatefulWidget {
  const WriteStoryPage({
    super.key,
    this.editing,
    this.targetDay,
    this.forcedStoryIslandId,
    this.forcedStoryIslandName,
  });

  final DailyMomentModel? editing;
  final DateTime? targetDay;
  final String? forcedStoryIslandId;
  final String? forcedStoryIslandName;

  @override
  ConsumerState<WriteStoryPage> createState() => _WriteStoryPageState();
}

class _WriteStoryPageState extends ConsumerState<WriteStoryPage> {
  final _noteCtrl = TextEditingController();
  final _sheetController = DraggableScrollableController();
  final _sheetPinnedKey = GlobalKey();
  final _sheetContentKey = GlobalKey();
  final _sheetFooterKey = GlobalKey();
  bool _submitting = false;
  bool _exitHandled = false;
  bool _submittedSuccessfully = false;
  double _sheetExtent = _maxSheetHeightFactor;
  bool _fittedSheet = false;
  // 已经铺进面板底部的键盘高度。比系统 inset 晚一帧，等面板先长高再让位，避免挤爆。
  double _appliedKeyboard = 0;
  double _trackedKeyboard = 0;
  ScrollController? _sheetScroll;
  bool _keyboardSyncScheduled = false;
  StateController<bool>? _composerOpen;
  String _placeholder = '';
  Timer? _placeholderTimer;
  List<MomentPhotoDraft> _photos = const [];
  final Set<String> _removedPhotoIds = {};
  StoryInputMode _inputMode = StoryInputMode.text;
  String? _uploadStatus;
  VoiceRecordingResult? _pendingVoice;

  static const _onSurface = Color(0xFF3D3229);
  static const _onSurfaceVariant = Color(0xFF8C7B6B);

  bool get _isPastEntry {
    if (widget.editing != null) {
      return !isCalendarToday(momentCalendarDate(widget.editing!));
    }
    final day = widget.targetDay;
    if (day == null) return false;
    return !isCalendarToday(calendarDate(day));
  }

  String _entryCopy(String text) {
    if (!_isPastEntry) return text;
    if (text.contains('今天')) return text.replaceAll('今天', '过去');
    return text.replaceAll(
        RegExp(r'\btoday\b', caseSensitive: false), 'that day');
  }

  List<String> _storyPlaceholders(AppLocalizations l10n) => [
        _entryCopy(l10n.storyPlaceholder1),
        _entryCopy(l10n.storyPlaceholder2),
        _entryCopy(l10n.storyPlaceholder3),
        _entryCopy(l10n.storyPlaceholder4),
        _entryCopy(l10n.storyPlaceholder5),
      ];

  @override
  void initState() {
    super.initState();
    final editing = widget.editing;
    if (editing?.note != null) {
      _noteCtrl.text = editing!.note!;
    }
    if (editing?.isVoice == true) {
      _inputMode = StoryInputMode.voice;
    }
    if (editing != null) {
      _photos = editing.photos.map(MomentPhotoDraft.fromModel).toList();
    } else {
      final draft = WriteStoryDraftStore.peek();
      if (draft != null) {
        _noteCtrl.text = draft.note;
        _photos = draft.photos;
      }
    }
    _noteCtrl.addListener(_onNoteChanged);
    _placeholderTimer = Timer.periodic(const Duration(seconds: 4), (_) {
      if (!mounted || _noteCtrl.text.isNotEmpty) return;
      final items = _storyPlaceholders(context.l10n);
      setState(() {
        _placeholder = items[Random().nextInt(items.length)];
      });
    });
    _composerOpen = ref.read(storyComposerOpenProvider.notifier);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _composerOpen?.state = true;
      final items = _storyPlaceholders(context.l10n);
      setState(() => _placeholder = items.first);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    if ((keyboard - _trackedKeyboard).abs() < 1) return;
    _trackedKeyboard = keyboard;
    // 收起键盘时先去掉底部占位，面板高度在下一帧收回。
    if (keyboard <= 0) _appliedKeyboard = 0;
    _queueKeyboardSync();
  }

  void _queueKeyboardSync() {
    if (_keyboardSyncScheduled) return;
    _keyboardSyncScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _keyboardSyncScheduled = false;
      if (!mounted) return;
      _syncSheetToKeyboard();
    });
  }

  /// 键盘盖住屏幕底部时，把面板加高同样的一段，按钮和正文留在键盘上方。
  /// 外层页面不再缩小，所以这里只动这张面板。
  void _syncSheetToKeyboard() {
    final media = MediaQuery.of(context);
    final keyboard = media.viewInsets.bottom;
    final parent = media.size.height - media.padding.top;
    if (_sheetController.isAttached && parent > 0) {
      if (keyboard > 0) {
        final oldPad = 16 + media.padding.bottom;
        final newPad = keyboard + 12;
        final delta = max(0.0, newPad - oldPad);
        final target = (_sheetExtent + delta / parent).clamp(
          _collapsedSheetFactor,
          1.0,
        );
        _sheetController.jumpTo(target);
      } else {
        _sheetController.jumpTo(
          _sheetExtent.clamp(_collapsedSheetFactor, 1.0),
        );
      }
    }
    if ((keyboard - _appliedKeyboard).abs() >= 1 && mounted) {
      setState(() => _appliedKeyboard = keyboard);
    }
    if (keyboard > 0) _scheduleSheetFit(forKeyboard: true);
  }

  void _releaseComposer() {
    final composer = _composerOpen;
    _composerOpen = null;
    if (composer == null) return;
    void apply() {
      try {
        composer.state = false;
      } catch (_) {}
    }

    // 手指拖动收起时，卸载发生在布局阶段，这时直接改 provider 会打断构建。
    if (WidgetsBinding.instance.schedulerPhase == SchedulerPhase.idle) {
      apply();
    } else {
      Future.microtask(apply);
    }
  }

  @override
  void dispose() {
    _placeholderTimer?.cancel();
    _sheetController.dispose();
    _releaseComposer();
    if (_pendingVoice != null) {
      unawaited(deleteVoiceFile(_pendingVoice!.path));
    }
    if (!_exitHandled &&
        !_submittedSuccessfully &&
        widget.editing == null &&
        !_submitting) {
      _persistDraftIfNeeded();
    }
    _noteCtrl.dispose();
    super.dispose();
  }

  void _onNoteChanged() {
    if (!mounted) return;
    // 正文变长后重新贴合面板。锁死第一次测量会把后半段裁掉。
    _fittedSheet = false;
    setState(() {});
    _scheduleSheetFit(forKeyboard: _trackedKeyboard > 0);
    _revealNoteEndIfTyping();
  }

  /// 正在文末输入时，把正文滚进可视区。面板本身不再被顶出屏幕。
  void _revealNoteEndIfTyping() {
    final selection = _noteCtrl.selection;
    if (!selection.isValid || selection.extentOffset < _noteCtrl.text.length) {
      return;
    }
    if (_trackedKeyboard <= 0) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final controller = _sheetScroll;
      if (!mounted || controller == null || !controller.hasClients) return;
      final position = controller.position;
      if (!position.hasContentDimensions || position.maxScrollExtent <= 24) {
        return;
      }
      final target = position.maxScrollExtent;
      if (position.pixels >= target - 8) return;
      position.animateTo(
        target,
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOut,
      );
    });
  }

  bool get _hasInput => _noteCtrl.text.trim().isNotEmpty || _photos.isNotEmpty;

  bool get _canSubmit =>
      !_submitting &&
      _inputMode == StoryInputMode.text &&
      _hasInput &&
      _noteCtrl.text.trim().length <= momentNoteMaxLength;

  void _persistDraftIfNeeded() {
    if (widget.editing != null) return;
    if (_hasInput) {
      WriteStoryDraftStore.save(note: _noteCtrl.text, photos: _photos);
    } else {
      WriteStoryDraftStore.clear();
    }
  }

  void _closeSheet({bool persistDraft = true}) {
    if (_exitHandled || !mounted) return;
    _exitHandled = true;
    if (persistDraft && widget.editing == null) {
      _persistDraftIfNeeded();
    }
    Navigator.of(context).maybePop();
  }

  double _boxHeight(GlobalKey key) {
    final box = key.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return 0;
    return box.size.height;
  }

  void _animateSheetTo(double factor) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_sheetController.isAttached) return;
      final target = factor.clamp(_collapsedSheetFactor, 1.0);
      if ((_sheetController.size - target).abs() < 0.015) return;
      _sheetController.animateTo(
        target,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
      );
    });
  }

  void _fitSheetToContent(
    double parentHeight, {
    required bool forKeyboard,
  }) {
    if (!mounted || _submitting || parentHeight <= 0) return;
    if (!forKeyboard && _fittedSheet) return;

    final pinnedH = _boxHeight(_sheetPinnedKey);
    final secondaryH = _boxHeight(_sheetContentKey);
    final footerH = _boxHeight(_sheetFooterKey);
    // 钉住区尚未完成布局时先别定高度，避免量到 0 后锁死。
    if (pinnedH <= 0) return;

    final contentHeight = pinnedH + secondaryH + footerH;
    final maxFactor = forKeyboard ? 1.0 : _maxSheetHeightFactor;
    final factor = (contentHeight / parentHeight).clamp(
      _collapsedSheetFactor + 0.08,
      maxFactor,
    );

    if (forKeyboard) {
      // 键盘场景只临时抬高，不覆盖内容贴合高度。
      if (_sheetController.isAttached &&
          _sheetController.size + 0.02 < factor) {
        _sheetController.jumpTo(factor);
      }
      return;
    }

    _fittedSheet = true;
    if ((_sheetExtent - factor).abs() < 0.015) {
      _animateSheetTo(factor);
    } else {
      setState(() => _sheetExtent = factor);
      _animateSheetTo(factor);
    }
    // 长正文会在下一帧才撑开输入框，再量一次，避免面板停在偏矮高度。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _submitting) return;
      final again = _boxHeight(_sheetPinnedKey) +
          _boxHeight(_sheetContentKey) +
          _boxHeight(_sheetFooterKey);
      if (again <= 0) return;
      final next = (again / parentHeight).clamp(
        _collapsedSheetFactor + 0.08,
        maxFactor,
      );
      if ((next - _sheetExtent).abs() <= 0.02) return;
      _fittedSheet = false;
      _fitSheetToContent(parentHeight, forKeyboard: false);
    });
  }

  void _scheduleSheetFit({required bool forKeyboard}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final media = MediaQuery.of(context);
      final parentHeight = media.size.height - media.padding.top;
      _fitSheetToContent(parentHeight, forKeyboard: forKeyboard);
    });
  }

  bool _onSheetScroll(ScrollNotification notification) {
    if (_submitting || !_sheetController.isAttached) return false;
    if (notification is ScrollEndNotification) {
      _closeIfDraggedAway();
    }
    return false;
  }

  bool _onSheetExtent(DraggableScrollableNotification notification) {
    if (notification.extent > 0.02) return false;
    _closeIfDraggedAway();
    return false;
  }

  void _closeIfDraggedAway() {
    if (_submitting || _exitHandled || !_sheetController.isAttached) return;
    if (_sheetController.size > 0.02) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _exitHandled || _submitting) return;
      if (!_sheetController.isAttached || _sheetController.size > 0.02) return;
      _closeSheet(persistDraft: true);
    });
  }

  void _onScrimTap() {
    if (_submitting) return;
    final focusScope = FocusScope.of(context);
    if (focusScope.hasFocus) {
      focusScope.unfocus();
      return;
    }
    _closeSheet(persistDraft: true);
  }

  void _onVoiceRecorded(VoiceRecordingResult recording) {
    final previous = _pendingVoice;
    setState(() {
      _pendingVoice = recording;
      _fittedSheet = false;
    });
    _scheduleSheetFit(forKeyboard: false);
    if (previous != null && previous.path != recording.path) {
      unawaited(deleteVoiceFile(previous.path));
    }
  }

  void _syncDailyMoodReportSilently() {
    if (_isPastEntry) return;
    unawaited(
      ref.read(moodRepositoryProvider).uploadDailyMoodReport().then((_) {
        ref.invalidate(moodReportCheckInProvider);
        ref.invalidate(moodStatusViewProvider);
        ref.invalidate(growthSummaryProvider);
      }).catchError((_) {}),
    );
  }

  void _onPhotosChanged(List<MomentPhotoDraft> next) {
    final removedRemote = _photos
        .where((p) => !p.isLocal && p.id != null)
        .where((p) => !next.any((n) => n.id == p.id))
        .map((p) => p.id!);
    _fittedSheet = false;
    setState(() {
      _removedPhotoIds.addAll(removedRemote);
      _photos = next;
    });
    _scheduleSheetFit(forKeyboard: _trackedKeyboard > 0);
  }

  Future<void> _syncPhotos(String momentId, MomentRepository repo) async {
    for (final photoId in _removedPhotoIds) {
      await repo.deleteMomentPhoto(momentId: momentId, photoId: photoId);
    }
    for (final draft in _photos.where((p) => p.isLocal)) {
      await repo.uploadMomentPhoto(momentId: momentId, file: draft.file!);
    }
  }

  String _voiceAnalyzingMessage() {
    final roleId = ref.read(profileProvider).valueOrNull?.companionRoleId;
    return CompanionRoles.analyzingVoiceMessage(roleId);
  }

  Future<void> _confirmVoiceUpload() async {
    final pending = _pendingVoice;
    if (pending == null || _submitting) return;
    if (widget.editing != null) {
      await _replaceVoice(pending);
    } else {
      await _submitVoice(pending);
    }
  }

  Future<void> _refreshAfterMomentSaved({DateTime? targetDay}) async {
    final editingDay =
        widget.editing != null ? momentCalendarDate(widget.editing!) : null;
    await refreshAfterMomentMutation(
      ref,
      momentDay: targetDay != null ? calendarDate(targetDay) : editingDay,
    );
  }

  Future<void> _replaceVoice(VoiceRecordingResult recording) async {
    final editing = widget.editing;
    if (_submitting || editing == null || !editing.isVoice) return;
    setState(() {
      _submitting = true;
      _uploadStatus = context.l10n.storyVoiceUploading;
    });
    try {
      final repo = ref.read(momentRepositoryProvider);
      final moment = await repo.replaceVoiceMoment(
        id: editing.id,
        filePath: recording.path,
        voiceDuration: recording.durationSec,
      );
      if (mounted) {
        setState(() => _uploadStatus = _voiceAnalyzingMessage());
      }
      await waitForVoiceMomentAnalysis(
        ref,
        moment.id,
        momentDate: moment.momentDate,
      );
      String? photoWarning;
      try {
        await _syncPhotos(moment.id, repo);
      } catch (e) {
        if (mounted) {
          photoWarning = context.l10n.storySavedPhotoUploadFailed(e.toString());
        }
      }
      await deleteVoiceFile(recording.path);
      if (mounted) setState(() => _pendingVoice = null);
      if (!mounted) return;
      await _refreshAfterMomentSaved(
        targetDay: momentCalendarDate(editing),
      );
      _syncDailyMoodReportSilently();
      _submittedSuccessfully = true;
      _exitHandled = true;
      if (photoWarning != null && mounted) {
        AppFeedback.showWeak(context, photoWarning);
      }
      if (mounted) {
        AppFeedback.showWeak(context, context.l10n.storyVoiceSaved);
        Navigator.of(context).pop(true);
      }
    } catch (e) {
      if (mounted) {
        AppFeedback.showWeak(context, context.l10n.saveFailed(e.toString()));
      }
    } finally {
      if (mounted) {
        setState(() {
          _submitting = false;
          _uploadStatus = null;
        });
      }
    }
  }

  Future<void> _submitVoice(VoiceRecordingResult recording) async {
    if (_submitting || widget.editing != null) return;
    setState(() {
      _submitting = true;
      _uploadStatus = context.l10n.storyVoiceUploading;
    });
    try {
      final repo = ref.read(momentRepositoryProvider);
      final targetDay =
          widget.targetDay != null ? calendarDate(widget.targetDay!) : null;
      final moment = await repo.createVoiceMoment(
        filePath: recording.path,
        voiceDuration: recording.durationSec,
        clientEventId: ClientEventId.next('daily-moment-voice'),
        momentDate: targetDay,
      );
      if (mounted) {
        setState(() => _uploadStatus = _voiceAnalyzingMessage());
      }
      final analyzedMoment = await waitForVoiceMomentAnalysis(
            ref,
            moment.id,
            momentDate: moment.momentDate,
          ) ??
          moment;
      String? photoWarning;
      try {
        await _syncPhotos(moment.id, repo);
      } catch (e) {
        if (mounted) {
          photoWarning = context.l10n.storySavedPhotoUploadFailed(e.toString());
        }
      }
      await deleteVoiceFile(recording.path);
      if (mounted) setState(() => _pendingVoice = null);
      if (!mounted) return;
      await _refreshAfterMomentSaved(targetDay: widget.targetDay);
      _syncDailyMoodReportSilently();
      await _handleStoryIslandPlacementAfterCreate(analyzedMoment);
      _submittedSuccessfully = true;
      _exitHandled = true;
      WriteStoryDraftStore.clear();
      if (photoWarning != null && mounted) {
        AppFeedback.showWeak(context, photoWarning);
      }
      if (mounted) {
        AppFeedback.showWeak(context, context.l10n.storyVoiceSaved);
        Navigator.of(context).pop(true);
      }
    } catch (e) {
      if (mounted) {
        AppFeedback.showWeak(context, context.l10n.saveFailed(e.toString()));
      }
    } finally {
      if (mounted) {
        setState(() {
          _submitting = false;
          _uploadStatus = null;
        });
      }
    }
  }

  Future<void> _selectInputMode(StoryInputMode mode) async {
    if (_submitting || widget.editing != null || _inputMode == mode) return;
    if (mode == StoryInputMode.text) {
      setState(() {
        _inputMode = StoryInputMode.text;
        _fittedSheet = false;
      });
      _scheduleSheetFit(forKeyboard: false);
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    if (!ref.read(isVipProvider)) {
      await showVipRequiredDialog(
        context,
        message: '语音记录日常需要开通 VIP',
      );
      return;
    }
    final recorder = StoryVoiceRecorder();
    final granted = await recorder.ensurePermission(
      onMessage: (message) {
        if (!mounted) return;
        AppFeedback.showWeak(context, message);
      },
    );
    await recorder.dispose();
    if (!granted || !mounted) return;
    setState(() {
      _inputMode = StoryInputMode.voice;
      _fittedSheet = false;
    });
    _scheduleSheetFit(forKeyboard: false);
  }

  Future<void> _submit() async {
    if (!_canSubmit) return;
    final trimmed = _noteCtrl.text.trim();
    final note = trimmed.isNotEmpty ? trimmed : context.l10n.storyPhotoOnlyNote;
    setState(() => _submitting = true);
    try {
      final repo = ref.read(momentRepositoryProvider);
      late final DailyMomentModel moment;
      if (widget.editing != null) {
        moment = await repo.updateMoment(id: widget.editing!.id, note: note);
      } else {
        final targetDay =
            widget.targetDay != null ? calendarDate(widget.targetDay!) : null;
        moment = await repo.createMoment(
          note: note,
          clientEventId: ClientEventId.next('daily-moment'),
          momentDate: targetDay,
        );
      }
      String? photoWarning;
      try {
        await _syncPhotos(moment.id, repo);
      } catch (e) {
        if (mounted) {
          photoWarning = context.l10n.storySavedPhotoUploadFailed(e.toString());
        }
      }
      if (!mounted) return;
      await _refreshAfterMomentSaved(targetDay: widget.targetDay);
      _syncDailyMoodReportSilently();
      await _handleStoryIslandPlacementAfterCreate(moment);
      _submittedSuccessfully = true;
      _exitHandled = true;
      WriteStoryDraftStore.clear();
      _noteCtrl.clear();
      _photos = const [];
      if (photoWarning != null && mounted) {
        AppFeedback.showWeak(context, photoWarning);
      }
      await ref.read(appAudioControllerProvider).playSfx(AppSfx.momentSaved);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        AppFeedback.showWeak(context, context.l10n.saveFailed(e.toString()));
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _confirmStoryIslandPlacement(DailyMomentModel moment) async {
    try {
      await ref.read(storyIslandGroupsProvider.notifier).refresh();
      ref.invalidate(growthSummaryProvider);
      ref.read(growthMainIslandProvider.notifier).refresh();
      final groups =
          ref.read(storyIslandGroupsProvider).valueOrNull ?? const [];
      final growthMainIsland = ref.read(growthMainIslandProvider).valueOrNull ??
          await ref.read(storyIslandRepositoryProvider).fetchGrowthMainIsland();
      if (!mounted) return;
      final selectedId = await showStoryIslandPlacementSheet(
        context: context,
        moment: moment,
        groups: groups,
        growthMainIsland: growthMainIsland,
      );
      if (selectedId == null || !mounted) return;
      final growthBefore = ref.read(growthSummaryProvider).valueOrNull;
      final previousId = moment.storyIslandId;
      var selectedIslandName = '';
      if (growthMainIsland.id == selectedId) {
        selectedIslandName = growthMainIsland.name;
      }
      for (final group in groups) {
        for (final island in group.islands) {
          if (island.id == selectedId) {
            selectedIslandName = island.name;
          }
        }
      }
      final placed =
          await ref.read(momentRepositoryProvider).updateMomentStoryIsland(
                momentId: moment.id,
                storyIslandId: selectedId,
              );
      final growthCapped = storyIslandGrowthWasCapped(placed.visualPayload);
      final islandGrowthDelta =
          storyIslandGrowthDeltaFromPayload(placed.visualPayload);
      final placedOnMainIsland = growthMainIsland.id == selectedId;
      await _refreshAfterMomentSaved(targetDay: widget.targetDay);
      await ref.read(storyIslandGroupsProvider.notifier).refresh();
      ref.invalidate(growthSummaryProvider);
      ref.read(growthMainIslandProvider.notifier).refresh();
      if (placedOnMainIsland && mounted) {
        await showGrowthRewardsAfterAction(
          context,
          ref,
          before: growthBefore,
        );
      }
      ref.read(pendingStorySeedAnimationProvider.notifier).state =
          StorySeedAnimationRequest(
        momentId: moment.id,
        fromIslandId: previousId,
        toIslandId: selectedId,
        toIslandName: selectedIslandName.isEmpty ? null : selectedIslandName,
        growthDelta: islandGrowthDelta != null && islandGrowthDelta > 0
            ? islandGrowthDelta
            : null,
        growthCapped: growthCapped,
      );
      if (mounted) context.go('/island');
    } catch (_) {
      // 岛屿归属失败不阻断日常保存，用户之后仍可从岛屿页整理。
    }
  }

  Future<void> _handleStoryIslandPlacementAfterCreate(
    DailyMomentModel moment,
  ) async {
    if (widget.editing != null) return;
    final forcedId = widget.forcedStoryIslandId;
    if (forcedId == null || forcedId.isEmpty) {
      await _confirmStoryIslandPlacement(moment);
      return;
    }
    try {
      final previousId = moment.storyIslandId;
      final placed =
          await ref.read(momentRepositoryProvider).updateMomentStoryIsland(
                momentId: moment.id,
                storyIslandId: forcedId,
              );
      final growthCapped = storyIslandGrowthWasCapped(placed.visualPayload);
      final islandGrowthDelta =
          storyIslandGrowthDeltaFromPayload(placed.visualPayload);
      await _refreshAfterMomentSaved(targetDay: widget.targetDay);
      await ref.read(storyIslandGroupsProvider.notifier).refresh();
      ref.invalidate(growthSummaryProvider);
      ref.read(growthMainIslandProvider.notifier).refresh();
      ref.read(pendingStorySeedAnimationProvider.notifier).state =
          StorySeedAnimationRequest(
        momentId: moment.id,
        fromIslandId: previousId,
        toIslandId: forcedId,
        toIslandName: widget.forcedStoryIslandName,
        growthDelta: islandGrowthDelta != null && islandGrowthDelta > 0
            ? islandGrowthDelta
            : null,
        growthCapped: growthCapped,
      );
    } catch (_) {
      // 强制归属失败不阻断日常保存，避免用户内容丢失。
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = ref.watch(moodPaletteProvider);
    final l10n = context.l10n;
    final companionRoleId =
        ref.watch(profileProvider).valueOrNull?.companionRoleId;
    final waitingMessage =
        _uploadStatus ?? CompanionRoles.analyzingDailyMessage(companionRoleId);
    final remote =
        ref.watch(localeControllerProvider).valueOrNull?.remoteOverrides ?? {};
    String t(String key, String Function() fallback) {
      final value = remote[key];
      if (value != null && value.trim().isNotEmpty) return value;
      return fallback();
    }

    final media = MediaQuery.of(context);
    final keyboard = media.viewInsets.bottom;
    final safeBottom = media.padding.bottom;
    // 占位跟在面板加高之后，按钮才不会被键盘盖住，也不会先把正文挤出屏幕。
    final sheetBottomPad =
        _appliedKeyboard > 0 ? _appliedKeyboard + 12 : 16.0 + safeBottom;
    final sheetParentHeight = media.size.height - media.padding.top;
    final sheetExtent = _sheetExtent;
    // 上限固定。贴合高度若同时充当上限，正文变长后就无法再滚动。
    final maxChildSize = keyboard > 0 ? 1.0 : _maxSheetHeightFactor;
    final initialSize =
        sheetExtent.clamp(_collapsedSheetFactor, maxChildSize);

    return Scaffold(
      backgroundColor: Colors.transparent,
      resizeToAvoidBottomInset: false,
      body: Stack(
        children: [
          SafeArea(
            bottom: false,
            child: Stack(
              children: [
                Positioned.fill(
                  child: GestureDetector(
                    onTap: _onScrimTap,
                    behavior: HitTestBehavior.opaque,
                    child: const ColoredBox(
                      color: Color(0x59000000),
                    ),
                  ),
                ),
                Positioned.fill(
                  child: NotificationListener<DraggableScrollableNotification>(
                    onNotification: keyboard > 0 ? (_) => false : _onSheetExtent,
                    child: NotificationListener<ScrollNotification>(
                    onNotification:
                        keyboard > 0 ? (_) => false : _onSheetScroll,
                    child: DraggableScrollableSheet(
                      controller: _sheetController,
                      expand: true,
                      initialChildSize: initialSize,
                      minChildSize: 0,
                      maxChildSize: maxChildSize,
                      snap: keyboard <= 0,
                      snapAnimationDuration:
                          const Duration(milliseconds: 180),
                      shouldCloseOnMinExtent: true,
                      builder: (context, scrollController) {
                        _sheetScroll = scrollController;
                        if (!_fittedSheet && keyboard <= 0) {
                          WidgetsBinding.instance.addPostFrameCallback((_) {
                            _fitSheetToContent(
                              sheetParentHeight,
                              forKeyboard: false,
                            );
                          });
                        }

                        return Material(
                          color: palette.card,
                          elevation: 12,
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(28),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: MediaQuery.removeViewInsets(
                            context: context,
                            removeBottom: true,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Expanded(
                                  child: Scrollbar(
                                    controller: scrollController,
                                    thumbVisibility: false,
                                    child: SingleChildScrollView(
                                      controller: scrollController,
                                      physics:
                                          const _KeepSheetScrollPhysics(),
                                      keyboardDismissBehavior:
                                          ScrollViewKeyboardDismissBehavior
                                              .onDrag,
                                      padding: const EdgeInsets.fromLTRB(
                                        20,
                                        8,
                                        20,
                                        8,
                                      ),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          KeyedSubtree(
                                            key: _sheetPinnedKey,
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.stretch,
                                              children: [
                                                _buildSheetHandle(palette),
                                                _buildSheetHeader(
                                                  l10n: l10n,
                                                  t: t,
                                                ),
                                                _buildSheetInputSection(
                                                  palette: palette,
                                                  l10n: l10n,
                                                  t: t,
                                                ),
                                              ],
                                            ),
                                          ),
                                          KeyedSubtree(
                                            key: _sheetContentKey,
                                            child: _buildSheetSecondarySection(
                                              palette: palette,
                                              l10n: l10n,
                                              t: t,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                                KeyedSubtree(
                                  key: _sheetFooterKey,
                                  child: Padding(
                                    padding: EdgeInsets.fromLTRB(
                                      20,
                                      0,
                                      20,
                                      sheetBottomPad,
                                    ),
                                    child: _buildSheetFooter(
                                      palette: palette,
                                      l10n: l10n,
                                      t: t,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (_submitting)
            Positioned.fill(
              child: AbsorbPointer(
                child: MoodCompanionLoadingBody(
                  message: waitingMessage,
                  hints: storyUnderstandingHints,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSheetHandle(MoodPalette palette) {
    return Center(
      child: Container(
        width: 72,
        height: 32,
        alignment: Alignment.center,
        child: Container(
          width: 42,
          height: 4,
          decoration: BoxDecoration(
            color: palette.accent.withValues(alpha: 0.35),
            borderRadius: BorderRadius.circular(99),
          ),
        ),
      ),
    );
  }

  Widget _buildSheetHeader({
    required AppLocalizations l10n,
    required String Function(String key, String Function() fallback) t,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          _entryCopy(t('storyTitle', () => l10n.storyTitle)),
          style: const TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w800,
            color: _onSurface,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          _entryCopy(t('storySubtitle', () => l10n.storySubtitle)),
          style: const TextStyle(
            fontSize: 14,
            color: _onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 18),
      ],
    );
  }

  /// 标题下方的输入主区。和正文放在同一滚动里，键盘弹出时可以上下翻，不会把面板顶飞。
  Widget _buildSheetInputSection({
    required MoodPalette palette,
    required AppLocalizations l10n,
    required String Function(String key, String Function() fallback) t,
  }) {
    if (_submitting) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.editing == null && !kIsWeb)
          _StoryInputModeTabs(
            palette: palette,
            mode: _inputMode,
            textLabel: t('storyTextMode', () => l10n.storyTextMode),
            voiceLabel: t('storyVoiceMode', () => l10n.storyVoiceMode),
            onSelect: _selectInputMode,
          )
        else
          Text(
            _inputMode == StoryInputMode.text
                ? t('storyTextMode', () => l10n.storyTextMode)
                : t('storyVoiceMode', () => l10n.storyVoiceMode),
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: palette.primary.withValues(alpha: 0.82),
            ),
          ),
        const SizedBox(height: 12),
        if (_inputMode == StoryInputMode.text)
          MomentNoteField(
            controller: _noteCtrl,
            hintText: _placeholder,
            minLines: 5,
            maxLines: null,
            enableSpeechInput: !kIsWeb,
            fillColor: palette.primaryContainer.withValues(alpha: 0.55),
            scrollPadding: EdgeInsets.zero,
          )
        else if (widget.editing == null)
          StoryVoiceInputPanel(
            palette: palette,
            enabled: !_submitting,
            onRecorded: _onVoiceRecorded,
            onMessage: (message) {
              if (!mounted) return;
              AppFeedback.showWeak(context, message);
            },
          )
        else if (widget.editing?.isVoice == true) ...[
          if (_pendingVoice == null && widget.editing?.voiceUrl != null) ...[
            StoryVoiceBubble(
              key: ValueKey(widget.editing!.voiceUrl),
              voiceUrl: widget.editing!.voiceUrl!,
              durationSec: widget.editing!.voiceDuration ?? 1,
              accentColor: palette.accent,
            ),
            const SizedBox(height: 12),
          ],
          if (!kIsWeb)
            StoryVoiceInputPanel(
              palette: palette,
              enabled: !_submitting,
              onRecorded: _onVoiceRecorded,
              onMessage: (message) {
                if (!mounted) return;
                AppFeedback.showWeak(context, message);
              },
            ),
        ],
      ],
    );
  }

  /// 照片等次要内容，放在可滚动区。
  Widget _buildSheetSecondarySection({
    required MoodPalette palette,
    required AppLocalizations l10n,
    required String Function(String key, String Function() fallback) t,
  }) {
    final isVip = ref.watch(isVipProvider);
    if (_submitting) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_inputMode == StoryInputMode.text) ...[
          MomentPhotoSection(
            palette: palette,
            photos: _photos,
            onChanged: _onPhotosChanged,
            addPhotosEnabled: isVip,
            onAddBlocked: () => showVipRequiredDialog(
              context,
              message: '添加照片需要开通 VIP',
            ),
          ),
        ] else if (widget.editing == null) ...[
          MomentPhotoSection(
            palette: palette,
            photos: _photos,
            onChanged: _onPhotosChanged,
            addPhotosEnabled: isVip,
            onAddBlocked: () => showVipRequiredDialog(
              context,
              message: '添加照片需要开通 VIP',
            ),
          ),
          const SizedBox(height: 12),
          Text(
            t('storyVoiceHint', () => l10n.storyVoiceHint),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12,
              color: palette.primary.withValues(alpha: 0.58),
            ),
          ),
        ] else if (widget.editing?.isVoice == true) ...[
          MomentPhotoSection(
            palette: palette,
            photos: _photos,
            onChanged: _onPhotosChanged,
            addPhotosEnabled: isVip,
            onAddBlocked: () => showVipRequiredDialog(
              context,
              message: '添加照片需要开通 VIP',
            ),
          ),
          const SizedBox(height: 12),
          Text(
            t('storyVoiceNoRerecord', () => l10n.storyVoiceNoRerecord),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12,
              color: palette.primary.withValues(alpha: 0.58),
            ),
          ),
        ],
      ],
    );
  }

  /// 发送按钮钉在底部，键盘弹起时仍可点到。
  Widget _buildSheetFooter({
    required MoodPalette palette,
    required AppLocalizations l10n,
    required String Function(String key, String Function() fallback) t,
  }) {
    if (_submitting) return const SizedBox.shrink();

    if (_inputMode == StoryInputMode.text) {
      return Padding(
        padding: const EdgeInsets.only(top: 8),
        child: PressableFeedback(
          onTap: _canSubmit ? _submit : null,
          child: Container(
            height: 52,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: _canSubmit
                    ? [palette.accent, palette.primary]
                    : [
                        palette.accent.withValues(alpha: 0.35),
                        palette.primary.withValues(alpha: 0.35),
                      ],
              ),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Text(
              widget.editing != null
                  ? t('storySaveStory', () => l10n.storySaveStory)
                  : t('storyRecordAndAnalyze',
                      () => l10n.storyRecordAndAnalyze),
              style: const TextStyle(
                color: Colors.white,
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      );
    }

    if (_pendingVoice == null) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 8),
        StoryVoiceBubble(
          key: ValueKey(_pendingVoice!.path),
          localFilePath: _pendingVoice!.path,
          durationSec: _pendingVoice!.durationSec,
          accentColor: palette.accent,
        ),
        const SizedBox(height: 12),
        PressableFeedback(
          onTap: _confirmVoiceUpload,
          child: Container(
            height: 52,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [palette.accent, palette.primary],
              ),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Text(
              t('storyVoiceSend', () => l10n.storyVoiceSend),
              style: const TextStyle(
                color: Colors.white,
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _StoryInputModeTabs extends StatelessWidget {
  const _StoryInputModeTabs({
    required this.palette,
    required this.mode,
    required this.textLabel,
    required this.voiceLabel,
    required this.onSelect,
  });

  final MoodPalette palette;
  final StoryInputMode mode;
  final String textLabel;
  final String voiceLabel;
  final ValueChanged<StoryInputMode> onSelect;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: palette.primaryContainer.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: palette.accent.withValues(alpha: 0.18)),
      ),
      child: Row(
        children: [
          Expanded(
            child: _StoryInputModeTab(
              label: textLabel,
              icon: Icons.edit_note_rounded,
              selected: mode == StoryInputMode.text,
              palette: palette,
              onTap: () => onSelect(StoryInputMode.text),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: _StoryInputModeTab(
              label: voiceLabel,
              icon: Icons.mic_none_rounded,
              selected: mode == StoryInputMode.voice,
              palette: palette,
              onTap: () => onSelect(StoryInputMode.voice),
            ),
          ),
        ],
      ),
    );
  }
}

class _StoryInputModeTab extends StatelessWidget {
  const _StoryInputModeTab({
    required this.label,
    required this.icon,
    required this.selected,
    required this.palette,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final MoodPalette palette;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return PressableFeedback(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: selected
              ? palette.card.withValues(alpha: 0.96)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          boxShadow: selected
              ? [
                  BoxShadow(
                    color: palette.accent.withValues(alpha: 0.12),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ]
              : null,
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: 18,
              color: selected
                  ? palette.accent
                  : palette.primary.withValues(alpha: 0.55),
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                color: selected
                    ? palette.accent
                    : palette.primary.withValues(alpha: 0.62),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
