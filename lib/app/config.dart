/// Build-time settings, one file per flavour in `env/` (`--dart-define-from-file=env/local.json`).
class Config {
  static const flavor = String.fromEnvironment('FMD_FLAVOR', defaultValue: 'local');

  /// `demo`: every endpoint is answered on the phone from data/ (the default for now).
  /// `api`: the real backend at [apiBase].
  static const demo = String.fromEnvironment('FMD_DATA', defaultValue: 'demo') == 'demo';

  /// Every screen of the demo's design. In `api` builds, what the backend can't answer yet is answered on the phone
  /// (core/api/demo/union_backend.dart). Off in production until those have a real backend: sample dentists, posts and
  /// jobs must never reach the Play Store as if they were real.
  static const full = demo || flavor != 'production';

  /// Android emulator → host: http://10.0.2.2:8000/api/v1. A phone on Wi-Fi: the machine's LAN IP.
  static const apiBase = String.fromEnvironment('FMD_API_BASE', defaultValue: 'http://10.0.2.2:8000/api/v1');

  /// Production sits behind HTTP basic auth until launch (BLOCKERS.md). Test builds only.
  static const gateUser = String.fromEnvironment('FMD_GATE_USER');
  static const gatePassword = String.fromEnvironment('FMD_GATE_PASSWORD');

  /// The server refuses every POST, PUT, PATCH and DELETE whose `Origin` isn't in its ALLOWED_ORIGINS,
  /// and (outside local and test) one with no Origin at all (core/csrf.py). A native app sends none, so
  /// against staging or production the backend must exempt the app. Until it does, a test build can send
  /// an Origin the backend allows with FMD_ORIGIN. Unset by default: never ship a faked browser origin.
  static const origin = String.fromEnvironment('FMD_ORIGIN');

  /// Where the backend's invite emails point (Clinic OS web); the app claims these links.
  static const inviteHost = String.fromEnvironment('FMD_INVITE_HOST', defaultValue: 'clinic.findmydentist.io');

  /// The sister apps FMD One hands off to (web links; an installed app claims them).
  static const clinicOsUrl = String.fromEnvironment(
    'FMD_CLINIC_OS_URL',
    defaultValue: 'https://clinic.findmydentist.io',
  );
  static const scholarUrl = String.fromEnvironment('FMD_SCHOLAR_URL', defaultValue: 'https://scholar.findmydentist.io');

  /// The API origin, for resolving the relative `photo_url`s the API returns.
  static Uri get apiOrigin {
    final u = Uri.parse(apiBase);
    return u.replace(path: '', query: null);
  }

  static String absolute(String path) => path.startsWith('http') ? path : apiOrigin.resolve(path).toString();
}
