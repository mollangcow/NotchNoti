#!/bin/zsh
# NotchNoti.app을 빌드하고 서명한다.
# 키체인에 Apple Development 인증서가 있으면 그것으로 서명한다. 이 경우 다시 빌드해도
# 손쉬운 사용 권한이 유지된다. 인증서가 없으면 ad-hoc 서명을 쓰고, 그때는 빌드할 때마다
# 권한을 다시 켜야 할 수 있다.
#
# 배포용(릴리스에 올릴 앱): ADHOC=1 OUT=build/release ./build.sh
#   ADHOC=1이면 인증서가 있어도 ad-hoc 서명을 쓴다(서명에 개발자 이름과 팀 ID가 들어가지 않는다).
#   OUT으로 출력 폴더를 바꾸면 평소 쓰는 build/NotchNoti.app(권한이 걸려 있는 앱)을 건드리지 않는다.
set -e
cd "$(dirname "$0")"
APP=${OUT:-build}/NotchNoti.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>local.notchnoti</string>
  <key>CFBundleName</key><string>NotchNoti</string>
  <key>CFBundleExecutable</key><string>NotchNoti</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.6</string>
  <key>LSMinimumSystemVersion</key><string>26.0</string>
  <key>NNUpdateFeedURL</key><string>https://api.github.com/repos/mollangcow/NotchNoti/releases/latest</string>
  <key>LSUIElement</key><true/>
  <key>NSAudioCaptureUsageDescription</key>
  <string>스포티파이 음악에 맞춰 노치의 파형을 움직이려고 재생 중인 소리의 세기를 분석합니다. 소리는 저장하지 않습니다.</string>
</dict>
</plist>
PLIST
# 대상 macOS 26: 지정하지 않으면 빌드한 Mac의 버전 이상에서만 실행된다(LSMinimumSystemVersion과 같게 둔다)
swiftc -O -swift-version 5 -target arm64-apple-macos26.0 main.swift NotchUI.swift Media.swift EmojiData.swift Settings.swift Screens.swift DiscordVoice.swift -lsqlite3 -o "$APP/Contents/MacOS/NotchNoti"
if [[ -z "$ADHOC" ]] && security find-identity -v -p codesigning | grep -q '"Apple Development'; then
  SIGN_ID="Apple Development"
else
  SIGN_ID="-"
fi
# 음악 정보 도우미: /usr/bin/perl이 불러들이는 라이브러리와 스크립트
mkdir -p "$APP/Contents/Resources"
clang -dynamiclib -fobjc-arc -O2 -target arm64-apple-macos26.0 -framework Foundation -framework AppKit MediaHelper.m \
  -o "$APP/Contents/Resources/MediaHelper.dylib"
cp media-helper.pl "$APP/Contents/Resources/"
codesign --force --sign "$SIGN_ID" "$APP/Contents/Resources/MediaHelper.dylib"
codesign --force --sign "$SIGN_ID" "$APP"
echo "서명: $SIGN_ID"
echo "빌드 완료: $PWD/$APP"
