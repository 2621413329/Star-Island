import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_client.dart';
import '../../core/audio/app_audio_controller.dart';
import '../../core/constants/moment_limits.dart';
import '../../core/speech/speech_note_merge.dart';
import '../../core/voice/story_voice_recorder.dart';
import '../../core/voice/voice_file_io_export.dart';
import '../../data/repositories/app_repository.dart';
import '../../design_system/app_feedback.dart';
import '../../design_system/pressable_feedback.dart';
import '../../providers/app_audio_provider.dart';
import 'widgets/speech_dictation_overlay.dart';

class MomentNoteField extends ConsumerStatefulWidget {
  const MomentNoteField({
    super.key,
    required this.controller,
    required this.hintText,
    this.textAlign = TextAlign.start,
    this.fillColor,
    this.minLines = 4,
    this.maxLines = 10,
    this.enableSpeechInput = true,
    /// 外层已贴齐键盘时传 [EdgeInsets.zero]，避免系统再把整页顶出屏幕。
    this.scrollPadding = EdgeInsets.zero,
  });

  final TextEditingController controller;
  final String hintText;
  final TextAlign textAlign;
  final Color? fillColor;
  final int minLines;
  final int? maxLines;
  final bool enableSpeechInput;
  final EdgeInsets scrollPadding;

  @override
  ConsumerState<MomentNoteField> createState() => _MomentNoteFieldState();
}

class _MomentNoteFieldState extends ConsumerState<MomentNoteField> {
  final FocusNode _focusNode = FocusNode();
  final StoryVoiceRecorder _recorder = StoryVoiceRecorder();
  bool _holdingSpeech = false;
  bool _pointerHeld = false;
  bool _stopRequested = false;
  bool _transcribing = false;
  bool _pointerRouteAdded = false;
  bool _bgmHeld = false;
  AppAudioController? _audio;
  String _baseText = '';
  int _insertStart = 0;
  int _insertEnd = 0;
  int _session = 0;

