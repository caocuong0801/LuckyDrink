import 'dart:io' show Platform;

/// AdMob configuration. Defaults are Google's public *test* ids so debug and
/// emulator runs never serve real ads. Release builds pass the real banner id:
/// `--dart-define=ADMOB_BANNER_ID=ca-app-pub-.../...` (see docs/android-release.md,
/// docs/ios-release.md). The iOS App ID lives in ios/Flutter/*.xcconfig.
class AdConfig {
  const AdConfig._();

  /// Google's sample anchored-adaptive banner unit for Android.
  static const testBannerId = 'ca-app-pub-3940256099942544/9214589741';

  /// Google's sample adaptive banner unit for iOS.
  static const testBannerIdIos = 'ca-app-pub-3940256099942544/2435281174';

  static const _bannerIdOverride = String.fromEnvironment('ADMOB_BANNER_ID');

  /// The real id from `--dart-define=ADMOB_BANNER_ID`, else the platform's test id.
  static String get bannerId => _bannerIdOverride.isNotEmpty
      ? _bannerIdOverride
      : (Platform.isIOS ? testBannerIdIos : testBannerId);

  static const _flag = bool.fromEnvironment('ADS_ENABLED', defaultValue: true);

  /// Ads exist on Android and iOS (host `flutter test` runs report false).
  static bool get enabled => _flag && (Platform.isAndroid || Platform.isIOS);

  /// iOS ships non-personalized ads only: the app never asks for ATT, so it
  /// must not request personalized ads (App Privacy answer = "no tracking").
  static bool get nonPersonalizedAds => Platform.isIOS;
}
