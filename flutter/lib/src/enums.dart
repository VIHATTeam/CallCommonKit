/// The lifecycle state of a call.
enum CallState {
  /// Outgoing call is being set up.
  dialing(0),

  /// The remote side is ringing, or an incoming call is ringing locally.
  ringing(1),

  /// The call is being connected.
  connecting(2),

  /// Media is flowing.
  active(3),

  /// The call is over; see [Call.endReason].
  ended(4),

  /// A value this plugin version does not know (Dart-only, never sent to native).
  unknown(-1);

  const CallState(this.value);

  /// The native number.
  final int value;

  /// Maps a native number; anything unrecognised becomes [CallState.unknown].
  static CallState fromValue(int value) {
    for (final v in values) {
      if (v.value == value) return v;
    }
    return unknown;
  }
}

/// Who started the call.
enum CallDirection {
  /// Started by this device.
  outgoing(0),

  /// Started by the remote side.
  incoming(1),

  /// A value this plugin version does not know (Dart-only, never sent to native).
  unknown(-1);

  const CallDirection(this.value);

  /// The native number.
  final int value;

  /// Maps a native number; anything unrecognised becomes [CallDirection.unknown].
  static CallDirection fromValue(int value) {
    for (final v in values) {
      if (v.value == value) return v;
    }
    return unknown;
  }
}

/// Why a call ended.
enum CallEndReason {
  /// The call has not ended.
  notEnded(0),

  /// This side hung up.
  localHangup(1),

  /// The remote side hung up.
  remoteHangup(2),

  /// The call was declined.
  declined(3),

  /// The remote side was busy.
  busy(4),

  /// Nobody answered.
  noAnswer(5),

  /// An incoming call was missed.
  missed(6),

  /// The caller cancelled before answer.
  cancelled(7),

  /// The number was not found.
  notFound(8),

  /// The call failed.
  failed(9),

  /// Answered on another device.
  answeredElsewhere(10),

  /// A value this plugin version does not know (Dart-only, never sent to native).
  unknown(-1);

  const CallEndReason(this.value);

  /// The native number.
  final int value;

  /// Maps a native number; anything unrecognised becomes [CallEndReason.unknown].
  static CallEndReason fromValue(int value) {
    for (final v in values) {
      if (v.value == value) return v;
    }
    return unknown;
  }
}

/// Connection health of a call.
enum CallConnection {
  /// Healthy connection.
  normal(0),

  /// Weak connection.
  weak(1),

  /// The call is reconnecting.
  reconnecting(2),

  /// A value this plugin version does not know (Dart-only, never sent to native).
  unknown(-1);

  const CallConnection(this.value);

  /// The native number.
  final int value;

  /// Maps a native number; anything unrecognised becomes [CallConnection.unknown].
  static CallConnection fromValue(int value) {
    for (final v in values) {
      if (v.value == value) return v;
    }
    return unknown;
  }
}

/// Coarse media quality level.
enum CallQualityLevel {
  /// Good quality.
  good(0),

  /// Medium quality.
  medium(1),

  /// Bad quality.
  bad(2),

  /// A value this plugin version does not know (Dart-only, never sent to native).
  unknown(-1);

  const CallQualityLevel(this.value);

  /// The native number.
  final int value;

  /// Maps a native number; anything unrecognised becomes [CallQualityLevel.unknown].
  static CallQualityLevel fromValue(int value) {
    for (final v in values) {
      if (v.value == value) return v;
    }
    return unknown;
  }
}

/// State of an attended-transfer consult call.
enum ConsultState {
  /// Consult call is being dialed.
  dialing(0),

  /// Consult call is ringing.
  ringing(1),

  /// Consult call was answered.
  answered(2),

  /// Consult call ended.
  ended(3),

  /// A value this plugin version does not know (Dart-only, never sent to native).
  unknown(-1);

  const ConsultState(this.value);

  /// The native number.
  final int value;

  /// Maps a native number; anything unrecognised becomes [ConsultState.unknown].
  static ConsultState fromValue(int value) {
    for (final v in values) {
      if (v.value == value) return v;
    }
    return unknown;
  }
}

/// Registration state of the client.
enum RegistrationState {
  /// Not registered.
  none(0),

  /// Registration in progress.
  registering(1),

  /// Registered.
  registered(2),

  /// Registration failed.
  failed(3),

  /// Registered on demand; a normal state, not an error.
  onDemand(4),

  /// A value this plugin version does not know (Dart-only, never sent to native).
  unknown(-1);

  const RegistrationState(this.value);

  /// The native number.
  final int value;

  /// Maps a native number; anything unrecognised becomes [RegistrationState.unknown].
  static RegistrationState fromValue(int value) {
    for (final v in values) {
      if (v.value == value) return v;
    }
    return unknown;
  }
}

/// Audio output route.
enum AudioOutput {
  /// Phone earpiece.
  receiver(0),

  /// Loudspeaker.
  speaker(1),

  /// Bluetooth device.
  bluetooth(2),

  /// Wired headphones.
  headphones(3),

  /// Car audio.
  carAudio(4),

  /// A value this plugin version does not know (Dart-only, never sent to native).
  unknown(-1);

  const AudioOutput(this.value);

  /// The native number.
  final int value;

  /// Maps a native number; anything unrecognised becomes [AudioOutput.unknown].
  static AudioOutput fromValue(int value) {
    for (final v in values) {
      if (v.value == value) return v;
    }
    return unknown;
  }
}

/// Current network type.
enum NetworkType {
  /// No network.
  none(0),

  /// Wi-Fi.
  wifi(1),

  /// Cellular.
  cellular(2),

  /// Other network.
  other(3),

  /// A value this plugin version does not know (Dart-only, never sent to native).
  unknown(-1);

  const NetworkType(this.value);

  /// The native number.
  final int value;

  /// Maps a native number; anything unrecognised becomes [NetworkType.unknown].
  static NetworkType fromValue(int value) {
    for (final v in values) {
      if (v.value == value) return v;
    }
    return unknown;
  }
}
