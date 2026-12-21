import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'call.dart';
import 'enums.dart';
import 'errors.dart';
import 'events.dart';
import 'mapping.dart';
import 'messages.g.dart';
import 'models.dart';

/// Maximum number of ended call ids remembered so a late event or reply cannot resurrect a call.
const int _endedIdLimit = 32;

/// The Dart face of the native CallCommonKit client.
///
/// The native client is created by the host app (`CallCommonKitPlugin.setUp` in `AppDelegate`); Dart only calls
/// [attach] once at startup. State getters read a cache fed by native events and never call native. Commands
/// throw [StateError] before [attach], and [CallClientException] for runtime failures.
class CallClient {
  CallClient._({
    required CallClientHostApi hostApi,
    required bool Function() isSupportedPlatform,
    required bool registerEventHandler,
  }) : _host = hostApi,
       // ignore: prefer_initializing_formals
       _isSupportedPlatform = isSupportedPlatform,
       // ignore: prefer_initializing_formals
       _registerEventHandler = registerEventHandler {
    _receiver = _EventReceiver(this);
  }

  /// Creates an isolated client for tests with an injected host API and platform check.
  ///
  /// The event handler is not registered on the platform channel; feed events through [eventReceiver].
  @visibleForTesting
  CallClient.forTesting({
    required CallClientHostApi hostApi,
    bool Function()? isSupportedPlatform,
  }) : this._(
         hostApi: hostApi,
         isSupportedPlatform: isSupportedPlatform ?? (() => true),
         registerEventHandler: false,
       );