  static bool get _speechSupported {
    return !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.iOS ||
            defaultTargetPlatform == TargetPlatform.android);
  }

  @override
  void dispose() {
    _removePointerRoute();
    unawaited(_releaseBgmHold());
    unawaited(_recorder.dispose());
    _focusNode.dispose();
    super.dispose();
  }

  void _rebuild() {
    if (mounted) setState(() {});
  }

  void _ensurePointerRoute() {
    if (_pointerRouteAdded) return;
    _pointerRouteAdded = true;
    WidgetsBinding.instance.pointerRouter.addGlobalRoute(_onGlobalPointer);
  }

  void _removePointerRoute() {
    if (!_pointerRouteAdded) return;
    _pointerRouteAdded = false;
    WidgetsBinding.instance.pointerRouter.removeGlobalRoute(_onGlobalPointer);
  }

  void _onGlobalPointer(PointerEvent event) {
    if (event is PointerUpEvent || event is PointerCancelEvent) {
      _removePointerRoute();
      unawaited(_stopListening());
    }
  }

  Future<void> _holdBgm() async {
    if (_bgmHeld) return;
    _bgmHeld = true;
    _audio = ref.read(appAudioControllerProvider);
    try {
      await _audio!.beginVoiceCapture();
    } catch (_) {}
  }

  Future<void> _releaseBgmHold() async {
    if (!_bgmHeld) return;
    _bgmHeld = false;
    final audio = _audio;
    _audio = null;
    try {
      await audio?.endVoiceCapture();
    } catch (_) {}
  }

  void _prepareMicSession() {
    // 录音时不要再抢焦点。键盘弹起会把书写面板挤成空白，并让按住说话的手势丢失。
    _focusNode.unfocus();
    final text = widget.controller.text;
    var selection = widget.controller.selection;
    if (!selection.isValid) {
      selection = const TextSelection.collapsed(offset: 0);
    }
    widget.controller.value =
        TextEditingValue(text: text, selection: selection);
    _baseText = text;
    _insertStart = selection.start.clamp(0, text.length);
    _insertEnd = selection.end.clamp(0, text.length);
  }

  Future<void> _startListening() async {
    if (!_speechSupported) {
      _removePointerRoute();
      _showSpeechMessage('当前平台暂不支持语音转文字，请使用键盘输入');
      return;
    }
    if (_holdingSpeech || _transcribing) return;

    final session = ++_session;
    _stopRequested = false;
    _pointerHeld = true;
    _holdingSpeech = true;
    _prepareMicSession();
    _rebuild();

    final granted =
        await _recorder.ensurePermission(onMessage: _showSpeechMessage);
    if (!mounted || session != _session) return;
    if (_stopRequested || !granted) {
      _holdingSpeech = false;
      _pointerHeld = false;
      _stopRequested = false;
      _removePointerRoute();
      _rebuild();
      return;
    }

    await _holdBgm();
    if (!mounted || session != _session || _stopRequested) {
      _holdingSpeech = false;
      _pointerHeld = false;
      _rebuild();
      unawaited(_releaseBgmHold());
      if (_stopRequested && session == _session) {
        _stopRequested = false;
      }
      return;
    }

    try {
      await _recorder.start();
    } catch (_) {
      _holdingSpeech = false;
      _pointerHeld = false;
      _removePointerRoute();
      _rebuild();
      unawaited(_releaseBgmHold());
      _showSpeechMessage('无法启动录音，请检查麦克风权限后重试');
      return;
    }

    if (!mounted || session != _session) {
      await _recorder.cancel();
      return;
    }
    if (_stopRequested || !_pointerHeld) {
      await _finishTranscription(session);
    }
  }

  Future<void> _stopListening() async {
    _pointerHeld = false;
    _stopRequested = true;
    _removePointerRoute();
    if (_transcribing || !_holdingSpeech) return;
    if (!_recorder.isRecording) return;
    await _finishTranscription(_session);
  }

  Future<void> _finishTranscription(int session) async {
    if (_transcribing || session != _session) return;
    _holdingSpeech = false;
    _transcribing = true;
    _rebuild();

    try {
      final result = await _recorder.stop();
      if (!mounted || session != _session) return;
      if (result == null) {
        await _recorder.cancel();
        _showSpeechMessage('说话时间太短');
        return;
      }

      final repo = ref.read(voiceRepositoryProvider);
      String spoken;
      try {
        spoken = await repo.transcribeSpeechNote(
          filePath: result.path,
          voiceDuration: result.durationSec,
        );
      } finally {
        await deleteVoiceFile(result.path);
      }
      if (!mounted || session != _session) return;
      _commitSpokenText(spoken);
    } on ApiException catch (e) {
      if (mounted && session == _session) {
        _showSpeechMessage(_speechErrorMessage(e));
      }
    } catch (_) {
      if (mounted && session == _session) {
        _showSpeechMessage('语音转文字失败，请重试');
      }
    } finally {
      if (session == _session) {
        _transcribing = false;
        _holdingSpeech = false;
        _pointerHeld = false;
        _stopRequested = false;
      }
      _rebuild();
      unawaited(_releaseBgmHold());
    }
  }

  void _commitSpokenText(String spoken) {
    final cleaned = spoken.trim();
    if (cleaned.isEmpty) {
      _showSpeechMessage('未识别到语音，请重试');
      return;
    }
    _applySpokenText(cleaned);
  }

  void _applySpokenText(String spoken) {
    final text = insertSpeechAtSelection(
      existing: _baseText,
      spoken: spoken,
      selectionStart: _insertStart,
      selectionEnd: _insertEnd,
      maxLength: momentNoteMaxLength,
    );
    final cursor = cursorAfterSpeechInsertion(
      existing: _baseText,
      spoken: spoken,
      selectionStart: _insertStart,
      selectionEnd: _insertEnd,
    );
    widget.controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: cursor),
    );
    _baseText = text;
    _insertStart = cursor;
    _insertEnd = cursor;
    if (mounted) setState(() {});
  }

  void _showSpeechMessage(String message) {
    if (!mounted) return;
    AppFeedback.showWeak(context, message);
  }

  String _speechErrorMessage(ApiException error) {
    if (error.statusCode == 404 || error.message.toLowerCase() == 'not found') {
      return '语音转文字服务暂不可用，请更新服务端后重试';
    }
    return error.message;
  }

  @override
  Widget build(BuildContext context) {
    final active = _holdingSpeech || _transcribing;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (active && widget.enableSpeechInput)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: SpeechDictationOverlay(
              transcribing: _transcribing,
              onStop: _transcribing ? null : () => unawaited(_stopListening()),
            ),
          ),
        TextField(
          focusNode: _focusNode,
          controller: widget.controller,
          textAlign: widget.textAlign,
          minLines: widget.minLines,
          maxLines: widget.maxLines,
          maxLength: momentNoteMaxLength,
          keyboardType: TextInputType.multiline,
          textInputAction: TextInputAction.newline,
          scrollPadding: widget.scrollPadding,
          buildCounter: (
            context, {
            required currentLength,
            required isFocused,
            maxLength,
          }) {
            final limit = maxLength ?? momentNoteMaxLength;
            final ratio = currentLength / limit;
            final color = ratio >= 0.95
                ? const Color(0xFFE8A04C)
                : ratio >= 0.8
                    ? const Color(0xFFB8956A)
                    : const Color(0xFF9A8B7E);
            return Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                '$currentLength / $limit',
                style: TextStyle(fontSize: 12, color: color),
              ),
            );
          },
          decoration: InputDecoration(
            hintText: widget.hintText,
            hintStyle: const TextStyle(fontSize: 13),
            filled: true,
            fillColor: widget.fillColor,
            alignLabelWithHint: true,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
            suffixIcon:
                widget.enableSpeechInput ? _buildSpeechSuffix(context) : null,
          ),
        ),
      ],
    );
  }

  Widget? _buildSpeechSuffix(BuildContext context) {
    if (!_speechSupported) {
      return IconButton(
        tooltip: '当前平台暂不支持语音转文字',
        onPressed: () => _showSpeechMessage(
          '当前平台暂不支持语音转文字，请使用键盘输入',
        ),
        icon: Icon(
          Icons.mic_none_rounded,
          color: Theme.of(context).disabledColor,
        ),
      );
    }
    final active = _holdingSpeech || _transcribing;
    return Tooltip(
      message: active ? '松手结束并转成文字' : '按住说话，松手转成文字',
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (_) {
          if (_transcribing || _holdingSpeech) return;
          _ensurePointerRoute();
          unawaited(_startListening());
        },
        child: SizedBox(
          width: 48,
          height: 48,
          child: Center(
            child: Icon(
              active ? Icons.mic_rounded : Icons.mic_none_rounded,
              color: active ? Theme.of(context).colorScheme.primary : null,
            ),
          ),
        ),
      ),
    );
  }
}

