# iOS release (App Store)

Bundle id `vn.dzoquay.app`, iPhone only, iOS 15+. Upload needs a Mac with **Xcode 26+**.

## AdMob (non-personalized, no ATT)
- App ID: `ios/Flutter/{Debug,Release}.xcconfig` default to Google's public **test** id.
  Real id: put `ADMOB_APP_ID = ca-app-pub-XXXX~YYYY` in git-ignored `ios/Flutter/Local.xcconfig`
  (or pass `ADMOB_APP_ID=...` to xcodebuild). Never commit it.
- Banner id: `flutter build ipa --release --dart-define=ADMOB_BANNER_ID=ca-app-pub-XXXX/ZZZZ`
  (defaults to Google's iOS test banner).
- iOS requests `nonPersonalizedAds: true`; the app never asks for ATT, so there is
  intentionally **no** `NSUserTrackingUsageDescription` and App Privacy must say "no tracking".
- `PrivacyInfo.xcprivacy` (app): no tracking, nothing collected by the app itself; the
  SDKs ship their own manifests.

## Build
    flutter build ios --release --no-codesign                # compile check
    flutter build ipa --release --dart-define=ADMOB_BANNER_ID=...   # needs signing + Xcode 26
