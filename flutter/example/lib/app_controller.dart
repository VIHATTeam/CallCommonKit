import 'dart:async';

import 'package:call_common_kit/call_common_kit.dart';
import 'package:flutter/foundation.dart';

import 'auth/sample_auth_client.dart';
import 'config.dart';

enum Stage { signedOut, mfa, workspace, extensions, ready }

/// Readable text for any error thrown by the SDK or the sample auth client.
String describeError(Object e) {
  if (e is CallClientException) {
    return '${e.code.name} (${e.nativeCode}): ${e.message}';
  }
  return e.toString();
}

/// App state for the example: sign-in, extension choice, registration and calls.
/// Mirrors SDK state (it never decides call state itself); everything shown comes from
/// `CallClient.instance` caches and streams.
class AppController extends ChangeNotifier {
  AppController() {
    final c = CallClient.instance;
    _subs.addAll([
      c.onRegistrationChanged.listen((r) {
        _registrationError = r.error == null ? null : describeError(r.error!);
        notifyListeners();
      }),
      c.onIncomingCall.listen((_) => notifyListeners()),
      c.onCallChanged.listen((_) => notifyListeners()),
      c.onCallEnded.listen((call) {
        _lastEnded = 'Call ended: ${call.endReason.name}';
        _quality.remove(call.id);
        _consult = null;
        _consultAnswered = false;
        notifyListeners();
      }),
      c.onConsultChanged.listen(_onConsult),
      c.onAudioOutputChanged.listen((_) => notifyListeners()),
      c.onNetworkChanged.listen((_) => notifyListeners()),
      c.onQualityChanged.listen((q) {
        _quality[q.call.id] = q.quality;
        notifyListeners();
      }),
      c.onPushRegistrationChanged.listen((p) {
        _pushRegistered = p.registered;
        _pushStatus = p.registered
            ? 'Push registered'
            : 'Push not registered${p.error == null ? '' : ': ${describeError(p.error!)}'}';
        notifyListeners();
      }),
      c.onAuthTokenExpired.listen((_) => _reSignIn()),
    ]);
  }

  bool _disposed = false;
  bool _consultAnswered = false;

  /// True while a TOTP code is needed to finish a re-sign-in (the call UI stays visible).
  bool reauthMfaPending = false;

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  /// flows.md 6.2: `.ended` without `.answered` leaves the customer on hold until the app cancels.
  void _onConsult(ConsultChange cc) {
    if (cc.state == ConsultState.answered) _consultAnswered = true;
    if (cc.state == ConsultState.ended) {
      final failed = !_consultAnswered;
      _consult = null;
      _consultAnswered = false;
      if (failed) {
        error = 'Consult failed';
        client.cancelConsult().catchError((Object e) {
          error = 'Consult failed: ${describeError(e)}';
          notifyListeners();
        });
      }
    } else {
      _consult = cc;
    }
    notifyListeners();
  }

  final _auth = SampleAuthClient();
  final _subs = <StreamSubscription<Object?>>[];

  Stage stage = Stage.signedOut;
  bool busy = false;
  String? error;
  String? info;
  List<Workspace> workspaces = const [];
  List<ExtensionInfo> extensions = const [];
  String? _mfaToken;
  Workspace? _workspace;
  String? _registrationError;
  String? _pushStatus;
  bool? _pushRegistered;
  String? _lastEnded;
  ConsultChange? _consult;
  final _quality = <String, CallQuality>{};

  CallClient get client => CallClient.instance;
  String? get registrationError => _registrationError;
  String? get pushStatus => _pushStatus;

  /// Null until the first push registration result arrives.
  bool? get pushRegistered => _pushRegistered;
  String? get lastEnded => _lastEnded;
  ConsultChange? get consult => _consult;
  CallQuality? qualityOf(Call call) => _quality[call.id];

  void clearMessages() {
    error = null;
    _lastEnded = null;
  }

