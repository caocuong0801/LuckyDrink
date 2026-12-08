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
flutter build appbundle --release
# -> build/app/outputs/bundle/release/app-release.aab
```

A release build without `key.properties` fails with a clear error instead of
falling back to the debug key.

Bump `version:` in `mobile/pubspec.yaml` (`name+code`) for every upload; Play
requires a strictly larger versionCode each time. Current: `1.0.0+2`.

## Verify

```bash
bundletool dump manifest --bundle=app-release.aab | grep -E "package=|versionCode|targetSdk"
keytool -printcert -jarfile app-release.aab   # must show YOUR upload cert
```
