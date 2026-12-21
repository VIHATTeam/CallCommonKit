import 'package:call_common_kit/call_common_kit.dart';
import 'package:flutter/material.dart';

import '../app_controller.dart';
import '../config.dart';

/// Covers sign-in, optional TOTP, workspace choice and extension choice.
class SignInScreen extends StatefulWidget {
  const SignInScreen({super.key, required this.controller});
  final AppController controller;

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> {
  final _totp = TextEditingController();

  @override
  void dispose() {
    _totp.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final missing = ExampleConfig.missing;
    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: (constraints.maxHeight - 32).clamp(
                  0.0,
                  double.infinity,
                ),
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 480),
                  child: SizedBox(
                    width: double.infinity,
                    child: Card(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const CircleAvatar(
                              radius: 32,
                              child: Icon(Icons.phone_rounded, size: 32),
                            ),
                            const SizedBox(height: 16),
                            Text(
                              'CallCommonKit',
                              textAlign: TextAlign.center,
                              style: Theme.of(context).textTheme.headlineSmall,
                            ),
                            const Text(
                              'Example app',
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 24),
                            if (missing.isNotEmpty)
                              _Banner(
                                'Missing ${missing.join(', ')} in .env.json. Run with '
                                '--dart-define-from-file=.env.json (template: .env.example.json).',
                                isError: true,
                              ),
                            if (c.error != null)
                              _Banner(c.error!, isError: true),
                            if (c.info != null) _Banner(c.info!),
                            if (c.busy &&
                                c.stage != Stage.signedOut &&
                                c.stage != Stage.mfa)
                              const LinearProgressIndicator(),
                            ..._body(c, missing.isEmpty),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buttonLabel(String label) => widget.controller.busy
      ? SizedBox.square(
          dimension: 16,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            semanticsLabel: label,
          ),
        )
      : Text(label);

  Widget _choice(String title, VoidCallback? onTap, {String? subtitle}) => Card(
    color: Theme.of(context).colorScheme.surfaceContainerHighest,
    child: ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      leading: CircleAvatar(
        child: Text(
          title.trim().isEmpty
              ? '?'
              : title.trim().characters.first.toUpperCase(),
        ),
      ),
      title: Text(title),
      subtitle: subtitle == null ? null : Text(subtitle),
      trailing: const Icon(Icons.chevron_right),
      enabled: onTap != null,
      onTap: onTap,
    ),
  );

  List<Widget> _body(AppController c, bool configured) {
    switch (c.stage) {
      case Stage.signedOut:
        return [
          const Text(
            'Debug-only sample sign-in using the account from .env.json.',
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: configured && !c.busy ? c.signIn : null,
            child: _buttonLabel('Sign in'),
          ),
        ];
      case Stage.mfa:
        return [
          TextField(
            controller: _totp,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Authenticator code'),
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: c.busy ? null : () => c.submitTotp(_totp.text.trim()),
            child: _buttonLabel('Verify'),
          ),
        ];
      case Stage.workspace:
        return [
          Text(
            'Choose a workspace',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          for (final w in c.workspaces)
            _choice(w.name, c.busy ? null : () => c.chooseWorkspace(w)),
        ];
      case Stage.extensions:
      case Stage.ready:
        return [
          Text(
            'Choose an extension',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          if (c.extensions.isEmpty && !c.busy)
            TextButton(
              onPressed: c.loadExtensions,
              child: const Text('Reload'),
            ),
          for (final e in c.extensions)
            _choice(
              e.number,
              c.busy ? null : () => c.selectExtension(e),
              subtitle: e.realm,
            ),
          const SizedBox(height: 16),
          OutlinedButton(
            onPressed: c.busy ? null : c.signOut,
            child: const Text('Sign out'),
          ),
        ];
    }
  }
}

class _Banner extends StatelessWidget {
  const _Banner(this.text, {this.isError = false});
  final String text;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      color: isError ? scheme.errorContainer : scheme.secondaryContainer,
      child: Padding(padding: const EdgeInsets.all(12), child: Text(text)),
    );
  }
}

/// Registration state as text. `onDemand` is a normal state (the SDK registers when needed), not an error.
String registrationLabel(RegistrationState s) => switch (s) {
  RegistrationState.onDemand =>
    'On demand (normal: registers when a call starts)',
  RegistrationState.registered => 'Registered',
  RegistrationState.registering => 'Registering',
  RegistrationState.failed => 'Failed',
  RegistrationState.none => 'Not registered',
  RegistrationState.unknown => 'Unknown',
};
