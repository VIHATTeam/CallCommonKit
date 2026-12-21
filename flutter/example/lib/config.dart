/// Test configuration injected at build time with
/// `--dart-define-from-file=.env.json` (gitignored; template: `.env.example.json`).
/// Nothing here is a default endpoint or account.
class ExampleConfig {
  static const authBaseUrl = String.fromEnvironment('AUTH_BASE_URL');
  static const username = String.fromEnvironment('USERNAME');
  static const password = String.fromEnvironment('PASSWORD');
  static const tenantId = String.fromEnvironment('TENANT_ID');

  /// Names of the required keys that are empty, for a readable message in the UI.
  static List<String> get missing => [
    if (authBaseUrl.isEmpty) 'AUTH_BASE_URL',
    if (username.isEmpty) 'USERNAME',
    if (password.isEmpty) 'PASSWORD',
  ];
}

/// Keeps the last 3 digits of a phone number for debug logs.
String maskNumber(String number) {
  if (number.length <= 3) return '***';
  return '${'*' * (number.length - 3)}${number.substring(number.length - 3)}';
}
