import 'package:flutter/material.dart';

import '../../../core/constants/story_island_layout.dart';
import '../../../core/theme/mood_theme.dart';
import '../../../design_system/companion_speech_bubble.dart';
import '../../../world/behaviors/protagonist_behavior.dart';
import '../../../world/island/painted_island_asset.dart';

/// 岛屿小人对话气泡（点击岛上小人后展示，紧贴小人头顶、无三角）。
class IslandCompanionSpeechOverlay extends StatelessWidget {
  const IslandCompanionSpeechOverlay({
    super.key,
    required this.palette,
    required this.text,
    required this.viewportSize,
    this.islandFrame,
    this.characterBase,
    this.showWriteStoryAction = false,
    this.onWriteStory,
  });

  final MoodPalette palette;
  final String text;
  final Size viewportSize;

  /// 副岛详情：岛区在屏幕中的矩形，用于将小人锚点映射到全屏坐标。
  final Rect? islandFrame;
  final Offset? characterBase;
  final bool showWriteStoryAction;
  final VoidCallback? onWriteStory;

  static const _headGap = 4.0;
  static const _horizontalPadding = 16.0;

  /// 与 [CharacterLayer] cozy 模式一致的角色尺寸估算。
  static double _companionCharSize(double viewportWidth) {
    return (viewportWidth * 0.148).clamp(34.0, 112.0);
  }

  /// 小人头顶 Y（相对视口顶部），与角色层绘制逻辑对齐。
  static double _companionHeadTop(
    Size size, {
    Rect? islandFrame,
    Offset? characterBase,
  }) {
    final sideIsland = islandFrame != null;
    final base = characterBase ??
        (sideIsland
            ? StoryIslandLayout.companionStandPos
            : ProtagonistBehavior.defaultBase);
    final space = islandFrame?.size ?? size;
    final origin = islandFrame?.topLeft ?? Offset.zero;
    final charSize = sideIsland
        ? StoryIslandLayout.detailCompanionSize(space.width)
        : _companionCharSize(space.width);
    final charHeight = charSize * 1.15;
    final groundY =
        origin.dy + PaintedIslandAsset.plateToCanvas(base, space).dy;
    return groundY - (sideIsland ? charHeight : charHeight * 0.88);
  }

  @override
  Widget build(BuildContext context) {
    final w = viewportSize.width;
    final h = viewportSize.height;
    final headTop = _companionHeadTop(
      viewportSize,
      islandFrame: islandFrame,
      characterBase: characterBase,
    );
    final bubbleBottom = h - headTop + _headGap;
    final maxBubbleWidth = (w - _horizontalPadding * 2).clamp(200.0, 340.0);

    return Positioned(
      left: _horizontalPadding,
      right: _horizontalPadding,
      bottom: bubbleBottom,
      child: Align(
        alignment: Alignment.bottomCenter,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            IgnorePointer(
              child: CompanionSpeechBubble(
                text: text,
                palette: palette,
                maxWidth: maxBubbleWidth,
                showTail: false,
              ),
            ),
            if (showWriteStoryAction && onWriteStory != null) ...[
              const SizedBox(height: 6),
              TextButton(
                onPressed: onWriteStory,
                style: TextButton.styleFrom(
                  backgroundColor: palette.card.withValues(alpha: 0.92),
                  foregroundColor: palette.accent,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: const Text('去写今天的日常'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
