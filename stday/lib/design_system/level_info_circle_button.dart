import 'package:flutter/material.dart';

/// 顶部等级卡旁的小圆形 i 按钮。
class LevelInfoCircleButton extends StatelessWidget {
  const LevelInfoCircleButton({
    super.key,
    required this.color,
    required this.onTap,
    this.tooltip = '等级说明',
    this.size = 28,
  });

  final Color color;
  final VoidCallback onTap;
  final String tooltip;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: Ink(
            width: size,
            height: size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white.withValues(alpha: 0.72),
              border: Border.all(color: color.withValues(alpha: 0.22)),
            ),
            child: Icon(
              Icons.info_outline_rounded,
              size: size * 0.57,
              color: color.withValues(alpha: 0.82),
            ),
          ),
        ),
      ),
    );
  }
}
