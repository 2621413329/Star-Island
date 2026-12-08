import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/audio/app_audio_controller.dart';
import '../../../core/l10n/l10n_extension.dart';
import '../../../core/voice/story_voice_recorder.dart';
import '../../../core/theme/mood_theme.dart';
import '../../../providers/app_audio_provider.dart';

typedef VoiceRecordingResult = ({String path, int durationSec});

/// 微信风格「按住说话」输入面板。
class StoryVoiceInputPanel extends ConsumerStatefulWidget {
  const StoryVoiceInputPanel({
    super.key,
    required this.palette,
    required this.enabled,
    required this.onRecorded,
    this.onMessage,
  });

  final MoodPalette palette;
  final bool enabled;
  final void Function(VoiceRecordingResult result) onRecorded;
  final void Function(String message)? onMessage;

  @override
  ConsumerState<StoryVoiceInputPanel> createState() =>
      _StoryVoiceInputPanelState();
}

class _StoryVoiceInputPanelState extends ConsumerState<StoryVoiceInputPanel>
    with SingleTickerProviderStateMixin {
  final _recorder = StoryVoiceRecorder();
  bool _pressing = false;
  bool _pointerHeld = false;
  bool _endRequested = false;
  bool _ending = false;
  bool _cancelIntent = false;
  bool _pointerRouteAdded = false;
  bool _bgmHeld = false;
  AppAudioController? _audio;
  double _pressStartDy = 0;
  int _pressGeneration = 0;
  late AnimationController _pulseCtrl;

  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
      lowerBound: 0.94,
      upperBound: 1.04,
    );
  }

  @override
  void dispose() {
    _removePointerRoute();
    _pulseCtrl.dispose();
    unawaited(_releaseBgmHold());
    _recorder.dispose();
    super.dispose();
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
    if (event is PointerMoveEvent) {
      _updateCancelIntent(event.position.dy);
      return;
    }
    if (event is PointerUpEvent || event is PointerCancelEvent) {
      _removePointerRoute();
      unawaited(_onPressEnd());
    }
  }

  void _updateCancelIntent(double dy) {
    if (!_pressing) return;
    final cancel = _pressStartDy - dy > 72;
    if (cancel == _cancelIntent || !mounted) return;
    setState(() => _cancelIntent = cancel);
    if (cancel) HapticFeedback.lightImpact();
  }

  void _message(String text) {
    widget.onMessage?.call(text);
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

  Future<void> _onPressStart(PointerDownEvent event) async {
    if (!widget.enabled || kIsWeb) return;
    if (_pressing || _recorder.isRecording) {
      unawaited(_onPressEnd());
      return;
    }
    _ensurePointerRoute();
    final generation = ++_pressGeneration;
    final maxDurationMessage = context.l10n.voiceMaxDurationReached;
    final startFailedMessage = context.l10n.voiceStartFailed;
    _endRequested = false;
    _pointerHeld = true;
    _pressStartDy = event.position.dy;
    final granted = await _recorder.ensurePermission(onMessage: _message);
    if (!mounted || generation != _pressGeneration) return;
    if (!granted || _endRequested || !_pointerHeld) {
      _removePointerRoute();
      _pointerHeld = false;
      _endRequested = false;
      return;
    }

    setState(() {
      _pressing = true;
      _cancelIntent = false;
    });
    HapticFeedback.mediumImpact();
    _pulseCtrl.repeat(reverse: true);
    await _holdBgm();
    if (!mounted || generation != _pressGeneration || _endRequested) {
      await _resetPress();
      await _releaseBgmHold();
      _removePointerRoute();
      _endRequested = false;
      return;
    }
    try {
      await _recorder.start(
        onMaxDurationReached: () {
          if (_pressing && mounted) {
            _message(maxDurationMessage);
            unawaited(_onPressEnd());
          }
        },
      );
    } catch (e) {
      _message(startFailedMessage(e.toString()));
      await _resetPress();
      await _releaseBgmHold();
      _removePointerRoute();
      return;
    }
    if (!mounted || generation != _pressGeneration) {
      await _recorder.cancel();
      return;
    }
    if (_endRequested || !_pointerHeld) {
      await _onPressEnd();
    }
  }

  Future<void> _onPressMove(PointerMoveEvent event) async {
    _updateCancelIntent(event.position.dy);
  }

  Future<void> _onPressEnd() async {
    _endRequested = true;
    _pointerHeld = false;
    _removePointerRoute();
    if (_ending) return;
    if (!_recorder.isRecording) return;
    _ending = true;
    final cancelledMessage = context.l10n.voiceCancelled;
    final tooShortMessage = context.l10n.voiceTooShort;
    final shouldCancel = _cancelIntent;
    await _resetPress();
    try {
      if (shouldCancel) {
        await _recorder.cancel();
        _message(cancelledMessage);
        return;
      }
      final result = await _recorder.stop();
      if (result == null) {
        _message(tooShortMessage);
        return;
      }
      widget.onRecorded(result);
    } finally {
      _ending = false;
      _endRequested = false;
      await _releaseBgmHold();
    }
  }

  Future<void> _resetPress() async {
    _pulseCtrl.stop();
    _pulseCtrl.value = 1;
    if (mounted) {
      setState(() {
        _pressing = false;
        _cancelIntent = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 提示框放在文档流里，避免 Stack 溢出被 Material clip 裁掉。
        AnimatedSize(
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOutCubic,
          alignment: Alignment.bottomCenter,
          child: _pressing
              ? Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: IgnorePointer(
                    child: _RecordingOverlay(cancelIntent: _cancelIntent),
                  ),
                )
              : const SizedBox(width: double.infinity),
        ),
        Listener(
          onPointerDown: _onPressStart,
          onPointerMove: _onPressMove,
          onPointerUp: (_) => _onPressEnd(),
          onPointerCancel: (_) => _onPressEnd(),
          child: AnimatedBuilder(
            animation: _pulseCtrl,
            builder: (context, child) {
              final scale = _pressing ? _pulseCtrl.value : 1.0;
              return Transform.scale(scale: scale, child: child);
            },
            child: Container(
              height: 52,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: widget.palette.primaryContainer.withValues(alpha: 0.55),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: widget.palette.accent.withValues(alpha: 0.28),
                ),
              ),
              child: Text(
                l10n.voiceHoldToTalk,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: widget.palette.accent.withValues(alpha: 0.92),
                  letterSpacing: 1.2,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _RecordingOverlay extends StatelessWidget {
  const _RecordingOverlay({required this.cancelIntent});

  final bool cancelIntent;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Material(
      color: Colors.transparent,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        decoration: BoxDecoration(
          color: cancelIntent
              ? const Color(0xFF5C4033).withValues(alpha: 0.92)
              : const Color(0xFF3D3229).withValues(alpha: 0.92),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              cancelIntent ? Icons.close_rounded : Icons.mic_rounded,
              color: Colors.white,
              size: 32,
            ),
            const SizedBox(height: 8),
            Text(
              cancelIntent ? l10n.voiceReleaseToCancel : l10n.voiceRecording,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
            if (!cancelIntent) ...[
              const SizedBox(height: 6),
              Text(
                l10n.voiceReleaseToSend,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.78),
                  fontSize: 13,
                  height: 1.25,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
