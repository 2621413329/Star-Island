import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 底部导航当前 Tab（0=岛屿），用于离屏时暂停 Flame 引擎。
final mainShellTabIndexProvider = StateProvider<int>((ref) => 0);

/// 书写今日日常时为 true。这段时间外层页面不能跟着键盘缩小，
/// 否则底栏和背后整页会被顶起，输入面板再叠一层键盘高度后就会错位。
final storyComposerOpenProvider = StateProvider<bool>((ref) => false);
