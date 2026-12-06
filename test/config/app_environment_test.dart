import 'package:flutter_test/flutter_test.dart';
import 'package:tcgp_trading_app/config/app_environment.dart';

void main() {
  group('AppEnvironment.resolve', () {
    test('a release build with no ENV runs against prod', () {
      final env = AppEnvironment.resolve('', isRelease: true);
      expect(env, AppEnvironment.prod);
      expect(env.envFile, '.env.prod');
    });

    test('a debug build with no ENV runs against dev', () {
      final env = AppEnvironment.resolve('', isRelease: false);
      expect(env, AppEnvironment.dev);
      expect(env.envFile, '.env.dev');
    });

    test('ENV=prod picks prod in a debug build', () {
      expect(AppEnvironment.resolve('prod', isRelease: false),
          AppEnvironment.prod);
    });

    test('ENV=dev picks dev', () {
      expect(AppEnvironment.resolve('dev', isRelease: true),
          AppEnvironment.dev);
    });

    test('an unknown ENV is refused rather than guessed', () {
      expect(() => AppEnvironment.resolve('staging', isRelease: false),
          throwsStateError);
    });
  });
}