  /// The process-wide client.
  static final CallClient instance = CallClient._(
    hostApi: CallClientHostApi(),
    isSupportedPlatform: () =>
        !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.iOS ||
            defaultTargetPlatform == TargetPlatform.android),
    registerEventHandler: true,
  );

  final CallClientHostApi _host;
  final bool Function() _isSupportedPlatform;
  final bool _registerEventHandler;
  late final _EventReceiver _receiver;

  /// The receiver of native events, for tests only.
  @visibleForTesting
  CallClientFlutterApi get eventReceiver => _receiver;

  final _registration = StreamController<RegistrationChange>.broadcast();
  final _incoming = StreamController<Call>.broadcast();
  final _changed = StreamController<Call>.broadcast();
  final _ended = StreamController<Call>.broadcast();
  final _consult = StreamController<ConsultChange>.broadcast();
  final _audio = StreamController<AudioOutput>.broadcast();
  final _network = StreamController<NetworkType>.broadcast();
  final _quality = StreamController<QualityUpdate>.broadcast();
  final _push = StreamController<PushRegistrationChange>.broadcast();
  final _authExpired = StreamController<void>.broadcast();

  bool _attached = false;
  bool _attaching = false;
  Future<void>? _attachFuture;
  int _snapshotSeq = -1;
  final List<void Function()> _pending = <void Function()>[];
  final LinkedHashMap<String, Call> _calls = LinkedHashMap<String, Call>();
  List<Call> _callsView = const <Call>[];
  final LinkedHashSet<String> _endedIds = LinkedHashSet<String>();
  RegistrationState _registrationState = RegistrationState.none;
  AudioOutput _audioOutput = AudioOutput.receiver;
  NetworkType _networkType = NetworkType.none;
  bool _keepRegistered = false;

  /// Binds Dart to the native client, loads the snapshot, then releases events buffered natively.
  ///
  /// Call once in `main()` after `WidgetsFlutterBinding.ensureInitialized()`. Safe to call again (hot restart):
  /// the cache is reloaded from a fresh snapshot. Throws [CallClientException] with
  /// [CallErrorCode.notConfigured] when the host never called `CallCommonKitPlugin.setUp`, or
  /// [CallErrorCode.unsupportedPlatform] on platforms without a native client.
  Future<void> attach() async {
    _checkPlatform();
    return _attachFuture ??= _doAttach().whenComplete(
      () => _attachFuture = null,
    );
  }

  Future<void> _doAttach() async {
    _attaching = true;
    if (_registerEventHandler) CallClientFlutterApi.setUp(_receiver);
    final SnapshotMessage snapshot;
    try {
      snapshot = await _host.attach();
    } on PlatformException catch (e) {
      _attaching = false;
      _pending.clear();
      throw exceptionFromPlatform(e);
    } catch (_) {
      _attaching = false;
      _pending.clear();
      rethrow;
    }
    _calls.clear();
    _endedIds.clear();
    for (final m in snapshot.activeCalls) {
      final call = callFromMessage(m);
      _calls[call.id] = call;
    }
    _refreshView();
    _registrationState = RegistrationState.fromValue(
      snapshot.registrationState,
    );
    _audioOutput = AudioOutput.fromValue(snapshot.audioOutput);
    _networkType = NetworkType.fromValue(snapshot.networkType);
    _keepRegistered = snapshot.keepRegisteredInForeground;
    _snapshotSeq = snapshot.seq;
    _attached = true;
    _attaching = false;
    final pending = List<void Function()>.of(_pending);
    _pending.clear();
    for (final apply in pending) {
      apply();
    }
  }

  /// Sets the backend auth token; null clears it. The token is held by the native SDK only.
  Future<void> setAuthToken(String? token) =>
      _run(() => _host.setAuthToken(token));

  /// Sets the Firebase messaging token; only for apps that use Firebase.
  Future<void> setFcmToken(String? token) =>
      _run(() => _host.setFcmToken(token));

  /// Lists the user's extensions. An empty list means none, not an error.
  Future<List<ExtensionInfo>> fetchExtensions() => _run(() async {
    final list = await _host.fetchExtensions();
    return List<ExtensionInfo>.unmodifiable(list.map(extensionFromMessage));
  });

  /// Registers with the given credentials. Progress arrives on [onRegistrationChanged].
  Future<void> register(SipCredentials credentials) =>
      _run(() => _host.register(credentialsToMessage(credentials)));

  /// Unregisters. Never fails natively.
  Future<void> unregister() => _run(_host.unregister);

  /// The last known registration state (cache).
  RegistrationState get registrationState {
    _requireAttached();
    return _registrationState;
  }

  /// Whether the client stays registered while the app is in the foreground (cache).
  bool get keepRegisteredInForeground {
    _requireAttached();
    return _keepRegistered;
  }

  /// Changes [keepRegisteredInForeground].
  Future<void> setKeepRegisteredInForeground(bool value) => _run(() async {
    await _host.setKeepRegisteredInForeground(value);
    _keepRegistered = value;
  });

  /// Live calls, oldest first (cache). The list is unmodifiable.
  List<Call> get activeCalls {
    _requireAttached();
    return _callsView;
  }

  /// Starts an audio call to [number].
  Future<Call> startCall(String number) => _run(() async {
    final call = callFromMessage(await _host.startCall(number));
    if (!_endedIds.contains(call.id) && !_calls.containsKey(call.id)) {
      _calls[call.id] = call;
      _refreshView();
    }
    return call;
  });

  /// Answers an incoming [call].
  Future<void> answer(Call call) => _run(() => _host.answer(call.id));

  /// Requests the end of [call]. Completes when the request is accepted; the result is [onCallEnded].
  /// Like the native SDK, ending a call that has already ended is a harmless no-op.
  Future<void> end(Call call) => _run(() => _host.end(call.id));

  /// Mutes or unmutes [call]. The new state arrives on [onCallChanged].
  Future<void> setMuted(bool muted, Call call) =>
      _run(() => _host.setMuted(muted, call.id));

  /// Holds or resumes [call]. The new state arrives on [onCallChanged].
  Future<void> setOnHold(bool onHold, Call call) =>
      _run(() => _host.setOnHold(onHold, call.id));

  /// Sends DTMF [digits] ('0'-'9', '*', '#') on [call].
  Future<void> sendDtmf(String digits, Call call) =>
      _run(() => _host.sendDtmf(digits, call.id));

  /// Blind transfer of [call] to [to].
  Future<void> transfer(Call call, String to) =>
      _run(() => _host.transfer(call.id, to));

  /// Attended transfer, step 1: calls [to] while [call] is held.
  Future<void> startConsult(Call call, String to) =>
      _run(() => _host.startConsult(call.id, to));

  /// Attended transfer, step 2: completes the transfer.
  Future<void> completeConsult() => _run(_host.completeConsult);

  /// Cancels the consult call and returns to the original call.
  Future<void> cancelConsult() => _run(_host.cancelConsult);

  /// The current audio output (cache).
  AudioOutput get audioOutput {
    _requireAttached();
    return _audioOutput;
  }

  /// Requests an audio output. The result arrives on [onAudioOutputChanged]; an unavailable output is ignored
  /// natively. Completes with an [ArgumentError] for [AudioOutput.unknown].
  Future<void> setAudioOutput(AudioOutput output) async {
    if (output == AudioOutput.unknown) {
      throw ArgumentError.value(
        output,
        'output',
        'AudioOutput.unknown cannot be set',
      );
    }
    return _run(() => _host.setAudioOutput(output.value));
  }

  /// Outputs usable right now (one native read, not cached). Values this plugin does not know are dropped.
  Future<List<AudioOutput>> availableAudioOutputs() => _run(() async {
    final values = await _host.availableAudioOutputs();
    return List<AudioOutput>.unmodifiable(
      values.map(AudioOutput.fromValue).where((o) => o != AudioOutput.unknown),
    );
  });

  /// The current network type (cache).
  NetworkType get networkType {
    _requireAttached();
    return _networkType;
  }

  /// Uploads diagnostic logs to the backend.
  Future<void> uploadLogs() => _run(_host.uploadLogs);

  /// Registration state changes.
  Stream<RegistrationChange> get onRegistrationChanged => _registration.stream;

  /// A new incoming call. May be followed at once by [onCallEnded].
  Stream<Call> get onIncomingCall => _incoming.stream;

  /// A call changed (state, mute, hold, connection).
  Stream<Call> get onCallChanged => _changed.stream;

  /// A call ended; the snapshot carries [Call.endReason].
  Stream<Call> get onCallEnded => _ended.stream;

  /// Consult call progress.
  Stream<ConsultChange> get onConsultChanged => _consult.stream;

  /// The audio output changed (by the app, the system, or a headset).
  Stream<AudioOutput> get onAudioOutputChanged => _audio.stream;

  /// The network type changed.
  Stream<NetworkType> get onNetworkChanged => _network.stream;

  /// Media quality of the active call, about once per second.
  Stream<QualityUpdate> get onQualityChanged => _quality.stream;

  /// Push registration changed.
  Stream<PushRegistrationChange> get onPushRegistrationChanged => _push.stream;

  /// The backend rejected the auth token; fetch a new one and call [setAuthToken].
  Stream<void> get onAuthTokenExpired => _authExpired.stream;

  void _checkPlatform() {
    if (!_isSupportedPlatform()) {
      throw CallClientException(
        CallErrorCode.unsupportedPlatform,
        'This platform is not supported yet.',
      );
    }
  }

  /// Commands check the platform first (`_run`), so only getters reach the early return: on a platform without a
  /// native client they read the defaults (no calls, not registered) instead of crashing a cross-platform app.
  void _requireAttached() {
    if (!_isSupportedPlatform()) return;
    if (!_attached) {
      throw StateError(
        'CallClient.attach() must complete before using the client.',
      );
    }
  }

  Future<T> _run<T>(Future<T> Function() body) async {
    _checkPlatform();
    _requireAttached();
    try {
      return await body();
    } on PlatformException catch (e) {
      throw exceptionFromPlatform(e);
    }
  }

  void _refreshView() => _callsView = List<Call>.unmodifiable(_calls.values);

  void _upsert(Call call) {
    if (_endedIds.contains(call.id)) return;
    _calls[call.id] = call;
    _refreshView();
  }

  void _finish(Call call) {
    _endedIds.add(call.id);
    if (_endedIds.length > _endedIdLimit) _endedIds.remove(_endedIds.first);
    if (_calls.remove(call.id) != null) _refreshView();
  }

  /// Applies one native event: buffered while attach is in flight. A replay (seq <= snapshot) never touches the
  /// cache and runs [emitReplay] when given (else [emit]).
  void _dispatch(
    int seq,
    void Function() updateCache,
    void Function() emit, [
    void Function()? emitReplay,
  ]) {
    if (_attaching) {
      _pending.add(() => _dispatch(seq, updateCache, emit, emitReplay));
      return;
    }
    final replay = _attached && seq <= _snapshotSeq;
    if (_attached && !replay) updateCache();
    (replay ? (emitReplay ?? emit) : emit)();
  }
}

