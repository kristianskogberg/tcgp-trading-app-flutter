/// Which Supabase the app talks to: the local stack (dev) or the hosted
/// project (prod). Chosen with `--dart-define=ENV=dev|prod`.
enum AppEnvironment {
  dev('.env.dev'),
  prod('.env.prod');

  const AppEnvironment(this.envFile);

  /// The asset the app loads its Supabase and Google settings from.
  final String envFile;

  /// The environment this build runs against: [define] is the ENV value,
  /// empty when none was given. With none, release builds use prod and
  /// debug and profile builds use dev, so test data stays out of production.
  static AppEnvironment resolve(String define, {required bool isRelease}) {
    if (define.isEmpty) return isRelease ? prod : dev;
    for (final env in values) {
      if (env.name == define) return env;
    }
    throw StateError(
      'Unknown ENV "$define". Use --dart-define=ENV=dev or ENV=prod.',
    );
  }

  /// The environment of the running build.
  static AppEnvironment current({required bool isRelease}) =>
      resolve(const String.fromEnvironment('ENV'), isRelease: isRelease);
}
