import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/constants/island_weather.dart';
import '../../../world/preview/world_island_layout.dart';
import '../../../world/preview/world_preview_performance.dart';

/// 「我的世界」天空面板：底图随天气调色，光、云、雨在独立层里缓慢运动。
class WorldPreviewBackdrop extends StatelessWidget {
  const WorldPreviewBackdrop({
    super.key,
    required this.size,
    required this.quality,
    this.weather = IslandWeather.softCloud,
    this.isDay = true,
    this.paused = false,
  });

  final Size size;
  final WorldPreviewQuality quality;
  final IslandWeather weather;
  final bool isDay;
  final bool paused;

  static const healingSkyAsset =
      'assets/images/islands/my_islands_background.png';

  @override
  Widget build(BuildContext context) {
    final cacheWidth = (size.width * MediaQuery.devicePixelRatioOf(context))
        .round()
        .clamp(360, 1280);
    final grade = _SkyGrade.forWeather(weather, isDay: isDay);

    return ClipRect(
      child: Stack(
        fit: StackFit.expand,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [grade.skyTop, grade.skyBottom],
              ),
            ),
          ),
          WorldPreviewPhaseTicker(
            quality: quality,
            paused: paused,
            builder: (context, phase) {
              final drift = Offset(
                math.sin(phase * math.pi * 2) * 8,
                math.cos(phase * math.pi * 2) * 5,
              );
              return Stack(
                fit: StackFit.expand,
                children: [
                  Transform.translate(
                    offset: drift,
                    child: Transform.scale(
                      scale: 1.08,
                      child: Image.asset(
                        healingSkyAsset,
                        fit: BoxFit.cover,
                        alignment: Alignment.center,
                        filterQuality: FilterQuality.medium,
                        cacheWidth: cacheWidth,
                        errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                      ),
                    ),
                  ),
                  IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            grade.veilTop,
                            grade.veilMid,
                            grade.veilBottom,
                          ],
                          stops: const [0.0, 0.46, 1.0],
                        ),
                      ),
                    ),
                  ),
                  IgnorePointer(
                    child: CustomPaint(
                      painter: _WeatherAtmospherePainter(
                        phase: phase,
                        weather: weather,
                        isDay: isDay,
                        grade: grade,
                      ),
                      child: const SizedBox.expand(),
                    ),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _SkyGrade {
  const _SkyGrade({
    required this.skyTop,
    required this.skyBottom,
    required this.veilTop,
    required this.veilMid,
    required this.veilBottom,
    required this.glow,
    required this.mote,
    required this.cloud,
  });

  final Color skyTop;
  final Color skyBottom;
  final Color veilTop;
  final Color veilMid;
  final Color veilBottom;
  final Color glow;
  final Color mote;
  final Color cloud;

  static _SkyGrade forWeather(IslandWeather weather, {required bool isDay}) {
    if (!isDay) {
      return switch (weather) {
        IslandWeather.drizzle => const _SkyGrade(
            skyTop: Color(0xFF1A2C3D),
            skyBottom: Color(0xFF24384A),
            veilTop: Color(0xCC1A3144),
            veilMid: Color(0x66182C3C),
            veilBottom: Color(0x99203344),
            glow: Color(0xFFD5E4F2),
            mote: Color(0xFFB9D0E4),
            cloud: Color(0xFFD7E4EE),
          ),
        IslandWeather.heavyRain => const _SkyGrade(
            skyTop: Color(0xFF12202C),
            skyBottom: Color(0xFF1A2A38),
            veilTop: Color(0xE0122230),
            veilMid: Color(0x99182430),
            veilBottom: Color(0xCC152430),
            glow: Color(0xFFC5D6E4),
            mote: Color(0xFFD0DEE8),
            cloud: Color(0xFFD5E0E8),
          ),
        IslandWeather.storm => const _SkyGrade(
            skyTop: Color(0xFF0E1822),
            skyBottom: Color(0xFF15202A),
            veilTop: Color(0xF00C1620),
            veilMid: Color(0xCC121C28),
            veilBottom: Color(0xE0101A24),
            glow: Color(0xFFE8F2FA),
            mote: Color(0xFFD6E4F0),
            cloud: Color(0xFFC9D5E0),
          ),
        IslandWeather.lightSnow => const _SkyGrade(
            skyTop: Color(0xFF243246),
            skyBottom: Color(0xFF2A3848),
            veilTop: Color(0x99243246),
            veilMid: Color(0x44202838),
            veilBottom: Color(0x8824303C),
            glow: Color(0xFFF4F7FB),
            mote: Color(0xFFFFFFFF),
            cloud: Color(0xFFF7FAFC),
          ),
        IslandWeather.heavySnow => const _SkyGrade(
            skyTop: Color(0xFF2A3644),
            skyBottom: Color(0xFF303C48),
            veilTop: Color(0xCC2C3846),
            veilMid: Color(0x8828303C),
            veilBottom: Color(0xBBD5DEE6),
            glow: Color(0xFFF7FBFF),
            mote: Color(0xFFFFFFFF),
            cloud: Color(0xFFF4F8FB),
          ),
        IslandWeather.windy => const _SkyGrade(
            skyTop: Color(0xFF1C3148),
            skyBottom: Color(0xFF24384C),
            veilTop: Color(0xB81C334C),
            veilMid: Color(0x4418283C),
            veilBottom: Color(0x88203044),
            glow: Color(0xFFE4EEF8),
            mote: Color(0xFFD6E6F4),
            cloud: Color(0xFFE7F1F8),
          ),
        IslandWeather.overcast => const _SkyGrade(
            skyTop: Color(0xFF243246),
            skyBottom: Color(0xFF2C3A4C),
            veilTop: Color(0xC0243246),
            veilMid: Color(0x55222E40),
            veilBottom: Color(0x99243040),
            glow: Color(0xFFD5DEE8),
            mote: Color(0xFFC5D2DE),
            cloud: Color(0xFFDCE6EE),
          ),
        _ => const _SkyGrade(
            skyTop: Color(0xFF1B2C4E),
            skyBottom: Color(0xFF15243F),
            veilTop: Color(0xC01B2C4E),
            veilMid: Color(0x4414263C),
            veilBottom: Color(0x99142638),
            glow: Color(0xFFF4F7FF),
            mote: Color(0xFFFFF4C8),
            cloud: Color(0xFFEAF1FA),
          ),
      };
    }
    return switch (weather) {
      IslandWeather.sunny => const _SkyGrade(
          skyTop: Color(0xFFFFF3D2),
          skyBottom: Color(0xFFB7E4FF),
          veilTop: Color(0x66FFF6DE),
          veilMid: Color(0x14FFFFFF),
          veilBottom: Color(0x55E7F6FF),
          glow: Color(0xFFFFE08A),
          mote: Color(0xFFFFF1C2),
          cloud: Color(0xFFFFFFFF),
        ),
      IslandWeather.overcast => const _SkyGrade(
          skyTop: Color(0xFFC5D0D8),
          skyBottom: Color(0xFFD5DEE6),
          veilTop: Color(0x99C5D0D8),
          veilMid: Color(0x55D7E0E6),
          veilBottom: Color(0x88C9D3DB),
          glow: Color(0xFFE7EEF2),
          mote: Color(0xFFD5DEE6),
          cloud: Color(0xFFF4F7F8),
        ),
      IslandWeather.drizzle => const _SkyGrade(
          skyTop: Color(0xFF8EA8B8),
          skyBottom: Color(0xFFB7C9D4),
          veilTop: Color(0xA08EA8B8),
          veilMid: Color(0x55879EAE),
          veilBottom: Color(0x997F9AAB),
          glow: Color(0xFFD5E4EE),
          mote: Color(0xFFD0DEE8),
          cloud: Color(0xFFE8F0F4),
        ),
      IslandWeather.heavyRain => const _SkyGrade(
          skyTop: Color(0xFF607888),
          skyBottom: Color(0xFF8AA0AE),
          veilTop: Color(0xC05A7080),
          veilMid: Color(0x88607080),
          veilBottom: Color(0xBB546878),
          glow: Color(0xFFD0DEE8),
          mote: Color(0xFFD5E2EC),
          cloud: Color(0xFFE4EEF4),
        ),
      IslandWeather.storm => const _SkyGrade(
          skyTop: Color(0xFF3E5160),
          skyBottom: Color(0xFF5C7382),
          veilTop: Color(0xE0344856),
          veilMid: Color(0xAA3A4C5A),
          veilBottom: Color(0xCC2C3C48),
          glow: Color(0xFFE7F2FA),
          mote: Color(0xFFD6E4F0),
          cloud: Color(0xFFD5E0E8),
        ),
      IslandWeather.lightSnow => const _SkyGrade(
          skyTop: Color(0xFFE7EEF3),
          skyBottom: Color(0xFFD5E0E8),
          veilTop: Color(0x99F4F8FB),
          veilMid: Color(0x44FFFFFF),
          veilBottom: Color(0xAAE7EEF4),
          glow: Color(0xFFFFFFFF),
          mote: Color(0xFFFFFFFF),
          cloud: Color(0xFFFFFFFF),
        ),
      IslandWeather.heavySnow => const _SkyGrade(
          skyTop: Color(0xFFD5DEE6),
          skyBottom: Color(0xFFE8EEF2),
          veilTop: Color(0xCCD7E1E8),
          veilMid: Color(0x99E4EAF0),
          veilBottom: Color(0xDDF7FBFD),
          glow: Color(0xFFFFFFFF),
          mote: Color(0xFFFFFFFF),
          cloud: Color(0xFFF7FBFF),
        ),
      IslandWeather.windy => const _SkyGrade(
          skyTop: Color(0xFFD7E7F4),
          skyBottom: Color(0xFFC5D8EA),
          veilTop: Color(0x66E7F2FA),
          veilMid: Color(0x22FFFFFF),
          veilBottom: Color(0x66D5E6F4),
          glow: Color(0xFFEAF6FF),
          mote: Color(0xFFFFFFFF),
          cloud: Color(0xFFF7FBFF),
        ),
      IslandWeather.softCloud => const _SkyGrade(
          skyTop: Color(0xFFD9F0FF),
          skyBottom: Color(0xFFA8D9F5),
          veilTop: Color(0x66F4FBFF),
          veilMid: Color(0x14FFFFFF),
          veilBottom: Color(0x73E7F3FF),
          glow: Color(0xFFFFF6D8),
          mote: Color(0xFFFFFFFF),
          cloud: Color(0xFFFFFFFF),
        ),
    };
  }
}

class _WeatherAtmospherePainter extends CustomPainter {
  _WeatherAtmospherePainter({
    required this.phase,
    required this.weather,
    required this.isDay,
    required this.grade,
  });

  final double phase;
  final IslandWeather weather;
  final bool isDay;
  final _SkyGrade grade;

  @override
  void paint(Canvas canvas, Size size) {
    _glow(canvas, size);
    if (!isDay && !_blocksSky(weather)) {
      _stars(canvas, size);
    }
    if (weather != IslandWeather.drizzle && weather != IslandWeather.storm) {
      _clouds(canvas, size);
    }
    switch (weather) {
      case IslandWeather.sunny:
        if (isDay) {
          _rays(canvas, size);
          _motes(canvas, size, count: 8, lift: true);
        }
      case IslandWeather.softCloud:
        _motes(canvas, size, count: 5, lift: false);
      case IslandWeather.overcast:
        _fog(canvas, size);
      case IslandWeather.drizzle:
        _rain(canvas, size,
            count: 18, speed: 1.35, length: 16, slant: 5, alpha: 0.38);
        _ripples(canvas, size);
      case IslandWeather.heavyRain:
        _rain(canvas, size,
            count: 36, speed: 1.9, length: 24, slant: 8, alpha: 0.55);
        _ripples(canvas, size, count: 5);
      case IslandWeather.storm:
        _rain(canvas, size,
            count: 52, speed: 2.5, length: 30, slant: 12, alpha: 0.72);
        _wind(canvas, size);
        _lightning(canvas, size);
        _ripples(canvas, size, count: 6);
      case IslandWeather.lightSnow:
        _snow(canvas, size, count: 16, speed: 0.32, radius: 1.5);
      case IslandWeather.heavySnow:
        _fog(canvas, size);
        _snow(canvas, size, count: 40, speed: 0.55, radius: 2.3);
      case IslandWeather.windy:
        _wind(canvas, size);
        _motes(canvas, size, count: 6, lift: false);
    }
    _vignette(canvas, size);
  }

  void _glow(Canvas canvas, Size size) {
    final drift = math.sin(phase * math.pi * 2) * 0.04;
    final center = isDay
        ? Alignment(-0.62 + drift, -0.78)
        : Alignment(0.58 - drift, -0.68);
    final glowAlpha = switch (weather) {
      IslandWeather.sunny => isDay ? 0.55 : 0.42,
      IslandWeather.softCloud => isDay ? 0.36 : 0.28,
      IslandWeather.windy => 0.3,
      IslandWeather.overcast => 0.16,
      IslandWeather.drizzle => 0.12,
      IslandWeather.heavyRain => 0.08,
      IslandWeather.storm => 0.05,
      IslandWeather.lightSnow => isDay ? 0.34 : 0.22,
      IslandWeather.heavySnow => 0.18,
    };
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          center: center,
          radius: isDay ? 0.72 : 0.48,
          colors: [
            grade.glow.withValues(alpha: glowAlpha),
            grade.glow.withValues(alpha: 0),
          ],
        ).createShader(rect),
    );
    final showMoon = !isDay && !_blocksSky(weather);
    if (showMoon) {
      final moon = Offset(size.width * (0.72 + drift), size.height * 0.16);
      canvas.drawCircle(
        moon,
        13,
        Paint()..color = grade.glow.withValues(alpha: 0.92),
      );
      canvas.drawCircle(
        moon.translate(5, -1),
        11,
        Paint()..color = const Color(0xFF1B2C4E).withValues(alpha: 0.55),
      );
    } else if (isDay && weather == IslandWeather.sunny) {
      canvas.drawCircle(
        Offset(size.width * (0.22 + drift), size.height * 0.16),
        16,
        Paint()..color = grade.glow.withValues(alpha: 0.9),
      );
    }
  }

  void _rays(Canvas canvas, Size size) {
    final origin = Offset(size.width * 0.22, size.height * 0.16);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 1.4
      ..color = grade.glow.withValues(alpha: 0.28);
    canvas.save();
    canvas.translate(origin.dx, origin.dy);
    canvas.rotate(phase * math.pi * 2 * 0.15);
    for (var i = 0; i < 8; i++) {
      canvas.rotate(math.pi / 4);
      canvas.drawLine(const Offset(22, 0), const Offset(54, 0), paint);
    }
    canvas.restore();
  }

  void _clouds(Canvas canvas, Size size) {
    final count =
        weather == IslandWeather.overcast || weather == IslandWeather.heavySnow
            ? 4
            : 3;
    final speed =
        weather == IslandWeather.windy || weather == IslandWeather.heavyRain
            ? 0.22
            : 0.07;
    final alpha = switch (weather) {
      IslandWeather.sunny => 0.28,
      IslandWeather.overcast => 0.5,
      IslandWeather.windy => 0.34,
      IslandWeather.heavyRain => 0.46,
      IslandWeather.heavySnow => 0.55,
      IslandWeather.lightSnow => 0.36,
      _ => isDay ? 0.4 : 0.22,
    };
    for (var i = 0; i < count; i++) {
      final t = (phase * speed + i * 0.28) % 1.0;
      final cx = size.width * (-0.15 + t * 1.3);
      final cy = size.height * (0.08 + i * 0.07);
      _cloud(
        canvas,
        Offset(cx, cy),
        0.85 + (i % 2) * 0.35,
        alpha,
      );
    }
  }

  void _cloud(Canvas canvas, Offset origin, double scale, double alpha) {
    final paint = Paint()..color = grade.cloud.withValues(alpha: alpha);
    canvas.drawCircle(origin, 18 * scale, paint);
    canvas.drawCircle(
        origin.translate(16 * scale, 3 * scale), 14 * scale, paint);
    canvas.drawCircle(
        origin.translate(-14 * scale, 5 * scale), 12 * scale, paint);
    canvas.drawCircle(
        origin.translate(2 * scale, 8 * scale), 15 * scale, paint);
  }

  void _stars(Canvas canvas, Size size) {
    for (var i = 0; i < 16; i++) {
      final twinkle =
          0.25 + 0.75 * (0.5 + 0.5 * math.sin(phase * math.pi * 4 + i));
      final x = size.width * ((i * 0.137) % 1.0);
      final y = size.height * (0.05 + (i % 6) * 0.055);
      canvas.drawCircle(
        Offset(x, y),
        i % 4 == 0 ? 1.6 : 1.0,
        Paint()..color = grade.mote.withValues(alpha: 0.35 * twinkle),
      );
    }
  }

  void _motes(Canvas canvas, Size size,
      {required int count, required bool lift}) {
    for (var i = 0; i < count; i++) {
      final t = (phase * 0.35 + i * 0.12) % 1.0;
      final x = size.width *
          ((0.12 + i * 0.11 + math.sin(t * math.pi * 2) * 0.02) % 1.0);
      final y = lift
          ? size.height * (0.82 - t * 0.62)
          : size.height *
              (0.28 + (i % 4) * 0.12 + math.sin(t * math.pi * 2) * 0.02);
      canvas.drawCircle(
        Offset(x, y),
        1.2 + (i % 3) * 0.45,
        Paint()..color = grade.mote.withValues(alpha: 0.28),
      );
    }
  }

  void _fog(Canvas canvas, Size size) {
    final paint = Paint()..color = grade.cloud.withValues(alpha: 0.16);
    for (var i = 0; i < 3; i++) {
      final t = (phase * 0.08 + i * 0.33) % 1.0;
      final rect = Rect.fromCenter(
        center: Offset(size.width * t, size.height * (0.22 + i * 0.16)),
        width: size.width * 0.72,
        height: size.height * 0.12,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(40)),
        paint,
      );
    }
  }

  void _rain(
    Canvas canvas,
    Size size, {
    required int count,
    required double speed,
    required double length,
    required double slant,
    required double alpha,
  }) {
    final paint = Paint()
      ..strokeWidth = length > 22 ? 1.5 : 1.1
      ..strokeCap = StrokeCap.round
      ..color = const Color(0xFFE7F3FA).withValues(alpha: alpha);
    for (var i = 0; i < count; i++) {
      final t = (phase * speed + i * (1 / count)) % 1.0;
      final x = size.width * ((i * 0.061) % 1.0);
      final y = size.height * t;
      canvas.drawLine(Offset(x, y), Offset(x - slant, y + length), paint);
    }
  }

  void _snow(
    Canvas canvas,
    Size size, {
    required int count,
    required double speed,
    required double radius,
  }) {
    final paint = Paint()..color = Colors.white.withValues(alpha: 0.82);
    for (var i = 0; i < count; i++) {
      final t = (phase * speed + i * (1 / count)) % 1.0;
      final sway = math.sin(phase * math.pi * 2 + i) * 10;
      final x = size.width * ((i * 0.073) % 1.0) + sway;
      final y = size.height * t;
      canvas.drawCircle(Offset(x, y), radius + (i % 3) * 0.35, paint);
    }
  }

  void _lightning(Canvas canvas, Size size) {
    final pulse = math.sin(phase * math.pi * 2 * 3);
    if (pulse < 0.86) return;
    final alpha = ((pulse - 0.86) / 0.14).clamp(0.0, 1.0);
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = const Color(0xFFEAF4FF).withValues(alpha: 0.28 * alpha),
    );
    final startX = size.width * 0.62;
    final path = Path()..moveTo(startX, size.height * 0.08);
    var x = startX;
    var y = size.height * 0.08;
    for (var i = 0; i < 5; i++) {
      x += (i.isEven ? -18 : 22);
      y += size.height * 0.07;
      path.lineTo(x, y);
    }
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round
        ..color = Colors.white.withValues(alpha: 0.85 * alpha),
    );
  }

  void _ripples(Canvas canvas, Size size, {int count = 3}) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = Colors.white.withValues(alpha: 0.16);
    for (var i = 0; i < count; i++) {
      final t = (phase * 0.7 + i * 0.33) % 1.0;
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(size.width * (0.3 + i * 0.2), size.height * 0.78),
          width: 10 + t * 36,
          height: 4 + t * 10,
        ),
        paint,
      );
    }
  }

  void _wind(Canvas canvas, Size size) {
    final paint = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 1.3
      ..color = Colors.white.withValues(alpha: 0.32);
    for (var i = 0; i < 7; i++) {
      final t = (phase * 0.85 + i * 0.13) % 1.0;
      final y = size.height * (0.16 + i * 0.09);
      final x = size.width * (t * 1.2 - 0.1);
      canvas.drawLine(Offset(x, y), Offset(x + 28 + (i % 3) * 8, y - 1), paint);
    }
  }

  void _vignette(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(0, -0.05),
          radius: 1.05,
          colors: [
            const Color(0x00000000),
            (isDay ? const Color(0xFF6E97B8) : const Color(0xFF0C1828))
                .withValues(alpha: isDay ? 0.22 : 0.45),
          ],
          stops: const [0.58, 1],
        ).createShader(rect),
    );
  }

  bool _blocksSky(IslandWeather weather) {
    return weather == IslandWeather.drizzle ||
        weather == IslandWeather.heavyRain ||
        weather == IslandWeather.storm ||
        weather == IslandWeather.overcast ||
        weather == IslandWeather.heavySnow;
  }

  @override
  bool shouldRepaint(covariant _WeatherAtmospherePainter oldDelegate) {
    return oldDelegate.phase != phase ||
        oldDelegate.weather != weather ||
        oldDelegate.isDay != isDay;
  }
}

/// 根据 slot 顺序判断是否用 Flame 渲染副岛。
bool worldPreviewUseFlameForStorySlot({
  required WorldPreviewQuality quality,
  required String slotId,
  required int slotIndexAmongActive,
}) {
  final max = WorldPreviewPerformance.maxFlameStoryIslands(quality);
  return slotIndexAmongActive < max;
}

int storySlotFlameIndex(String slotId) {
  return WorldIslandLayout.storyRankSlotIds.indexOf(slotId);
}