class MomentTagChoice {
  const MomentTagChoice({
    required this.id,
    required this.label,
    required this.color,
    this.emoji,
    this.icon,
    this.asset,
  });

  final String id;
  final String label;
  final Color color;
  final String? emoji;
  final IconData? icon;
  final String? asset;
}

class MomentTagSelector extends StatelessWidget {
  const MomentTagSelector({
    super.key,
    required this.selected,
    required this.options,
    required this.onPick,
    this.alignment = WrapAlignment.start,
    this.storyCardLayout = false,
  });

  final String? selected;
  final List<MomentTagChoice> options;
  final ValueChanged<String> onPick;
  final WrapAlignment alignment;
  final bool storyCardLayout;

  static const double _storyCardGap = 10;
  static const double _iconCellWidth = 76;
  static const double _iconGap = 18;
  static const double _widePhoneBreakpoint = 380;
  static const double _listGap = 14;

  @override
  Widget build(BuildContext context) {
    final useListCards =
        !storyCardLayout && options.any((option) => option.asset != null);
    if (useListCards) {
      return Column(
        children: [
          for (var i = 0; i < options.length; i++) ...[
            MomentTagListCard(
              option: options[i],
              selected: selected == options[i].id,
              onTap: () => onPick(options[i].id),
            ),
            if (i < options.length - 1) const SizedBox(height: _listGap),
          ],
        ],
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= _widePhoneBreakpoint ? 4 : 3;
        final gap = storyCardLayout ? _storyCardGap : _iconGap;
        final cellWidth = storyCardLayout
            ? (constraints.maxWidth - gap * (columns - 1)) / columns
            : _iconCellWidth;
        final gridWidth = columns * cellWidth + gap * (columns - 1);
        final sidePad = ((constraints.maxWidth - gridWidth) / 2)
            .clamp(0.0, double.infinity);

        final rows = <Widget>[];
        for (var i = 0; i < options.length; i += columns) {
          final end =
              i + columns > options.length ? options.length : i + columns;
          final rowItems = options.sublist(i, end);
          rows.add(
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var j = 0; j < rowItems.length; j++) ...[
                  if (j > 0) SizedBox(width: gap),
                  SizedBox(
                    width: cellWidth,
                    child: MomentTagButton(
                      option: rowItems[j],
                      selected: selected == rowItems[j].id,
                      onTap: () => onPick(rowItems[j].id),
                      storyCard: storyCardLayout && rowItems[j].asset != null,
                    ),
                  ),
                ],
              ],
            ),
          );
          if (i + columns < options.length) {
            rows.add(const SizedBox(height: 18));
          }
        }

