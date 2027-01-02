// SettingKey.swift: 설정과 앱이 기억하는 상태의 저장 이름(UserDefaults 키) 목록.
//
// 키를 글자로 부르지 않고 이 목록으로 불러 오타를 빌드가 잡게 한다(AppSettings.isOn(.discordVoice)).
// 새 설정은 여기에 한 줄을 넣는다. 값(저장 이름)은 사용자 Mac에 이미 저장된 이름이므로 바꾸지 않는다.

import Foundation

enum SettingKey: String, CaseIterable {
    /// 노치에 알림 표시(전체 스위치, 2026-12-28)
    case notiOn = "noti.on"
    /// 알림 규칙(NotiRule): 전체 기본값과, 기본값을 따르지 않고 따로 설정한 앱([번들 ID 소문자: 규칙])
    case notiDefaultRule = "noti.defaultRule", notiAppRules = "noti.appRules"
    /// 알림을 띄우지 않을 화면(화면 ID 목록). 여기에 없는 화면은 모두 띄운다(2026-12-29)
    case notiOffScreens = "noti.offScreens"
    /// 알림을 살짝 펼쳐 띄울 화면(화면 ID 목록). 여기에 없는 화면은 인라인(2026-12-29)
    case notiPeekScreens = "noti.peekScreens"
    /// 지금 재생 중(음악, 웹, 통화)을 띄우지 않을 화면(화면 ID 목록). 여기에 없는 화면은 모두 띄운다(2027-01-02)
    case playingOffScreens = "playing.offScreens"
    /// 알림 미리보기가 떠 있는 시간: 1~5(초, 0.5 단위)
    case notiStay = "noti.stay"
    /// 카카오톡 프로필 사진
    case kakaoPhoto = "kakao.photo"
    /// 디스코드 보이스 채널 표시와 제어
    case discordVoice = "discord.voice"
    case voiceWave = "discord.voiceWave"
    // 음악
    case featureMusic = "feature.music"
    case musicWave = "music.wave"
    case musicLiveWave = "music.liveWave"
    case musicPauseKeep = "music.pauseKeep"
    case musicSourceSpotify = "music.source.spotify", musicSourceAppleMusic = "music.source.appleMusic"
    case musicSourceYoutubeMusicApp = "music.source.youtubeMusicApp", musicSourceWeb = "music.source.web"
    /// 웹 재생을 미리보기(노치, 아일랜드 인라인)에서 보일지: 이름(제목), 앨범 커버. 값은 show, hide(2026-12-10)
    case musicWebTitle = "music.web.title", musicWebArt = "music.web.art"
    // 화면과 대시보드
    /// 노치를 띄울 외장 모니터([화면 ID: 켬]), 처음 연결한 모니터에도 띄울지(2026-12-29)
    case displayExternal = "display.external", displayNewOn = "display.newOn"
    case displayFullscreenHide = "display.fullscreenHide"
    case dashboardOpen = "dashboard.open", dashDate = "dash.date", dashOutput = "dash.output"
    /// 제어 센터(알림 센터 오른쪽 위)의 타이머 버튼(2026-12-29)과 스톱워치 버튼(2026-12-30)
    case dashTimer = "dash.timer", dashStopwatch = "dash.stopwatch"
    /// 제어 센터의 화면 계산기 버튼(2026-12-30, 기본은 끔: 화면 녹화 권한과 인식 준비가 필요해 켠 사람만)
    case dashCalculator = "dash.calculator"
    /// 제어 센터의 클립보드 버튼, 최대 보관 개수, 기록 제외 앱, 스크린샷 클립보드 전용 저장, 이미지 저장 위치
    case dashClipboard = "dash.clipboard", clipboardLimit = "clipboard.limit", clipboardExcludedApps = "clipboard.excludedApps", clipboardScreenshotOnly = "clipboard.screenshotOnly", clipboardSaveFolder = "clipboard.saveFolder"
    /// 클립보드를 여는 전역 단축키("키 코드:조합키 값", 빈 글자면 쓰지 않음, 없으면 기본값 fn+V)
    case clipboardShortcut = "clipboard.shortcut"
    /// 알림 센터를 여는 전역 단축키(형식은 위와 같음, 기본값 fn+B)
    case dashboardShortcut = "dashboard.shortcut"
    /// 스크롤 캡처: 켬, 단축키, 마지막에 쓴 범위
    case dashCapture = "dash.capture", captureShortcut = "capture.shortcut", captureMode = "capture.mode"
    case islandIdle = "island.idle", islandClock = "island.clock"
    // 화면 표시(OSD)와 이모지
    case osdVolume = "osd.volume", osdBrightness = "osd.brightness", osdInput = "osd.input", osdFocus = "osd.focus"
    case featureEmoji = "feature.emoji", emojiFirstTab = "emoji.firstTab"
    // 앱이 기억하는 상태(설정 화면에는 없음)
    case audioHeard = "audio.heard"
    /// 클립보드 패널을 마지막으로 닫은 때(그 뒤에 복사한 항목에 파란 점을 찍는다)
    case clipboardSeenAt = "clipboard.seenAt"
    case appLastVersion = "app.lastVersion"
    /// 도는 타이머(앱을 다시 켜도 이어지게)
    case timerState = "timer.state"
    case clearedBefore = "clearedBefore"
    case dismissedNotifications = "dismissedNotifications"
    case menuBarHeights = "menuBarHeights"
    /// 알림이 온 그 밖의 앱(번들 ID). 설정의 앱 목록에 보인다.
    case notiSeenApps = "noti.seenApps"

}
