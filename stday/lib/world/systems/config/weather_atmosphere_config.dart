import 'package:flutter/material.dart';

import '../../../core/constants/island_weather.dart';
import '../../../core/weather/real_weather_snapshot.dart';
import 'mood_atmosphere_config.dart';

/// 将真实天气映射为岛屿氛围预设。
class WeatherAtmosphereConfig {
  WeatherAtmosphereConfig._();

  static IslandWeather weatherFromSnapshot(RealWeatherSnapshot weather) {
    final code = weather.weatherCode;
    final precipitation = _precipitationKind(code);
    if (precipitation != null) return precipitation;
    if (weather.windSpeedKmh >= 40) return IslandWeather.windy;
    if (code == 0) {
      return weather.isDay ? IslandWeather.sunny : IslandWeather.softCloud;
    }
    if (code <= 3) return IslandWeather.softCloud;
    if (code == 45 || code == 48) return IslandWeather.overcast;
    return IslandWeather.softCloud;
  }

  /// Open-Meteo / WMO 天气码。降水优先于大风，避免暴雨被画成晴风。
  static IslandWeather? _precipitationKind(int code) {
    return switch (code) {
      51 || 53 || 56 || 61 || 80 => IslandWeather.drizzle,
      55 || 63 || 65 || 66 || 67 || 81 => IslandWeather.heavyRain,
      82 || 95 || 96 || 99 => IslandWeather.storm,
      71 || 77 || 85 => IslandWeather.lightSnow,
      73 || 75 || 86 => IslandWeather.heavySnow,
      _ => null,
    };
  }

  static MoodAtmospherePreset fromSnapshot(RealWeatherSnapshot weather) {
    return _presetForWeather(weatherFromSnapshot(weather), weather.isDay);
  }

  /// 真实天气驱动天空/降水/风，心情保留波浪与色调微调。
  static MoodAtmospherePreset blendWithMood(
    RealWeatherSnapshot weather,
    MoodAtmospherePreset mood,
  ) {
    final base = fromSnapshot(weather);
    return MoodAtmospherePreset(
      skyTop: Color.lerp(mood.skyTop, base.skyTop, 0.72)!,
      skyBottom: Color.lerp(mood.skyBottom, base.skyBottom, 0.72)!,
      sunIntensity: base.sunIntensity,
      cloudDensity: base.cloudDensity,
      windStrength: base.windStrength,
      waveIntensity: (base.waveIntensity + mood.waveIntensity) / 2,
      particlePreset: base.particlePreset,
      rain: base.rain,
      lifePreset: base.lifePreset,
      fogOpacity: base.fogOpacity,
    );
  }

  static MoodAtmospherePreset _presetForWeather(
    IslandWeather kind,
    bool isDay,
  ) {
    return switch (kind) {
      IslandWeather.sunny => MoodAtmospherePreset(
          skyTop: const Color(0xFF87CEEB),
          skyBottom: const Color(0xFFFFF8E7),
          sunIntensity: isDay ? 1.15 : 0.35,
          cloudDensity: 0.08,
          windStrength: 0.12,
          waveIntensity: 0.42,
          particlePreset: isDay ? 'golden_sparkle' : 'starglow',
          rain: false,
          lifePreset: isDay ? 'seagulls' : 'starglow',
          fogOpacity: 0,
        ),
      IslandWeather.softCloud => MoodAtmospherePreset(
          skyTop: const Color(0xFFB8D4E8),
          skyBottom: const Color(0xFFE8F4FA),
          sunIntensity: isDay ? 0.78 : 0.28,
          cloudDensity: 0.38,
          windStrength: 0.18,
          waveIntensity: 0.34,
          particlePreset: 'bloom',
          rain: false,
          lifePreset: 'breeze',
          fogOpacity: 0.04,
        ),
      IslandWeather.overcast => const MoodAtmospherePreset(
          skyTop: Color(0xFF9EACB5),
          skyBottom: Color(0xFFDDE3E8),
          sunIntensity: 0.38,
          cloudDensity: 0.78,
          windStrength: 0.22,
          waveIntensity: 0.30,
          particlePreset: 'wind_leaves',
          rain: false,
          lifePreset: 'wind',
          fogOpacity: 0.18,
        ),
      IslandWeather.drizzle => const MoodAtmospherePreset(
          skyTop: Color(0xFF78909C),
          skyBottom: Color(0xFFB0BEC5),
          sunIntensity: 0.32,
          cloudDensity: 0.88,
          windStrength: 0.28,
          waveIntensity: 0.48,
          particlePreset: 'soft_rain',
          rain: true,
          lifePreset: 'drizzle',
          fogOpacity: 0.24,
        ),
      IslandWeather.heavyRain => const MoodAtmospherePreset(
          skyTop: Color(0xFF546E7A),
          skyBottom: Color(0xFF90A4AE),
          sunIntensity: 0.16,
          cloudDensity: 0.94,
          windStrength: 0.46,
          waveIntensity: 0.7,
          particlePreset: 'heavy_rain',
          rain: true,
          lifePreset: 'drizzle',
          fogOpacity: 0.32,
        ),
      IslandWeather.storm => const MoodAtmospherePreset(
          skyTop: Color(0xFF37474F),
          skyBottom: Color(0xFF607D8B),
          sunIntensity: 0.08,
          cloudDensity: 1,
          windStrength: 0.92,
          waveIntensity: 0.86,
          particlePreset: 'storm',
          rain: true,
          lifePreset: 'wind',
          fogOpacity: 0.4,
        ),
      IslandWeather.lightSnow => const MoodAtmospherePreset(
          skyTop: Color(0xFFD7E3EA),
          skyBottom: Color(0xFFF4F7F8),
          sunIntensity: 0.42,
          cloudDensity: 0.5,
          windStrength: 0.16,
          waveIntensity: 0.22,
          particlePreset: 'light_snow',
          rain: false,
          lifePreset: 'breeze',
          fogOpacity: 0.16,
        ),
      IslandWeather.heavySnow => const MoodAtmospherePreset(
          skyTop: Color(0xFFB0BEC5),
          skyBottom: Color(0xFFECEFF1),
          sunIntensity: 0.18,
          cloudDensity: 0.84,
          windStrength: 0.34,
          waveIntensity: 0.26,
          particlePreset: 'heavy_snow',
          rain: false,
          lifePreset: 'wind',
          fogOpacity: 0.42,
        ),
      IslandWeather.windy => const MoodAtmospherePreset(
          skyTop: Color(0xFF90A4AE),
          skyBottom: Color(0xFFCFD8DC),
          sunIntensity: 0.52,
          cloudDensity: 0.62,
          windStrength: 0.88,
          waveIntensity: 0.56,
          particlePreset: 'wind_leaves',
          rain: false,
          lifePreset: 'wind',
          fogOpacity: 0.1,
        ),
    };
  }
}
