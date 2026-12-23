import 'enums.dart';

/// An immutable snapshot of a call.
///
/// Equality compares every field, so a new snapshot of the same call (muted, held, ended…) is not `==` to the old one
/// and `ValueNotifier`, `Stream.distinct` or state-management libraries see the change. To know whether two snapshots
/// belong to the same call, compare [id].
class Call {
  /// Creates a call snapshot. Normally instances come from [CallClient].
  const Call({
    required this.id,
    required this.direction,
    required this.remoteNumber,
    this.remoteName,
    required this.state,
    required this.isVideo,
    required this.isMuted,
    required this.isOnHold,
    required this.endReason,
    required this.sipCode,
    this.connectedAt,
    required this.connection,
    this.hangupCode,
    this.hangupReason,
  });

  /// Call identifier (a UUID string).
  final String id;

  /// Who started the call.
  final CallDirection direction;

  /// The remote number. Treat as personal data; never log it in full.
  final String remoteNumber;

  /// The remote display name, if known.
  final String? remoteName;

  /// Current lifecycle state.
  final CallState state;

  /// Always false in 1.0.0 (audio only).
  final bool isVideo;

  /// Whether the microphone is muted.
  final bool isMuted;

  /// Whether the call is on hold.
  final bool isOnHold;

  /// Why the call ended; [CallEndReason.notEnded] while it is live.
  final CallEndReason endReason;

  /// The last SIP status code.
  final int sipCode;

  /// When the call became active (UTC), or null before that.
  final DateTime? connectedAt;

  /// Connection health.
  final CallConnection connection;

  /// Why the PBX ended the call, as a code it defines (for example `sip_number_not_owned`), or null.
  ///
  /// Read from the message that ended the call; null is normal (most PBXs send nothing, and a call ended by a
  /// message this device sent, such as hanging up, has none). Treat unknown values as opaque text. Always comes from
  /// the same message as [hangupReason]. Android: always null until the native SDK reports it.
  final String? hangupCode;

  /// The PBX's human-readable text for [hangupCode], or null.
  ///
  /// May contain a phone number: treat it as personal data and do not log it. It is not included in [toString].
  final String? hangupReason;

  @override
  bool operator ==(Object other) =>
      other is Call &&
      other.id == id &&
      other.direction == direction &&
      other.remoteNumber == remoteNumber &&
      other.remoteName == remoteName &&
      other.state == state &&
      other.isVideo == isVideo &&
      other.isMuted == isMuted &&
      other.isOnHold == isOnHold &&
      other.endReason == endReason &&
      other.sipCode == sipCode &&
      other.connectedAt == connectedAt &&
      other.connection == connection &&
      other.hangupCode == hangupCode &&
      other.hangupReason == hangupReason;

  @override
  int get hashCode => Object.hash(
    id,
    direction,
    remoteNumber,
    remoteName,
    state,
    isVideo,
    isMuted,
    isOnHold,
    endReason,
    sipCode,
    connectedAt,
    connection,
    hangupCode,
    hangupReason,
  );

  /// Contains no phone number, like the native description.
  @override
  String toString() {
    final short = id.length > 8 ? id.substring(0, 8) : id;
    return 'Call($short, ${direction.name}, ${state.name}, muted: $isMuted, '
        'hold: $isOnHold, ${connection.name}, ${endReason.name})';
  }
}
