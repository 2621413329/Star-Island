import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:stday/core/constants/companion_base_asset.dart';

void main() {
  test('companionBaseAssetId maps AI emotion ids and legacy expressions', () {
    expect(companionBaseAssetId('kai_xin'), 'kai_xin');
    expect(companionBaseAssetId('happy'), 'kai_xin');
    expect(companionBaseAssetId('hopeful'), 'gan_dong');
    expect(companionBaseAssetId('proud'), 'xing_fen');
    expect(companionBaseAssetId('placeholder'), companionBasePlaceholderId);
  });

  test('companionBaseAssetCandidates prefers male/female then man/woman', () {
    final paths = companionBaseAssetCandidates(
      gender: 'male',
      assetId: 'ping_jing',
    );
    expect(paths.first, 'assets/images/companion/base/male_ping_jing.png');
    expect(paths, contains('assets/images/companion/base/man_ping_jing.png'));
  });

  test('companionBaseAssetPath uses male/female pinyin filename', () {
    expect(
      companionBaseAssetPath(gender: 'female', assetId: 'kai_xin'),
      'assets/images/companion/base/female_kai_xin.png',
    );
    expect(
      companionBaseAssetPath(gender: 'male', assetId: 'ping_jing'),
      'assets/images/companion/base/male_ping_jing.png',
    );
    expect(
      companionBaseAssetPath(gender: 'male', assetId: 'placeholder'),
      'assets/images/companion/base/male__placeholder.png',
    );
  });

  test('companion motion frames are named by gender, mood, and index', () {
    expect(companionMotionFps('happy'), 6);
    expect(companionMotionFps('fen_nu'), 6);
    expect(companionMotionFps('shi_luo'), 2.5);
    expect(
      companionMotionAssetPath(gender: 'male', moodId: 'angry', frame: 2),
      'assets/images/companion/motion/male_fen_nu_2.png',
    );
    expect(
      companionMotionAssetPath(gender: 'yuan', moodId: 'kai_xin', frame: 5),
      'assets/images/companion/motion/yuan_kai_xin_5.png',
    );
    expect(
      companionMotionAssetPath(gender: 'meng', moodId: 'ping_jing', frame: 0),
      'assets/images/companion/motion/meng_ping_jing_0.png',
    );
  });

  test('all four companions have a multi-frame set for every mood', () {
    const prefixes = ['male', 'female', 'yuan', 'meng'];
    const moods = [
      'kai_xin',
      'ping_jing',
      'jiao_lv',
      'ya_li',
      'xing_fen',
      'gan_dong',
      'shi_luo',
      'fen_nu',
    ];
    for (final prefix in prefixes) {
      for (final mood in moods) {
        final first = File('assets/images/companion/motion/${prefix}_${mood}_0.png');
        final fifth = File('assets/images/companion/motion/${prefix}_${mood}_5.png');
        expect(first.existsSync(), isTrue, reason: first.path);
        expect(fifth.existsSync(), isTrue, reason: fifth.path);
      }
    }
    expect(
      File('assets/images/companion/motion/male_kai_xin_7.png').existsSync(),
      isTrue,
    );
  });
}
