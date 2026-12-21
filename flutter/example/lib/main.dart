import 'package:call_common_kit/call_common_kit.dart';
import 'package:flutter/material.dart';

import 'app_controller.dart';
import 'screens/call_screen.dart';
import 'screens/dialer_screen.dart';
import 'screens/sign_in_screen.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  String? attachError;
  try {
    await CallClient.instance.attach();
  } catch (e) {
    attachError = describeError(e);
  }
  runApp(ExampleApp(attachError: attachError));
}

class ExampleApp extends StatefulWidget {
  const ExampleApp({super.key, this.attachError});
  final String? attachError;

  @override
  State<ExampleApp> createState() => _ExampleAppState();
}

class _ExampleAppState extends State<ExampleApp> {
  late final AppController _controller = AppController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'CallCommonKit example',
      theme: softphoneTheme(Brightness.light),
      darkTheme: softphoneTheme(Brightness.dark),
      themeMode: ThemeMode.system,
      home: widget.attachError != null
          ? Scaffold(
              body: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text('attach() failed: ${widget.attachError}'),
                ),
              ),
            )
          : ListenableBuilder(
              listenable: _controller,
              builder: (context, _) => _Root(controller: _controller),
            ),
    );
  }
}

class _Root extends StatelessWidget {
  const _Root({required this.controller});
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    if (controller.client.activeCalls.isNotEmpty) {
      return CallScreen(controller: controller);
    }
    switch (controller.stage) {
      case Stage.signedOut:
      case Stage.mfa:
      case Stage.workspace:
      case Stage.extensions:
        return SignInScreen(controller: controller);
      case Stage.ready:
        return DialerScreen(controller: controller);
    }
  }
}
