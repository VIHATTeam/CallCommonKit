/// Flutter bridge for the CallCommonKit calling SDK.
///
/// Use [CallClient.instance]; call `attach()` once at startup. Only hand-written public types are exported.
library;

export 'src/call.dart' show Call;
export 'src/call_client.dart' show CallClient;
export 'src/enums.dart'
    show
        AudioOutput,
        CallConnection,
        CallDirection,
        CallEndReason,
        CallQualityLevel,
        CallState,
        ConsultState,
        NetworkType,
        RegistrationState;
export 'src/errors.dart' show CallClientException, CallErrorCode;
export 'src/events.dart'
    show
        ConsultChange,
        PushRegistrationChange,
        QualityUpdate,
        RegistrationChange;
export 'src/models.dart' show CallQuality, ExtensionInfo, SipCredentials;
