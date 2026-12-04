import 'package:flutter/material.dart';

import '../../core/app_routes.dart';
import '../../core/audy_theme.dart';
import '../../core/audy_ui.dart';
import '../../services/auth_service.dart';
import '../../services/web_admin_service.dart';
import '../../state/audy_controller.dart';

class WebAdminAccessPage extends StatefulWidget {
  const WebAdminAccessPage({
    super.key,
    required this.authService,
    this.adminService,
  });

  final AuthService authService;
  final WebAdminService? adminService;

  @override
  State<WebAdminAccessPage> createState() => _WebAdminAccessPageState();
}

class _WebAdminAccessPageState extends State<WebAdminAccessPage> {
  late final _service = widget.adminService ?? WebAdminService();
  final _password = TextEditingController();
  String? _grant;
  String? _errorKey;
  bool _busy = false;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _unlock() async {
    if (_busy) return;
    final password = _password.text;
    if (password.isEmpty) {
      setState(() => _errorKey = 'web_admin_enter_password');
      return;
    }
    setState(() {
      _busy = true;
      _errorKey = null;
    });
    try {
      final grant = await _service.unlock(password);
      if (!mounted) return;
      _password.clear();
      _grant = grant;
    } on WebAdminRequestException catch (error) {
      _errorKey = switch (error.status) {
        401 => 'web_admin_wrong_password',
        429 => 'web_admin_wait',
        _ => 'web_admin_unavailable',
      };
    } catch (_) {
      _errorKey = 'web_admin_unavailable';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _signIn(AppMode mode) async {
    final grant = _grant;
    if (_busy || grant == null) return;
    final controller = AudyScope.of(context);
    setState(() {
      _busy = true;
      _errorKey = null;
    });
    try {
      final token = await _service.signIn(grant, mode);
      if (!mounted) return;
      final profile = await widget.authService.adoptWebDemoSession(
        token,
        expectedMode: mode,
      );
      await controller.setUser(profile);
      if (!mounted) return;
      Navigator.of(
        context,
      ).pushNamedAndRemoveUntil(AppRoutes.dashboard, (_) => false);
    } on WebAdminRequestException catch (error) {
      _grant = null;
      _errorKey = error.status == 401
          ? 'web_admin_expired'
          : 'web_admin_sign_in_failed';
    } catch (_) {
      _grant = null;
      _errorKey = 'web_admin_sign_in_failed';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tr = AudyScope.of(context).tr;
    final errorKey = _errorKey;
    final unlocked = _grant != null;
    return PopScope(
      canPop: !_busy,
      child: AudyResponsivePage(
        builder: (context, adaptive) => ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: AudyPanel(
            adaptive: adaptive,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: AudyBackButton(
                    label: tr('back'),
                    onPressed: () {
                      if (!_busy) Navigator.of(context).pop();
                    },
                  ),
                ),
                const SizedBox(height: 16),
                Text(tr('web_admin_title'), style: AudyTypography.headingLarge),
                const SizedBox(height: 8),
                Text(
                  tr(
                    unlocked ? 'web_admin_choose_account' : 'web_admin_prompt',
                  ),
                  style: AudyTypography.bodyMedium,
                ),
                if (errorKey != null) ...[
                  const SizedBox(height: 12),
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      tr(errorKey),
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 20),
                if (unlocked) ...[
                  FilledButton.icon(
                    onPressed: _busy ? null : () => _signIn(AppMode.child),
                    icon: const Icon(Icons.child_care_outlined),
                    label: Text(tr('web_admin_student')),
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: _busy ? null : () => _signIn(AppMode.caretaker),
                    icon: const Icon(Icons.supervisor_account_outlined),
                    label: Text(tr('web_admin_caretaker')),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(48, 48),
                    ),
                  ),
                ] else ...[
                  TextField(
                    controller: _password,
                    enabled: !_busy,
                    obscureText: true,
                    autocorrect: false,
                    enableSuggestions: false,
                    textInputAction: TextInputAction.go,
                    onSubmitted: (_) => _unlock(),
                    decoration: InputDecoration(
                      labelText: tr('web_admin_password'),
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: _busy ? null : _unlock,
                    child: Text(tr('web_admin_unlock')),
                  ),
                ],
                if (_busy) ...[
                  const SizedBox(height: 16),
                  const LinearProgressIndicator(),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
