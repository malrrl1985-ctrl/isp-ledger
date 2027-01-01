# isp-ledger
name: Build Android Release APK

on:
  push:
    branches: [ main, master ]
  workflow_dispatch:

jobs:
  build:
    runs-on: ubuntu-latest

    steps:
      - name: Checkout repository
        uses: actions/checkout@v4

      - name: Setup Java
        uses: actions/setup-java@v4
        with:
          distribution: temurin
          java-version: '17'

      - name: Setup Flutter
        uses: subosito/flutter-action@v2
        with:
          channel: stable
          cache: true

      - name: Generate Android project files
        run: flutter create --platforms=android .

      - name: Enforce Android SDK versions
        run: |
          python3 - <<'EOF'
          from pathlib import Path

          app_gradle = Path('android/app/build.gradle.kts')
          if not app_gradle.exists():
              app_gradle = Path('android/app/build.gradle')

          if app_gradle.exists():
              txt = app_gradle.read_text(encoding='utf-8')
              txt = txt.replace('minSdk = flutter.minSdkVersion', 'minSdk = 21')
              txt = txt.replace('minSdkVersion flutter.minSdkVersion', 'minSdkVersion 21')
              txt = txt.replace('compileSdk = flutter.compileSdkVersion', 'compileSdk = 35')
              txt = txt.replace('compileSdkVersion flutter.compileSdkVersion', 'compileSdkVersion 35')
              app_gradle.write_text(txt, encoding='utf-8')
          EOF

      - name: Install dependencies
        run: flutter pub get

      - name: Build release APK
        run: flutter build apk --release --stacktrace

      - name: Upload APK artifact
        if: success()
        uses: actions/upload-artifact@v4
        with:
          name: isp-ledger-release-apk
          path: build/app/outputs/flutter-apk/app-release.apk
          retention-days: 30