class _EventReceiver implements CallClientFlutterApi {
  _EventReceiver(this._c);

  final CallClient _c;

  @override
  void onRegistrationChanged(int seq, int state, ErrorMessage? error) {
    final change = registrationChange(state, error);
    _c._dispatch(
      seq,
      () => _c._registrationState = change.state,
      () => _c._registration.add(change),
    );
  }

  @override
  void onIncomingCall(int seq, CallMessage call) {
    final c = callFromMessage(call);
    _c._dispatch(
      seq,
      () => _c._upsert(c),
      () => _c._incoming.add(c),
      () => _c._incoming.add(_c._calls[c.id] ?? c),
    );
  }

  @override
  void onCallChanged(int seq, CallMessage call) {
    final c = callFromMessage(call);
    _c._dispatch(
      seq,
      () => _c._upsert(c),
      () {
        if (!_c._endedIds.contains(c.id)) _c._changed.add(c);
      },
      () {
        if (!_c._calls.containsKey(c.id)) _c._changed.add(c);
      },
    );
  }

  @override
  void onCallEnded(int seq, CallMessage call) {
    final c = callFromMessage(call);
    _c._dispatch(seq, () {}, () {
      _c._finish(c);
      _c._ended.add(c);
    });
  }

  @override
  void onConsultChanged(int seq, int state, int sipCode) {
    final change = ConsultChange(ConsultState.fromValue(state), sipCode);
    _c._dispatch(seq, () {}, () => _c._consult.add(change));
  }

  @override
  void onAudioOutputChanged(int seq, int output) {
    final o = AudioOutput.fromValue(output);
    _c._dispatch(seq, () => _c._audioOutput = o, () => _c._audio.add(o));
  }

  @override
  void onNetworkChanged(int seq, int network) {
    final n = NetworkType.fromValue(network);
    _c._dispatch(seq, () => _c._networkType = n, () => _c._network.add(n));
  }

  @override
  void onQualityChanged(int seq, QualityMessage quality, CallMessage call) {
    if (!_c._quality.hasListener) return;
    final update = QualityUpdate(
      qualityFromMessage(quality),
      callFromMessage(call),
    );
    _c._dispatch(seq, () {}, () {
      if (!_c._endedIds.contains(update.call.id)) _c._quality.add(update);
    });
  }

  @override
  void onPushRegistrationChanged(
    int seq,
    bool registered,
    ErrorMessage? error,
  ) {
    final change = PushRegistrationChange(
      registered,
      error == null ? null : errorFromMessage(error),
    );
    _c._dispatch(seq, () {}, () => _c._push.add(change));
  }

  @override
  void onAuthTokenExpired(int seq) {
    _c._dispatch(seq, () {}, () => _c._authExpired.add(null));
  }
}
