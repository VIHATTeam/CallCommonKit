import 'enums.dart';

/// SIP credentials for [CallClient.register]. [toString] hides the password.
class SipCredentials {
  /// Creates credentials.
  const SipCredentials({
    required this.username,
    required this.password,
    required this.realm,
    this.proxy,
    this.extensionId,
  });

  /// SIP username.
  final String username;

  /// SIP password. Never logged.
  final String password;

  /// SIP realm (domain).
  final String realm;

  /// Optional outbound proxy.
  final String? proxy;

  /// Optional extension identifier.
  final String? extensionId;

  @override
  String toString() => 'SipCredentials($username@$realm, password: ***)';
}

/// An extension the user may register with.
class ExtensionInfo {
  /// Creates an extension description.
  const ExtensionInfo({
    required this.id,
    required this.number,
    required this.password,
    required this.realm,
    this.outboundProxy,
    required this.credentials,
  });

  /// Extension identifier.
  final String id;

  /// Extension number.
  final String number;

  /// Extension password. Never logged.
  final String password;

  /// Realm (domain).
  final String realm;

  /// Optional outbound proxy.
  final String? outboundProxy;

  /// Credentials ready for [CallClient.register].
  final SipCredentials credentials;

  @override
  String toString() => 'ExtensionInfo($number@$realm)';
}

/// Media quality measurements for an active call.
class CallQuality {
  /// Creates a quality sample.
  const CallQuality({
    required this.level,
    required this.mos,
    required this.jitter,
    required this.packetLoss,
    required this.latency,
  });

  /// Coarse level.
  final CallQualityLevel level;

  /// Mean opinion score, 1-5.
  final double mos;

  /// Jitter in milliseconds.
  final double jitter;

  /// Packet loss in percent.
  final double packetLoss;

  /// Latency in milliseconds.
  final double latency;

  @override
  bool operator ==(Object other) =>
      other is CallQuality &&
      other.level == level &&
      other.mos == mos &&
      other.jitter == jitter &&
      other.packetLoss == packetLoss &&
      other.latency == latency;

  @override
  int get hashCode => Object.hash(level, mos, jitter, packetLoss, latency);

  @override
  String toString() =>
      'CallQuality(${level.name}, mos: $mos, jitter: $jitter, '
      'loss: $packetLoss, latency: $latency)';
}
