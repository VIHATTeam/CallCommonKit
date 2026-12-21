import 'dart:async';

import 'package:call_common_kit/call_common_kit.dart';
import 'package:flutter/material.dart';

import '../app_controller.dart';
import '../config.dart';
import '../widgets/phone_controls.dart';
import 'reauth_banner.dart';

/// Shows every active call (outgoing, active, incoming) with its controls.
class CallScreen extends StatelessWidget {
  const CallScreen({super.key, required this.controller});
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final calls = controller.client.activeCalls;
    return Scaffold(
      appBar: AppBar(
        title: Text(calls.length > 1 ? 'Calls (${calls.length})' : 'Call'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (controller.error != null)
            Text(
              controller.error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          if (controller.reauthMfaPending) ReauthBanner(controller: controller),
          for (final call in calls)
            _CallCard(
              key: ValueKey(call.id),
              controller: controller,
              call: call,
            ),
        ],
      ),
    );
  }
}

class _CallCard extends StatefulWidget {
  const _CallCard({super.key, required this.controller, required this.call});
  final AppController controller;
  final Call call;

  @override
  State<_CallCard> createState() => _CallCardState();
}

class _CallCardState extends State<_CallCard> {
  String _target = '';
  String _dtmf = '';

  Call get call => widget.call;
  AppController get c => widget.controller;

  @override
  Widget build(BuildContext context) {
    final incomingRinging =
        call.direction == CallDirection.incoming &&
        call.state == CallState.ringing;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final active = call.state == CallState.active;
    final quality = c.qualityOf(call);
    final consult = c.consult;
    final rawName = call.remoteName?.trim();
    final name = rawName == null || rawName.isEmpty ? null : rawName;
    final number = call.remoteNumber;
    final connection = switch (call.connection) {
      CallConnection.weak => 'Weak connection',
      CallConnection.reconnecting => 'Reconnecting...',
      _ => null,
    };
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            CircleAvatar(
              radius: 36,
              child: name == null
                  ? const Icon(Icons.person_outline, size: 32)
                  : Text(
                      name.characters.first.toUpperCase(),
                      style: theme.textTheme.headlineMedium,
                    ),
            ),
            const SizedBox(height: 12),
            Text(
              name ?? number,
              style: theme.textTheme.headlineSmall,
              textAlign: TextAlign.center,
            ),
            if (name != null) Text(number),
            Text(
              '${call.direction.name} · ${call.state.name}'
              '${call.isMuted ? ' · muted' : ''}${call.isOnHold ? ' · on hold' : ''}',
              textAlign: TextAlign.center,
            ),
            if (call.connectedAt case final connectedAt?)
              _CallDuration(connectedAt: connectedAt),
            if (connection != null)
              Container(
                margin: const EdgeInsets.only(top: 12),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.orange.withValues(alpha: .18),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.signal_cellular_connected_no_internet_4_bar,
                      color: Colors.deepOrange,
                    ),
                    const SizedBox(width: 8),
                    Expanded(child: Text(connection)),
                  ],
                ),
              ),
            if (quality != null)
              StatusChip(
                'Quality ${quality.level.name}, MOS ${quality.mos.toStringAsFixed(1)}',
                icon: Icons.signal_cellular_alt,
              ),
            Text('Audio: ${c.client.audioOutput.name}'),
            if (consult != null)
              Text('Consult: ${consult.state.name} (SIP ${consult.sipCode})'),
            const SizedBox(height: 24),
            if (incomingRinging)
              Wrap(
                spacing: 24,
                runSpacing: 12,
                alignment: WrapAlignment.center,
                children: [
                  RoundAction(
                    label: 'Answer',
                    icon: Icons.call,
                    color: phoneGreen,
                    onPressed: () => c.run(() => c.client.answer(call)),
                  ),
                  RoundAction(
                    label: 'Decline',
                    icon: Icons.call_end,
                    color: scheme.error,
                    onPressed: () => c.run(() => c.client.end(call)),
                  ),
                ],
              )
            else ...[
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 8,
                runSpacing: 12,
                children: [
                  _control(
                    'Mute',
                    Icons.mic_off_outlined,
                    active && consult == null
                        ? () => c.run(
                            () => c.client.setMuted(!call.isMuted, call),
                          )
                        : null,
                    selected: call.isMuted,
                  ),
                  _control(
                    'Hold',
                    Icons.pause,
                    active && consult == null
                        ? () => c.run(
                            () => c.client.setOnHold(!call.isOnHold, call),
                          )
                        : null,
                    selected: call.isOnHold,
                  ),
                  _control(
                    'Audio output',
                    Icons.volume_up_outlined,
                    _pickOutput,
                    selected: c.client.audioOutput == AudioOutput.speaker,
                  ),
                  _control(
                    'Keypad',
                    Icons.dialpad,
                    () => _openControls(dtmf: true),
                  ),
                  _control(
                    'Transfer',
                    Icons.swap_calls,
                    () => _openControls(dtmf: false),
                  ),
                  _control(
                    'Consult',
                    Icons.group_add_outlined,
                    () => _openControls(dtmf: false),
                    selected: consult != null,
                  ),
                ],
              ),
              const SizedBox(height: 24),
              RoundAction(
                label: 'End call',
                icon: Icons.call_end,
                color: scheme.error,
                onPressed: () => c.run(() {
                  debugPrint('end call to ${maskNumber(call.remoteNumber)}');
                  return c.client.end(call);
                }),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _control(
    String label,
    IconData icon,
    VoidCallback? onPressed, {
    bool selected = false,
  }) => SizedBox(
    width: 80,
    child: RoundAction(
      label: label,
      icon: icon,
      onPressed: onPressed,
      selected: selected,
    ),
  );

  Future<void> _openControls({required bool dtmf}) async {
    final controller = c;
    final callId = call.id;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _ControlSheet(
        controller: controller,
        callId: callId,
        dtmf: dtmf,
        initialValue: dtmf ? _dtmf : _target,
        onChanged: (value) {
          if (dtmf) {
            _dtmf = value;
          } else {
            _target = value;
          }
        },
      ),
    );
  }

  Future<void> _pickOutput() async {
    final outputs = await c.client.availableAudioOutputs();
    if (!mounted) return;
    final choice = await showModalBottomSheet<AudioOutput>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final o in outputs)
              ListTile(
                title: Text(o.name),
                trailing: o == c.client.audioOutput
                    ? const Icon(Icons.check)
                    : null,
                onTap: () => Navigator.pop(sheetContext, o),
              ),
          ],
        ),
      ),
    );
    if (choice != null) await c.run(() => c.client.setAudioOutput(choice));
  }
}

