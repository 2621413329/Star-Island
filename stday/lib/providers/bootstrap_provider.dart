import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/bootstrap/app_bootstrap.dart';

/// 必须在 [main] 里 override。
final appBootstrapProvider = Provider<AppBootstrap>(
  (ref) => throw StateError('appBootstrapProvider 未在 main 中初始化'),
);