        return Padding(
          padding: EdgeInsets.symmetric(horizontal: sidePad),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: rows,
          ),
        );
      },
    );
  }
}

class MomentTagListCard extends StatelessWidget {
  const MomentTagListCard({
    super.key,
    required this.option,
    required this.selected,
    required this.onTap,
  });

  final MomentTagChoice option;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = option.color;
    final background = Color.lerp(Colors.white, color, 0.10)!;
    final borderColor = selected ? color : color.withValues(alpha: 0.18);
    final textColor = selected ? color : const Color(0xFF5D4E44);

    return PressableFeedback(
      onTap: onTap,
      feedback: PressFeedbackType.selection,
      pressedScale: 0.985,
      selectedScale: selected ? 1.015 : 1,
      semanticLabel: option.label,
      selected: selected,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        height: 86,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          color: background.withValues(alpha: selected ? 0.98 : 0.90),
          borderRadius: BorderRadius.circular(26),
          border: Border.all(
            color: borderColor,
            width: selected ? 1.6 : 1,
          ),
          boxShadow: [
            BoxShadow(
              color: color.withValues(alpha: selected ? 0.22 : 0.10),
              blurRadius: selected ? 18 : 12,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Row(
          children: [
            SizedBox(
              width: 56,
              height: 56,
              child: _MomentTagAssetIcon(option: option, size: 40),
            ),
            const SizedBox(width: 18),
            Expanded(
              child: Text(
                option.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 24,
                  height: 1.1,
                  fontWeight: selected ? FontWeight.w800 : FontWeight.w700,
                  color: textColor,
                  letterSpacing: 0.5,
                ),
              ),
            ),
            const SizedBox(width: 18),
            Icon(
              Icons.chevron_right_rounded,
              color: textColor.withValues(alpha: selected ? 0.95 : 0.72),
              size: 30,
            ),
          ],
        ),
      ),
    );
  }
}

class _MomentTagAssetIcon extends StatelessWidget {
  const _MomentTagAssetIcon({
    required this.option,
    required this.size,
  });

  final MomentTagChoice option;
  final double size;

  @override
  Widget build(BuildContext context) {
    final color = option.color;
    if (option.asset == null) {
      return _fallback(color);
    }
    return Image.asset(
      option.asset!,
      width: size,
      height: size,
      fit: BoxFit.contain,
      errorBuilder: (_, __, ___) => _fallback(color),
    );
  }

  Widget _fallback(Color color) {
    if (option.icon != null) {
      return Icon(option.icon, color: color, size: size * 0.78);
    }
    return Text(
      option.emoji ?? '•',
      style: TextStyle(fontSize: size * 0.62),
    );
  }
}

