import 'dart:io' show Platform;

/// AdMob configuration. Defaults are Google's public *test* ids so debug and
/// emulator runs never serve real ads. Release builds pass the real banner id:
/// `--dart-define=ADMOB_BANNER_ID=ca-app-pub-.../...` (see docs/android-release.md).
class AdConfig {
  const AdConfig._();

  /// Google's sample anchored-adaptive banner unit for Android.
  static const testBannerId = 'ca-app-pub-3940256099942544/9214589741';

  static const bannerId = String.fromEnvironment(
    'ADMOB_BANNER_ID',
    defaultValue: testBannerId,
  );

  static const _flag = bool.fromEnvironment('ADS_ENABLED', defaultValue: true);

  /// Ads exist on Android only (host `flutter test` runs report false).
  static bool get enabled => _flag && Platform.isAndroid;
}
