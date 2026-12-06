name: Build APK
on:
  workflow_dispatch:
  push:
    branches: [main]
permissions:
  contents: write
jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: actions/setup-node@v4
        with:
          node-version: 20
      - uses: actions/setup-java@v4
        with:
          distribution: temurin
          java-version: 17

      - name: Generate project
        run: bash setup.sh

      - name: Create a stable signing key (first run only, committed once so the QR checksum never changes)
        run: |
          if [ ! -f lumen.keystore ]; then
            keytool -genkeypair -v -keystore lumen.keystore -alias lumen \
              -keyalg RSA -keysize 2048 -validity 36500 \
              -storepass lumenai123 -keypass lumenai123 \
              -dname "CN=Lumen AI, OU=Lumen, O=Lumen, L=NA, S=NA, C=IN"
            git config user.name "lumen-bot"
            git config user.email "lumen-bot@users.noreply.github.com"
            git add lumen.keystore
            git commit -m "Add stable signing key [skip ci]"
            git push
          fi

      - name: Sign config
        run: |
          cat >> android/app/build.gradle << 'EOF'

          android {
              signingConfigs {
                  release {
                      storeFile file("${rootDir}/../lumen.keystore")
                      storePassword "lumenai123"
                      keyAlias "lumen"
                      keyPassword "lumenai123"
                  }
              }
              buildTypes {
                  release {
                      signingConfig signingConfigs.release
                  }
              }
          }
          EOF

      - name: Build
        run: |
          chmod +x android/gradlew
          cd android && ./gradlew assembleRelease --no-daemon

      - name: Checksum + Device Owner QR
        run: |
          pip install qrcode[pil] --break-system-packages -q
          APK=android/app/build/outputs/apk/release/app-release.apk
          CKSUM=$(python3 -c "
          import hashlib, base64
          h = hashlib.sha256(open('$APK','rb').read()).digest()
          print(base64.urlsafe_b64encode(h).decode().rstrip('='))
          ")
          URL="https://github.com/${{ github.repository }}/releases/download/latest/app-release.apk"
          python3 -c "
          import json, qrcode
          data = {
            'android.app.extra.PROVISIONING_DEVICE_ADMIN_COMPONENT_NAME': 'app.lumen.ai/.LumenAdminReceiver',
            'android.app.extra.PROVISIONING_DEVICE_ADMIN_PACKAGE_DOWNLOAD_LOCATION': '$URL',
            'android.app.extra.PROVISIONING_DEVICE_ADMIN_PACKAGE_CHECKSUM': '$CKSUM',
            'android.app.extra.PROVISIONING_SKIP_ENCRYPTION': True,
            'android.app.extra.PROVISIONING_LEAVE_ALL_SYSTEM_APPS_ENABLED': True
          }
          open('provisioning.json','w').write(json.dumps(data))
          qrcode.make(json.dumps(data)).save('device-owner-qr.png')
          "

      - uses: softprops/action-gh-release@v2
        with:
          tag_name: latest
          name: Lumen APK
          make_latest: true
          files: |
            android/app/build/outputs/apk/release/app-release.apk
            device-owner-qr.png
            provisioning.json
