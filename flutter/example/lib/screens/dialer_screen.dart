import 'package:call_common_kit/call_common_kit.dart';
import 'package:flutter/material.dart';

import '../app_controller.dart';
import '../widgets/phone_controls.dart';
import 'reauth_banner.dart';
import 'sign_in_screen.dart' show registrationLabel;

class DialerScreen extends StatefulWidget {
  const DialerScreen({super.key, required this.controller});
  final AppController controller;

  @override
  State<DialerScreen> createState() => _DialerScreenState();
}

class _DialerScreenState extends State<DialerScreen> {
  String _number = '';

  void _press(String d) => setState(() => _number += d);

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final client = c.client;
    final failed = c.registrationError;
    final theme = Theme.of(context);
    final registration = client.registrationState;
    final registrationColor = switch (registration) {
      RegistrationState.registered => theme.colorScheme.primary,
      RegistrationState.registering => Colors.orange.shade700,
      RegistrationState.failed => theme.colorScheme.error,
      _ => null,
    };
    final push = c.pushStatus;
    final pushRegistered = c.pushRegistered;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Dial'),
        actions: [
          IconButton(
            tooltip: 'Send logs',
            icon: const Icon(Icons.upload_file),
            onPressed: c.busy ? null : c.uploadLogs,
          ),
          IconButton(
            tooltip: 'Sign out',
            icon: const Icon(Icons.logout),
            onPressed: c.busy ? null : c.signOut,
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (c.reauthMfaPending) ReauthBanner(controller: c),
            Wrap(
              spacing: 8,
              alignment: WrapAlignment.center,
              children: [
                Tooltip(
                  message: registrationLabel(registration),
                  child: StatusChip(
                    registration == RegistrationState.onDemand
                        ? 'On demand'
                        : registrationLabel(registration),
                    icon: Icons.cell_tower,
                    color: registrationColor,
                  ),
                ),
                StatusChip(
                  'Network: ${client.networkType.name}',
                  icon: Icons.network_check,
                  color: switch (client.networkType) {
                    NetworkType.none => theme.colorScheme.error,
                    NetworkType.unknown => null,
                    _ => theme.colorScheme.primary,
                  },
                ),
                StatusChip(
                  switch (pushRegistered) {
                    null => 'Push unknown',
                    true => 'Push registered',
                    false => 'Push not registered',
                  },
                  icon: Icons.notifications_outlined,
                  color: switch (pushRegistered) {
                    null => null,
                    true => theme.colorScheme.primary,
                    false => theme.colorScheme.error,
                  },
                ),
              ],
            ),
            if (pushRegistered == false && push != null) Text(push),
            SwitchListTile(
              title: const Text('Keep registered in foreground'),
              subtitle: const Text(
                'Receive calls directly while the app is open',
              ),
              value: client.keepRegisteredInForeground,
              onChanged: c.busy ? null : c.setKeepRegistered,
            ),
            if (failed != null)
              Text(
                failed,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            if (c.error != null)
              Text(
                c.error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            if (c.lastEnded != null) Text(c.lastEnded!),
            if (c.info != null) Text(c.info!),
            const SizedBox(height: 24),
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 360),
                child: Row(
                  children: [
                    const SizedBox(width: 48),
                    Expanded(
                      child: Text(
                        _number.isEmpty ? ' ' : _number,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.headlineMedium,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Backspace',
                      onPressed: _number.isEmpty
                          ? null
                          : () => setState(
                              () => _number = _number.substring(
                                0,
                                _number.length - 1,
                              ),
                            ),
                      icon: const Icon(Icons.backspace_outlined),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            PhoneKeypad(onDigit: _press),
            const SizedBox(height: 8),
            RoundAction(
              label: 'Call',
              icon: Icons.call,
              color: phoneGreen,
              onPressed: _number.isEmpty || c.busy
                  ? null
                  : () => c.run(() async {
                      c.clearMessages();
                      await client.startCall(_number);
                    }),
            ),
          ],
        ),
      ),
    );
  }
}
