import 'package:flutter/services.dart';

import 'call.dart';
import 'enums.dart';
import 'errors.dart';
import 'events.dart';
import 'messages.g.dart';
import 'models.dart';

Call callFromMessage(CallMessage m) => Call(
  id: m.id,
  direction: CallDirection.fromValue(m.direction),
  remoteNumber: m.remoteNumber,
  remoteName: m.remoteName,
  state: CallState.fromValue(m.state),
  isVideo: m.isVideo,
  isMuted: m.isMuted,
  isOnHold: m.isOnHold,
  endReason: CallEndReason.fromValue(m.endReason),
  sipCode: m.sipCode,
  connectedAt: m.connectedAtMs == null
      ? null
      : DateTime.fromMillisecondsSinceEpoch(m.connectedAtMs!, isUtc: true),
  connection: CallConnection.fromValue(m.connection),
  hangupCode: m.hangupCode,
  hangupReason: m.hangupReason,
);

SipCredentials credentialsFromMessage(SipCredentialsMessage m) =>
    SipCredentials(
      username: m.username,
      password: m.password,
      realm: m.realm,
      proxy: m.proxy,
      extensionId: m.extensionId,
    );

SipCredentialsMessage credentialsToMessage(SipCredentials c) =>
    SipCredentialsMessage(
      username: c.username,
      password: c.password,
      realm: c.realm,
      proxy: c.proxy,
      extensionId: c.extensionId,
    );

ExtensionInfo extensionFromMessage(ExtensionInfoMessage m) => ExtensionInfo(
  id: m.id,
  number: m.number,
  password: m.password,
  realm: m.realm,
  outboundProxy: m.outboundProxy,
  credentials: credentialsFromMessage(m.credentials),
);

CallQuality qualityFromMessage(QualityMessage m) => CallQuality(
  level: CallQualityLevel.fromValue(m.level),
  mos: m.mos,
  jitter: m.jitter,
  packetLoss: m.packetLoss,
  latency: m.latency,
);

CallClientException errorFromMessage(ErrorMessage m) => CallClientException(
  CallErrorCode.fromValue(m.code),
  m.message,
  nativeCode: m.code,
);

/// Maps any bridge failure to a [CallClientException]; unparsable or unknown codes become `unknown`.
CallClientException exceptionFromPlatform(PlatformException e) {
  final raw = int.tryParse(e.code) ?? 0;
  return CallClientException(
    CallErrorCode.fromValue(raw),
    e.message ?? 'Native call failed.',
    nativeCode: raw,
  );
}

RegistrationChange registrationChange(int state, ErrorMessage? error) =>
    RegistrationChange(
      RegistrationState.fromValue(state),
      error == null ? null : errorFromMessage(error),
    );
