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
      other.connection == connection;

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
  );

  /// Contains no phone number, like the native description.
  @override
  String toString() {
    final short = id.length > 8 ? id.substring(0, 8) : id;
    return 'Call($short, ${direction.name}, ${state.name}, muted: $isMuted, '
        'hold: $isOnHold, ${connection.name}, ${endReason.name})';
  }
}