class MomentTagButton extends StatefulWidget {
  const MomentTagButton({
    super.key,
    required this.option,
    required this.selected,
    required this.onTap,
    this.storyCard = false,
  });

  final MomentTagChoice option;
  final bool selected;
  final VoidCallback onTap;
  final bool storyCard;

  @override
  State<MomentTagButton> createState() => _MomentTagButtonState();
}

class _MomentTagButtonState extends State<MomentTagButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 200),
    )..addListener(() => setState(() {}));
  }

  @override
  void didUpdateWidget(covariant MomentTagButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selected && !oldWidget.selected) {
      _pulse.forward(from: 0).then((_) => _pulse.reverse());
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.option.color;
    final scale = 1.0 + (_pulse.value * 0.12);
    final useStoryCard = widget.storyCard && widget.option.asset != null;

    if (useStoryCard) {
      return PressableFeedback(
        onTap: widget.onTap,
        feedback: PressFeedbackType.selection,
        pressedScale: 0.96,
        selectedScale: widget.selected ? 1.05 * scale : 1,
        semanticLabel: widget.option.label,
        selected: widget.selected,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AspectRatio(
              aspectRatio: 1,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final frameSize = constraints.maxWidth * 0.88;
                  return Center(
                    child: _MomentTagIconFrame(
                      size: frameSize,
                      color: color,
                      selected: widget.selected,
                      asset: widget.option.asset,
                      icon: widget.option.icon,
                      emoji: widget.option.emoji,
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 6),
            Text(
              widget.option.label,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                fontWeight: widget.selected ? FontWeight.w700 : FontWeight.w600,
                color: color,
              ),
            ),
          ],
        ),
      );
    }

    return PressableFeedback(
      onTap: widget.onTap,
      feedback: PressFeedbackType.selection,
      pressedScale: 0.94,
      selectedScale: widget.selected ? 1.08 * scale : 1,
      semanticLabel: widget.option.label,
      selected: widget.selected,
      child: SizedBox(
        width: 76,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _MomentTagIconFrame(
              size: 62,
              color: color,
              selected: widget.selected,
              asset: widget.option.asset,
              icon: widget.option.icon,
              emoji: widget.option.emoji,
            ),
            const SizedBox(height: 6),
            Text(
              widget.option.label,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                fontWeight: widget.selected ? FontWeight.w700 : FontWeight.w500,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MomentTagIconFrame extends StatelessWidget {
  const _MomentTagIconFrame({
    required this.size,
    required this.color,
    required this.selected,
    this.asset,
    this.icon,
    this.emoji,
  });

  final double size;
  final Color color;
  final bool selected;
  final String? asset;
  final IconData? icon;
  final String? emoji;

  @override
  Widget build(BuildContext context) {
    final iconSize = size * 0.68;
    final emojiSize = size * 0.56;
    final assetSize = size * 0.88;

    Widget inner;
    if (asset != null) {
      inner = Padding(
        padding: EdgeInsets.all(size * 0.06),
        child: Image.asset(
          asset!,
          width: assetSize,
          height: assetSize,
          fit: BoxFit.contain,
          errorBuilder: (_, __, ___) => icon != null
              ? Icon(icon, size: iconSize, color: color.withValues(alpha: 0.6))
              : Text(emoji ?? '•', style: TextStyle(fontSize: emojiSize)),
        ),
      );
    } else if (icon != null) {
      inner = Icon(
        icon,
        size: iconSize,
        color: selected ? color : const Color(0xFF6E5A4A),
      );
    } else {
      inner = Text(emoji ?? '•', style: TextStyle(fontSize: emojiSize));
    }

    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: selected
            ? color.withValues(alpha: 0.18)
            : Colors.white.withValues(alpha: 0.7),
        shape: BoxShape.circle,
        border: Border.all(
          color: selected ? color : color.withValues(alpha: 0.35),
          width: selected ? 2 : 1,
        ),
      ),
      child: asset != null ? ClipOval(child: inner) : inner,
    );
  }
}
