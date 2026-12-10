# Android release (Quay Là Dzô, `vn.dzoquay.app`)

## One-time: create the upload keystore (do NOT commit it)

```bash
keytool -genkeypair -v -storetype JKS -keyalg RSA -keysize 2048 -validity 10000 \
  -keystore ~/quayladzo-upload.jks -alias upload
```

- Keep `quayladzo-upload.jks` and its passwords in a password manager **and** an
  offline backup (USB / encrypted drive). Never put them in git, chat or issues.
- Enrol the app in **Play App Signing** (default for new apps): Google holds the
  real app-signing key; this keystore is only the *upload* key and can be reset
  through Play support if lost. Without Play App Signing, losing it means you can
  never update the app.

## Per-machine: `mobile/android/key.properties` (git-ignored)

```properties
storePassword=...
keyPassword=...
keyAlias=upload
storeFile=/absolute/path/to/quayladzo-upload.jks
```

## Build the bundle

```bash
cd mobile
ORG_GRADLE_PROJECT_admobAppId='ca-app-pub-8138776082051809~6962724398' \
flutter build appbundle --release \
  --dart-define=ADMOB_BANNER_ID='ca-app-pub-8138776082051809/6079732612'
# -> build/app/outputs/bundle/release/app-release.aab
```

AdMob banner (CKH-30): debug/emulator builds default to Google's **test** ids
(App ID `ca-app-pub-3940256099942544~3347511713`, banner
`ca-app-pub-3940256099942544/9214589741`) - never click real ads on a dev
device. The Play upload build MUST pass the real ids as above (App ID via the
`admobAppId` Gradle property / env var, banner via `--dart-define`); a release
built without them ships Google's test ads. Banners appear only in the lobby
(Wi-Fi/online) and the one-device player setup; the build adds the
`com.google.android.gms.permission.AD_ID` permission automatically. Disable ads
with `--dart-define=ADS_ENABLED=false`.

A release build without `key.properties` fails with a clear error instead of
falling back to the debug key.

Bump `version:` in `mobile/pubspec.yaml` (`name+code`) for every upload; Play
requires a strictly larger versionCode each time. Current: `1.0.0+2`.

## Verify

```bash
bundletool dump manifest --bundle=app-release.aab | grep -E "package=|versionCode|targetSdk"
keytool -printcert -jarfile app-release.aab   # must show YOUR upload cert
```
