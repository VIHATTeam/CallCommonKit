import 'package:flutter/material.dart';

import '../app_controller.dart';

/// Asks for a TOTP code after a token refresh needed MFA, without leaving the current screen.
class ReauthBanner extends StatefulWidget {
  const ReauthBanner({super.key, required this.controller});
  final AppController controller;

  @override
  State<ReauthBanner> createState() => _ReauthBannerState();
}

class _ReauthBannerState extends State<ReauthBanner> {
  final _code = TextEditingController();

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialBanner(
      leading: const Icon(Icons.lock_clock_outlined),
      content: TextField(
        controller: _code,
        keyboardType: TextInputType.number,
        decoration: const InputDecoration(
          labelText: 'Session expired: authenticator code',
        ),
      ),
      actions: [
        TextButton(
          onPressed: widget.controller.busy
              ? null
              : () => widget.controller.submitTotp(_code.text.trim()),
          child: const Text('Verify'),
        ),
      ],
    );
  }
}
