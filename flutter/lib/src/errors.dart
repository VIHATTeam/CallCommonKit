/// Error codes. 1-18 mirror the native `CCKError` raw values; 100+ belong to this plugin; 0 is Dart-only.
enum CallErrorCode {
  /// A code this plugin version does not know; the raw number is in [CallClientException.nativeCode].
  unknown(0),

  /// Another client is still alive in this process.
  engineInUse(1),

  /// Username, password or realm is empty.
  invalidCredentials(2),

  /// The server refused the registration.
  registrationFailed(3),

  /// The server did not answer in time.
  timeout(4),

  /// The call has ended or does not belong to this client.
  callNotFound(5),

  /// The number is empty, malformed, or the caller's own.
  invalidNumber(6),

  /// Microphone permission was not granted.
  permissionDenied(7),

  /// Another call is already in progress.
  callInProgress(8),

  /// There is no network.
  noNetwork(9),

  /// The call could not be started, or a command failed for an unknown reason.
  callFailed(10),

  /// The command does not fit the current call state.
  invalidState(11),

  /// A consult call could not be started, completed or cancelled.
  consultFailed(12),

  /// `setAuthToken` was not called.
  authTokenMissing(13),

  /// The backend rejected the auth token.
  authTokenExpired(14),

  /// The extension does not exist or does not belong to the user.
  extensionNotFound(15),

  /// The backend did not accept this device as a push target.
  pushRegistrationFailed(16),

  /// The backend did not answer after retries.
  backendUnavailable(17),

  /// The server certificate was rejected; the app cannot fix this.
  tlsUntrusted(18),

  /// The host app never called `CallCommonKitPlugin.setUp`.
  notConfigured(100),

  /// The current platform is not supported yet.
  unsupportedPlatform(101);

  const CallErrorCode(this.value);

  /// The numeric code.
  final int value;

  /// Maps a number; anything unrecognised becomes [CallErrorCode.unknown].
  static CallErrorCode fromValue(int value) {
    for (final v in values) {
      if (v.value == value) return v;
    }
    return unknown;
  }
}

/// Thrown by every [CallClient] command that fails at runtime.
class CallClientException implements Exception {
  /// Creates an exception. [nativeCode] defaults to `code.value`.
  CallClientException(this.code, this.message, {int? nativeCode})
    : nativeCode = nativeCode ?? code.value;

  /// The mapped error code.
  final CallErrorCode code;

  /// The raw number received from native (0 when unparsable).
  final int nativeCode;

  /// A human-readable description; never contains credentials.
  final String message;

  @override
  String toString() =>
      'CallClientException(${code.name} [$nativeCode]: $message)';

  @override
  bool operator ==(Object other) =>
      other is CallClientException &&
      other.code == code &&
      other.nativeCode == nativeCode &&
      other.message == message;

  @override
  int get hashCode => Object.hash(code, nativeCode, message);
}
