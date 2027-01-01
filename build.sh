#!/bin/zsh
# NotchNoti.app을 빌드하고 서명한다.
# 개발용(./build.sh)도 배포용과 같은 자체 서명 인증서 "NotchNoti"로 서명하고, 앱 이름만 "NotchNoti(Dev)"로 한다
# (2026-12-07 상우님 결정). 개발용과 배포용은 앱 ID(local.notchnoti)가 같은데, 예전처럼 개발용을 Apple Development로
# 서명하면 macOS가 권한(전체 디스크 접근 등)을 앱 ID 하나에 서명 하나로 기억하는 탓에, 한쪽에 준 권한이 다른 쪽에서
# 풀렸다(v1.2로 업데이트하자 전체 디스크 접근을 다시 켜야 했다). 서명이 같으면 어느 쪽에서든 권한이 유지된다.
# "NotchNoti" 인증서가 없으면 Apple Development, 그것도 없으면 ad-hoc으로 서명한다(그때는 권한이 풀릴 수 있다).
#
# 배포용(릴리스에 올릴 앱): RELEASE=1 OUT=build/release ./build.sh
#   RELEASE=1이면 키체인의 자체 서명 인증서 "NotchNoti"로 서명한다(v0.7부터, 2026-12-06 만듦, 2046년까지).
#   서명에는 "NotchNoti"만 들어가고 개발자 이름과 팀 ID는 들어가지 않는다. 인증서가 같으면 macOS가 새 버전도
#   같은 앱으로 보아 사용자가 준 손쉬운 사용 등 권한이 업데이트 뒤에도 유지된다(ad-hoc은 빌드마다 서명 값이 달라 권한이 풀렸다).
#   인증서가 없으면 멈춘다(다른 서명으로 배포하면 모든 사용자의 권한이 다시 풀리므로). 인증서의 비밀 키는 꼭 백업해 둔다.
#   ADHOC=1: ad-hoc 서명(예전 배포 방식, 확인용).
#   OUT으로 출력 폴더를 바꾸면 평소 쓰는 build/NotchNoti.app(권한이 걸려 있는 앱)을 건드리지 않는다.
set -e
cd "$(dirname "$0")"
APP=${OUT:-build}/NotchNoti.app
# 앱 이름: 배포용은 NotchNoti, 개발용은 NotchNoti(Dev)(시스템 설정, 활동 모니터 등에서 구별된다. 파일 이름은 그대로 NotchNoti.app)
if [[ -n "$RELEASE" ]]; then NAME="NotchNoti"; else NAME="NotchNoti(Dev)"; fi
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
# 지원 언어: Resources/Localization의 <언어>.lproj 폴더들(Sources/Support/AppLanguage.swift 머리말 참고).
# 개발 언어는 영어: 시스템 언어 목록에 지원 언어가 하나도 없으면 영어로 보인다(2026-12-09 상우님).
LANGS=(${(f)"$(ls Resources/Localization | grep '\.lproj$' | sed 's/\.lproj$//')"})
LANG_XML=""
for l in "${LANGS[@]}"; do LANG_XML+="<string>$l</string>"; done
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>local.notchnoti</string>
  <key>CFBundleName</key><string>$NAME</string>
  <key>CFBundleDisplayName</key><string>$NAME</string>
  <key>CFBundleExecutable</key><string>NotchNoti</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleLocalizations</key><array>$LANG_XML</array>
  <key>CFBundleShortVersionString</key><string>2.0.0</string>
  <key>LSMinimumSystemVersion</key><string>27.0</string>
  <key>NNUpdateFeedURL</key><string>https://api.github.com/repos/mollangcow/NotchNoti/releases/latest</string>
  <key>NNFeedbackFormURL</key><string></string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>LSUIElement</key><true/>
  <key>NSAppleEventsUsageDescription</key>
  <string>Reads playback info from Spotify and Music, and controls them from the notch, when they play alongside video in a web browser.</string>
  <key>NSAudioCaptureUsageDescription</key>
  <string>Analyzes the loudness of playing audio so the notch waveform moves with Spotify music and with voices in a Discord call. Audio is never saved.</string>
  <key>NSMicrophoneUsageDescription</key>
  <string>Reads how loud your voice is during a Discord call so the call waveform in the notch can show it. Audio is never saved or sent anywhere.</string>
</dict>
</plist>
PLIST
# 대상 macOS 27(2026-12-07 최소 버전 올림): 지정하지 않으면 빌드한 Mac의 버전 이상에서만 실행된다(LSMinimumSystemVersion과 같게 둔다)
# 소스는 Sources/ 아래 폴더별로 둔다(App, Notch, Notifications, Music, System, Voice, Settings, Update, Support, Dev)
SOURCES=(${(f)"$(find Sources -name '*.swift' | sort)"})   # zsh: 한 줄에 파일 하나씩 배열로
# 번역할 문구(Text("…"), String(localized: "…"))의 자리를 strings/에 남긴다(tools/check-strings.swift가 언어 표와 견준다)
STRINGS="${OUT:-build}/strings"
rm -rf "$STRINGS"; mkdir -p "$STRINGS"
swiftc -O -swift-version 5 -target arm64-apple-macos27.0 "${SOURCES[@]}" -lsqlite3 -o "$APP/Contents/MacOS/NotchNoti" \
  -emit-localized-strings -emit-localized-strings-path "$STRINGS"
if [[ -n "$RELEASE" ]]; then
  # 자체 서명 인증서라 "신뢰되지 않음"으로 나오지만 서명에는 문제없다(-v 없이 찾는다)
  if ! security find-identity -p codesigning | grep -q '"NotchNoti"'; then
    echo "배포용 인증서 \"NotchNoti\"가 키체인에 없습니다. 백업한 인증서를 가져온 뒤 다시 빌드하세요." >&2
    exit 1
  fi
  SIGN_ID="NotchNoti"
elif [[ -z "$ADHOC" ]] && security find-identity -p codesigning | grep -q '"NotchNoti"'; then
  SIGN_ID="NotchNoti"   # 개발용도 배포용과 같은 서명(권한이 개발용과 배포용 사이에서 풀리지 않게)
elif [[ -z "$ADHOC" ]] && security find-identity -v -p codesigning | grep -q '"Apple Development'; then
  SIGN_ID="Apple Development"
else
  SIGN_ID="-"
fi
# 음악 정보 도우미: /usr/bin/perl이 불러들이는 라이브러리와 스크립트
mkdir -p "$APP/Contents/Resources"
clang -dynamiclib -fobjc-arc -O2 -target arm64-apple-macos27.0 -framework Foundation -framework AppKit Resources/MediaHelper.m \
  -o "$APP/Contents/Resources/MediaHelper.dylib"
cp Resources/media-helper.pl "$APP/Contents/Resources/"
# 앱 아이콘(tools/make-icon.swift로 그린 그림을 iconutil로 묶은 것. 그림을 바꾸면 README의 방법대로 다시 만든다)
cp Resources/AppIcon.icns "$APP/Contents/Resources/"
cp Resources/UpdateHistory.json "$APP/Contents/Resources/"   # 설정 → 일반 → 업데이트 내역
cp -R Resources/Localization/*.lproj "$APP/Contents/Resources/"   # 언어별 문구 표(ko는 비어 있음)
codesign --force --sign "$SIGN_ID" "$APP/Contents/Resources/MediaHelper.dylib"
codesign --force --sign "$SIGN_ID" "$APP"
echo "서명: $SIGN_ID"
echo "빌드 완료: $PWD/$APP"
