import 'package:flutter/material.dart';

import '../../../data/models/polaroid_models.dart';
import 'polaroid_card.dart';
import 'polaroid_skin.dart';

/// 种入之后的显影。不等背面总结，点一下就收好。
class PolaroidShootOverlay extends StatefulWidget {
  const PolaroidShootOverlay({
    super.key,
    required this.card,
    required this.onDone,
    this.scene = PolaroidScene.fallback,
  });

  final PolaroidCardModel card;
  final VoidCallback onDone;
  final PolaroidScene scene;

  @override
  State<PolaroidShootOverlay> createState() => _PolaroidShootOverlayState();
}

class _PolaroidShootOverlayState extends State<PolaroidShootOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3600),
  );
  var _finished = false;

  @override
  void initState() {
    super.initState();
    _controller.forward().whenComplete(_finish);
  }

  void _finish() {
    if (_finished || !mounted) return;
    _finished = true;
    widget.onDone();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _skip() {
    if (_controller.isCompleted) {
      _finish();
      return;
    }
    _controller.value = 1;
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _skip,
      child: ColoredBox(
        color: const Color(0x661C1916),
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            final raw = _controller.value;
            final develop = Curves.easeOutCubic.transform(
              (raw / 0.72).clamp(0.0, 1.0),
            );
            final flash = raw < 0.08
                ? raw / 0.08
                : raw < 0.22
                    ? 1 - (raw - 0.08) / 0.14
                    : 0.0;
            final frame = ((raw - 0.06) / 0.28).clamp(0.0, 1.0);
            return Stack(
              fit: StackFit.expand,
              children: [
                Center(
                  child: Opacity(
                    opacity: frame * (1 - develop * 0.35),
                    child: const _ScreenshotFrame(),
                  ),
                ),
                Center(
                  child: Opacity(
                    opacity: develop,
                    child: Transform.translate(
                      offset: Offset(0, (1 - develop) * 36),
                      child: Transform.scale(
                        scale: 1.06 - develop * 0.06,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 300),
                          child: PolaroidFace(
                            card: widget.card,
                            showBack: false,
                            scene: widget.scene,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                IgnorePointer(
                  child: ColoredBox(
                    color: Colors.white.withValues(alpha: flash * 0.82),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _ScreenshotFrame extends StatelessWidget {
  const _ScreenshotFrame();

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 280,
      height: 210,
      child: CustomPaint(painter: _ScreenshotFramePainter()),
    );
  }
}

class _ScreenshotFramePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xF2FFF8EE)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    const arm = 28.0;
    final corners = <Offset>[
      Offset.zero,
      Offset(size.width, 0),
      Offset(0, size.height),
      Offset(size.width, size.height),
    ];
    final signs = <Offset>[
      const Offset(1, 1),
      const Offset(-1, 1),
      const Offset(1, -1),
      const Offset(-1, -1),
    ];
    for (var i = 0; i < corners.length; i++) {
      final origin = corners[i];
      final sign = signs[i];
      canvas.drawLine(origin, origin + Offset(arm * sign.dx, 0), paint);
      canvas.drawLine(origin, origin + Offset(0, arm * sign.dy), paint);
    }
    final shade = Paint()..color = const Color(0x22FFF8EE);
    canvas.drawRect(Offset.zero & size, shade);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
