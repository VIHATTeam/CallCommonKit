import 'call.dart';
import 'enums.dart';
import 'errors.dart';
import 'models.dart';

/// Payload of [CallClient.onRegistrationChanged].
class RegistrationChange {
  /// Creates the payload.
  const RegistrationChange(this.state, [this.error]);

  /// The new state.
  final RegistrationState state;

  /// Set only when [state] is [RegistrationState.failed].
  final CallClientException? error;

  @override
  bool operator ==(Object other) =>
      other is RegistrationChange &&
      other.state == state &&
      other.error == error;

  @override
  int get hashCode => Object.hash(state, error);

  @override
  String toString() => 'RegistrationChange(${state.name}, $error)';
}

/// Payload of [CallClient.onConsultChanged].
class ConsultChange {
  /// Creates the payload.
  const ConsultChange(this.state, this.sipCode);

  /// The consult state.
  final ConsultState state;

  /// SIP status code (180/183, 200, a final code, or 0).
  final int sipCode;

  @override
  bool operator ==(Object other) =>
      other is ConsultChange &&
      other.state == state &&
      other.sipCode == sipCode;

  @override
  int get hashCode => Object.hash(state, sipCode);

  @override
  String toString() => 'ConsultChange(${state.name}, $sipCode)';
}

/// Payload of [CallClient.onQualityChanged].
class QualityUpdate {
  /// Creates the payload.
  const QualityUpdate(this.quality, this.call);

  /// The new measurements.
  final CallQuality quality;

  /// The call they belong to.
  final Call call;

  @override
  bool operator ==(Object other) =>
      other is QualityUpdate && other.quality == quality && other.call == call;

  @override
  int get hashCode => Object.hash(quality, call);

  @override
  String toString() => 'QualityUpdate($quality, $call)';
}

/// Payload of [CallClient.onPushRegistrationChanged].
class PushRegistrationChange {
  /// Creates the payload.
  const PushRegistrationChange(this.registered, [this.error]);

  /// Whether this device is registered as a push target.
  final bool registered;

  /// The failure, if any.
  final CallClientException? error;

  @override
  bool operator ==(Object other) =>
      other is PushRegistrationChange &&
      other.registered == registered &&
      other.error == error;

  @override
  int get hashCode => Object.hash(registered, error);

  @override
  String toString() => 'PushRegistrationChange($registered, $error)';
}
