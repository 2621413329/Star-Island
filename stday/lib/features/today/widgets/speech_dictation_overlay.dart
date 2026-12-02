import 'package:flutter/material.dart';

import '../../../core/l10n/l10n_extension.dart';

/// 文字记录时长按麦克风的录音/转写浮层（与语音记录弹窗风格一致）。
class SpeechDictationOverlay extends StatelessWidget {
  const SpeechDictationOverlay({
    super.key,
    this.transcribing = false,
    this.onStop,
  });

  final bool transcribing;
  final VoidCallback? onStop;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Material(
      color: Colors.transparent,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: const Color(0xFF3D3229).withValues(alpha: 0.92),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          children: [
            Icon(
              transcribing ? Icons.text_fields_rounded : Icons.mic_rounded,
              color: Colors.white,
              size: 28,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    transcribing ? '正在转为文字' : l10n.voiceRecording,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    transcribing ? '请稍候，页面仍可关闭' : '再点一次麦克风结束',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.78),
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
            if (onStop != null)
              TextButton(
                onPressed: onStop,
                child: const Text(
                  '结束',
                  style: TextStyle(color: Colors.white),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
