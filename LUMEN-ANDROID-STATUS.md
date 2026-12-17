# Lumen Android project — status of the edited setup

## Kept from the supplied original script
- Capacitor Android project generation.
- Native LumenDevice plugin.
- Accessibility service for screen reading, gestures, text entry and global actions.
- Wake-word foreground service, overlay and notification listener.
- Native speech recognition and text-to-speech bridge.
- Existing online Lumen web app URL.

## Added
- GitHub Actions workflow to build and upload a debug APK.
- APK size reporting and a warning when it is below 100 MiB.
- An `offline-model/` integration note so model files are not replaced by fake padding.

## Not complete yet
- The supplied script does not contain the full Lumen web app bundle, an offline language
  model, tokenizer, on-device inference runtime, or local chat UI.
- Therefore this setup builds the native Android shell and existing phone-control bridge,
  but it cannot yet provide offline AI question-answering.
- The current web app URL remains online-hosted; WebView cache is not a dependable
  offline app implementation.
- 100 MiB is not forced. The APK will only exceed that size when genuine app/model assets
  are included.
- Android limits some protected settings/actions. Accessibility control requires the
  user to enable the service in Android Settings; sensitive actions should ask for consent.

## GitHub use
1. Put the built Lumen web app into `www/` (at minimum `www/index.html`).
2. Commit this script and `.github/workflows/android-apk.yml` to the repository.
3. Run the script in an Ubuntu environment with Node.js/npm installed, or let the workflow
   run on push / via Actions > Build Lumen Android APK.
4. Download the `lumen-android-debug-apk` workflow artifact.