  /// Runs [action] with a busy flag and shows SDK errors readably.
  Future<bool> run(Future<void> Function() action) async {
    busy = true;
    error = null;
    notifyListeners();
    try {
      await action();
      return true;
    } catch (e) {
      error = describeError(e);
      return false;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<void> signIn() => run(() async {
    _requireDebugBuild();
    final missing = ExampleConfig.missing;
    if (missing.isNotEmpty) {
      throw AuthException('Missing ${missing.join(', ')} in .env.json');
    }
    await _afterLogin(
      await _auth.login(ExampleConfig.username, ExampleConfig.password),
    );
  });

  Future<void> submitTotp(String code) => run(() async {
    final r = await _auth.verifyTotp(code, _mfaToken!);
    if (reauthMfaPending) {
      await client.setAuthToken(await _auth.enterWorkspace(_workspace!));
      reauthMfaPending = false;
      info = 'Signed in again';
      return;
    }
    await _afterLogin(r);
  });

  /// The sample puts test credentials in the binary through --dart-define; never in a release build.
  void _requireDebugBuild() {
    if (kReleaseMode) {
      throw AuthException('Sample sign-in is disabled in release builds');
    }
  }

  Future<void> chooseWorkspace(Workspace w) => run(() => _enter(w));

  Future<void> _afterLogin(LoginResult r) async {
    if (r.mfaRequired) {
      _mfaToken = r.mfaToken;
      stage = Stage.mfa;
      return;
    }
    workspaces = r.workspaces;
    final configured = ExampleConfig.tenantId;
    final match = workspaces.where((w) => w.tenantId == configured);
    if (match.isNotEmpty) return _enter(match.first);
    if (workspaces.length == 1) return _enter(workspaces.first);
    if (workspaces.isEmpty) throw AuthException('No workspace for this user');
    stage = Stage.workspace;
  }

  Future<void> _enter(Workspace w) async {
    _workspace = w;
    await client.setAuthToken(await _auth.enterWorkspace(w));
    stage = Stage.extensions;
    extensions = await client.fetchExtensions();
    if (extensions.isEmpty) info = 'No extension assigned to this user.';
  }

  Future<void> loadExtensions() =>
      run(() async => extensions = await client.fetchExtensions());

  Future<void> selectExtension(ExtensionInfo ext) => run(() async {
    await client.register(ext.credentials);
    stage = Stage.ready;
  });

  Future<void> signOut() => run(() async {
    Object? first;
    try {
      await client.unregister();
    } catch (e) {
      first = e;
    }
    try {
      await client.setAuthToken(null);
    } catch (e) {
      first ??= e;
    } finally {
      _auth.signOut();
      reauthMfaPending = false;
      stage = Stage.signedOut;
      extensions = const [];
      workspaces = const [];
      info = null;
    }
    if (first != null) throw first;
  });

  bool _reSigningIn = false;

  /// The backend rejected the token: sign in again with the configured account.
  Future<void> _reSignIn() async {
    if (_reSigningIn || reauthMfaPending || _workspace == null) return;
    _reSigningIn = true;
    info = 'Session expired, signing in again';
    notifyListeners();
    try {
      _requireDebugBuild();
      final r = await _auth.login(
        ExampleConfig.username,
        ExampleConfig.password,
      );
      if (r.mfaRequired) {
        reauthMfaPending = true;
        _mfaToken = r.mfaToken;
      } else {
        await client.setAuthToken(await _auth.enterWorkspace(_workspace!));
        info = 'Signed in again';
      }
    } catch (e) {
      error = 'Re-sign-in failed: ${describeError(e)}';
    } finally {
      _reSigningIn = false;
      notifyListeners();
    }
  }

  /// Stays registered while the app is in the foreground (incoming calls without waiting for a push).
  Future<void> setKeepRegistered(bool value) =>
      run(() => client.setKeepRegisteredInForeground(value));

  Future<void> uploadLogs() async {
    final ok = await run(client.uploadLogs);
    if (ok) {
      info = 'Logs sent';
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }
}
