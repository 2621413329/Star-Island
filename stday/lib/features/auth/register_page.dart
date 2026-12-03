import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api/api_client.dart';
import '../../core/theme/mood_theme.dart';
import '../../data/repositories/app_repository.dart';
import '../../design_system/companion_avatar.dart';
import '../../design_system/password_text_field.dart';
import '../../design_system/island_chip.dart';
import '../../design_system/island_decorations.dart';
import '../../design_system/legal_agreement.dart';
import '../../providers/app_providers.dart';
import '../../providers/auth_provider.dart';
import 'auth_attempt_guard.dart';

class RegisterPage extends ConsumerStatefulWidget {
  const RegisterPage({super.key});

  @override
  ConsumerState<RegisterPage> createState() => _RegisterPageState();
}

class _RegisterPageState extends ConsumerState<RegisterPage> {
  final _userCtrl = TextEditingController();
  final _nickCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();
  bool _loading = false;
  bool _agreedToTerms = false;
  bool _showConsentError = false;
  String? _error;
  Timer? _unlockTimer;
  final _guard = AuthAttemptGate.instance;

  @override
  void initState() {
    super.initState();
    _restoreGuard();
  }

  Future<void> _restoreGuard() async {
    await _guard.load();
    if (!mounted) return;
    setState(() => _error = _guard.register.message ?? _error);
    _armUnlockTimer();
  }

  void _armUnlockTimer() {
    _unlockTimer?.cancel();
    final until = _guard.register.lockedUntil;
    if (until == null || !until.isAfter(DateTime.now())) return;
    _unlockTimer = Timer(until.difference(DateTime.now()), () {
      if (!mounted) return;
      setState(() => _error = _guard.register.message);
    });
  }

  @override
  void dispose() {
    _unlockTimer?.cancel();
    _userCtrl.dispose();
    _nickCtrl.dispose();
    _passCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final username = _userCtrl.text.trim();
    final nickname = _nickCtrl.text.trim();
    final password = _passCtrl.text;
    final confirm = _confirmCtrl.text;
    if (!_agreedToTerms) {
      setState(() {
        _showConsentError = true;
        _error = null;
      });
      return;
    }
    final blocked = _guard.register.message;
    if (blocked != null) {
      setState(() => _error = blocked);
      return;
    }
    if (username.length < 3 || password.length < 6) {
      setState(() {
        _error = '用户名至少3位，密码至少6位';
        _showConsentError = false;
      });
      return;
    }
    if (nickname.isEmpty) {
      setState(() => _error = '请填写昵称');
      return;
    }
    if (password != confirm) {
      setState(() => _error = '两次输入的密码不一致');
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final token = await ref.read(authRepositoryProvider).register(
            username: username,
            nickname: nickname,
            password: password,
          );
      await ref.read(authProvider.notifier).setToken(token);
      await _guard.registerSuccess();
      await ref.read(profileProvider.notifier).refresh();
      if (!mounted) return;
      context.go('/island');
    } on ApiException catch (e) {
      if (e.statusCode == 429) {
        await _guard.registerLocked();
      } else {
        await _guard.registerFailure();
      }
      if (!mounted) return;
      setState(() => _error = _guard.register.message ?? e.message);
      _armUnlockTimer();
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    const palette = defaultPalette;
    return Scaffold(
      resizeToAvoidBottomInset: true,
      body: IslandScaffold(
        palette: palette,
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
              return SingleChildScrollView(
                physics: keyboardOpen
                    ? const AlwaysScrollableScrollPhysics(
                        parent: BouncingScrollPhysics(),
                      )
                    : const NeverScrollableScrollPhysics(),
                padding: EdgeInsets.fromLTRB(
                  20,
                  8,
                  20,
                  16 + MediaQuery.viewInsetsOf(context).bottom,
                ),
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: constraints.maxHeight),
                  child: Column(
                    children: [
                      IslandGlassCard(
                        palette: palette,
                        padding: const EdgeInsets.fromLTRB(20, 12, 20, 14),
                        child: Column(
                          children: [
                            CompanionAvatar(
                              style: 'chibi',
                              size: 112,
                              palette: palette,
                              gender: ref
                                  .watch(profileProvider)
                                  .valueOrNull
                                  ?.gender,
                            ),
                            const SizedBox(height: 10),
                            const Text(
                              '注册',
                              style: TextStyle(
                                  fontSize: 24,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 2),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 18),
                      TextField(
                        controller: _userCtrl,
                        decoration: InputDecoration(
                          labelText: '用户名',
                          hintText: '用于登录，至少3位',
                          filled: true,
                          fillColor: palette.card,
                          border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(18)),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _nickCtrl,
                        decoration: InputDecoration(
                          labelText: '昵称',
                          hintText: '在页面中展示的名称',
                          filled: true,
                          fillColor: palette.card,
                          border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(18)),
                        ),
                      ),
                      const SizedBox(height: 12),
                      PasswordTextField(
                        controller: _passCtrl,
                        fillColor: palette.card,
                      ),
                      const SizedBox(height: 12),
                      PasswordTextField(
                        controller: _confirmCtrl,
                        labelText: '确认密码',
                        fillColor: palette.card,
                      ),
                      if (_error != null) ...[
                        const SizedBox(height: 12),
                        Text(_error!,
                            style: const TextStyle(
                                color: Colors.redAccent, fontSize: 13)),
                      ],
                      const SizedBox(height: 14),
                      LegalConsentRow(
                        checked: _agreedToTerms,
                        palette: palette,
                        showError: _showConsentError,
                        onChanged: (value) {
                          setState(() {
                            _agreedToTerms = value;
                            if (value) _showConsentError = false;
                          });
                        },
                      ),
                      const SizedBox(height: 16),
                      IslandPrimaryAction(
                        label: '注册并上岛',
                        loading: _loading,
                        palette: palette,
                        onPressed:
                            _loading || _guard.register.isLocked ? null : _submit,
                      ),
                      const SizedBox(height: 8),
                      TextButton(
                        onPressed: _loading ? null : () => context.go('/auth'),
                        child: const Text('已有账号？去登录'),
                      ),
                      const Spacer(),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
