import 'package:shared_preferences/shared_preferences.dart';

/// 登录 / 注册页的本地防爆破：连续失败后锁定一段时间，重启应用也不会清掉。
class AuthAttemptGuard {
  AuthAttemptGuard({DateTime Function()? now}) : _now = now ?? DateTime.now;

  static const failureLimit = 5;
  static const lockFor = Duration(minutes: 15);

  final DateTime Function() _now;

  int failures = 0;
  DateTime? lockedUntil;

  bool get isLocked {
    final until = lockedUntil;
    if (until == null) return false;
    if (_now().isBefore(until)) return true;
    lockedUntil = null;
    failures = 0;
    return false;
  }

  String? get message {
    if (!isLocked) return null;
    final left = lockedUntil!.difference(_now());
    final minutes = (left.inSeconds / 60).ceil().clamp(1, 15);
    return '尝试次数过多，请 $minutes 分钟后再试';
  }

  void recordFailure() {
    if (isLocked) return;
    failures += 1;
    if (failures >= failureLimit) {
      lockedUntil = _now().add(lockFor);
    }
  }

  void lockNow() {
    failures = failureLimit;
    lockedUntil = _now().add(lockFor);
  }

  void recordSuccess() {
    failures = 0;
    lockedUntil = null;
  }
}

class AuthAttemptGate {
  AuthAttemptGate._();

  static final AuthAttemptGate instance = AuthAttemptGate._();

  static const _loginFailuresKey = 'auth_guard_login_failures';
  static const _loginLockKey = 'auth_guard_login_locked_until';
  static const _registerFailuresKey = 'auth_guard_register_failures';
  static const _registerLockKey = 'auth_guard_register_locked_until';

  final AuthAttemptGuard login = AuthAttemptGuard();
  final AuthAttemptGuard register = AuthAttemptGuard();

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    _read(prefs, login, _loginFailuresKey, _loginLockKey);
    _read(prefs, register, _registerFailuresKey, _registerLockKey);
  }

  Future<void> loginFailure() async {
    login.recordFailure();
    await _write(login, _loginFailuresKey, _loginLockKey);
  }

  Future<void> loginLocked() async {
    login.lockNow();
    await _write(login, _loginFailuresKey, _loginLockKey);
  }

  Future<void> loginSuccess() async {
    login.recordSuccess();
    await _write(login, _loginFailuresKey, _loginLockKey);
  }

  Future<void> registerFailure() async {
    register.recordFailure();
    await _write(register, _registerFailuresKey, _registerLockKey);
  }

  Future<void> registerLocked() async {
    register.lockNow();
    await _write(register, _registerFailuresKey, _registerLockKey);
  }

  Future<void> registerSuccess() async {
    register.recordSuccess();
    await _write(register, _registerFailuresKey, _registerLockKey);
  }

  void _read(
    SharedPreferences prefs,
    AuthAttemptGuard guard,
    String failuresKey,
    String lockKey,
  ) {
    guard.failures = prefs.getInt(failuresKey) ?? 0;
    final millis = prefs.getInt(lockKey);
    guard.lockedUntil =
        millis == null ? null : DateTime.fromMillisecondsSinceEpoch(millis);
  }

  Future<void> _write(
    AuthAttemptGuard guard,
    String failuresKey,
    String lockKey,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(failuresKey, guard.failures);
    final until = guard.lockedUntil;
    if (until == null) {
      await prefs.remove(lockKey);
    } else {
      await prefs.setInt(lockKey, until.millisecondsSinceEpoch);
    }
  }
}