class _ControlSheet extends StatefulWidget {
  const _ControlSheet({
    required this.controller,
    required this.callId,
    required this.dtmf,
    required this.initialValue,
    required this.onChanged,
  });

  final AppController controller;
  final String callId;
  final bool dtmf;
  final String initialValue;
  final ValueChanged<String> onChanged;

  @override
  State<_ControlSheet> createState() => _ControlSheetState();
}

class _ControlSheetState extends State<_ControlSheet> {
  late final _input = TextEditingController(text: widget.initialValue);

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    return ListenableBuilder(
      listenable: c,
      builder: (context, _) {
        final call = c.client.activeCalls
            .where((call) => call.id == widget.callId)
            .firstOrNull;
        final incomingRinging =
            call?.direction == CallDirection.incoming &&
            call?.state == CallState.ringing;
        final consult = c.consult;
        final theme = Theme.of(context);
        if (call == null || incomingRinging) {
          return const SafeArea(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Text('Call controls unavailable'),
            ),
          );
        }
        final active = call.state == CallState.active;
        final hasInput = _input.text.isNotEmpty;
        return SafeArea(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              24,
              0,
              24,
              24 + MediaQuery.viewInsetsOf(context).bottom,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  widget.dtmf ? 'Keypad' : 'Transfer and consult',
                  style: theme.textTheme.titleLarge,
                ),
                const SizedBox(height: 16),
                if (c.error != null)
                  Text(
                    c.error!,
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                TextField(
                  controller: _input,
                  keyboardType: widget.dtmf
                      ? TextInputType.text
                      : TextInputType.phone,
                  onChanged: _updateInput,
                  decoration: InputDecoration(
                    labelText: widget.dtmf
                        ? 'DTMF digits'
                        : 'Transfer / consult target',
                  ),
                ),
                const SizedBox(height: 12),
                if (widget.dtmf) ...[
                  PhoneKeypad(
                    onDigit: (digit) {
                      _input.text += digit;
                      _updateInput(_input.text);
                    },
                  ),
                  FilledButton(
                    onPressed: active && hasInput
                        ? () => c.run(() async {
                            await c.client.sendDtmf(_input.text, call);
                            widget.onChanged('');
                            if (mounted) setState(_input.clear);
                          })
                        : null,
                    child: const Text('Send'),
                  ),
                ] else
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilledButton(
                        onPressed: active && hasInput
                            ? () => c.run(
                                () => c.client.transfer(call, _input.text),
                              )
                            : null,
                        child: const Text('Transfer'),
                      ),
                      OutlinedButton(
                        onPressed: active && hasInput && consult == null
                            ? () => c.run(
                                () => c.client.startConsult(call, _input.text),
                              )
                            : null,
                        child: const Text('Start consult'),
                      ),
                      OutlinedButton(
                        onPressed: consult?.state == ConsultState.answered
                            ? () => c.run(c.client.completeConsult)
                            : null,
                        child: const Text('Complete'),
                      ),
                      OutlinedButton(
                        onPressed: consult == null
                            ? null
                            : () => c.run(c.client.cancelConsult),
                        child: const Text('Cancel consult'),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _updateInput(String value) {
    widget.onChanged(value);
    setState(() {});
  }
}

class _CallDuration extends StatefulWidget {
  const _CallDuration({required this.connectedAt});

  final DateTime connectedAt;

  @override
  State<_CallDuration> createState() => _CallDurationState();
}

class _CallDurationState extends State<_CallDuration> {
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final seconds = DateTime.now()
        .difference(widget.connectedAt)
        .inSeconds
        .clamp(0, 1 << 53);
    final minutes = (seconds ~/ 60).toString().padLeft(2, '0');
    final remainder = (seconds % 60).toString().padLeft(2, '0');
    return Text(
      '$minutes:$remainder',
      style: Theme.of(context).textTheme.titleMedium,
    );
  }
}
