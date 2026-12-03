import 'package:flutter_test/flutter_test.dart';
import 'package:stday/features/auth/auth_attempt_guard.dart';

void main() {
  test('连续失败 5 次后锁定 15 分钟', () {
    final clock = DateTime(2026, 12, 3, 10);
    final guard = AuthAttemptGuard(now: () => clock);

    for (var i = 0; i < 4; i++) {
      guard.recordFailure();
    }
    expect(guard.isLocked, isFalse);

    guard.recordFailure();
    expect(guard.isLocked, isTrue);
    expect(guard.message, '尝试次数过多，请 15 分钟后再试');
    expect(guard.lockedUntil, clock.add(const Duration(minutes: 15)));
  });

  test('锁定结束后可以重新尝试', () {
    var clock = DateTime(2026, 12, 3, 10);
    final guard = AuthAttemptGuard(now: () => clock);
    guard.lockNow();
    expect(guard.isLocked, isTrue);

    clock = clock.add(const Duration(minutes: 15));
    expect(guard.isLocked, isFalse);
    expect(guard.message, isNull);
  });
}
