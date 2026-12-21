// SettingKey.swift: 설정과 앱이 기억하는 상태의 저장 이름(UserDefaults 키) 목록.
//
// 키를 글자로 부르지 않고 이 목록으로 불러 오타를 빌드가 잡게 한다(AppSettings.isOn(.discordVoice)).
// 새 설정은 여기에 한 줄을 넣는다. 값(저장 이름)은 사용자 Mac에 이미 저장된 이름이므로 바꾸지 않는다.

import Foundation

enum SettingKey: String, CaseIterable {
    // 앱별 알림(카카오톡, 디스코드): 켜기, 보낸 사람 표시, 메시지 표시, 가리기 범위, (카카오톡) 프로필 사진
    case kakaoOn = "kakao.on", kakaoSender = "kakao.sender", kakaoMessage = "kakao.message", kakaoScope = "kakao.scope"
    case kakaoPhoto = "kakao.photo"
    case discordOn = "discord.on", discordSender = "discord.sender", discordMessage = "discord.message", discordScope = "discord.scope"
    /// 디스코드 보이스 채널 표시와 제어
    case discordVoice = "discord.voice"
    // 그 밖의 앱 알림(2026-12-21): 모든 앱 알림 받기(기본 끔), 끈 앱 목록(번들 ID 소문자), 그 밖의 앱 보낸 사람·메시지 가리기
    case notiAllApps = "noti.allApps", notiDisabledApps = "noti.disabledApps"
    /// 조용한 앱(번들 ID 소문자): 알림 센터 목록 맨 아래에 흐린 한 줄로 접어 둔다
    case notiQuietApps = "noti.quietApps"
    case otherSender = "other.sender", otherMessage = "other.message", otherScope = "other.scope"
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
    case displayMode = "display.mode", displayScreen = "display.screen", displayFullscreenHide = "display.fullscreenHide"
    case dashboardOpen = "dashboard.open", dashDate = "dash.date", dashOutput = "dash.output"
    case islandIdle = "island.idle", islandShape = "island.shape", islandClock = "island.clock"
    // 화면 표시(OSD)와 이모지
    case osdVolume = "osd.volume", osdBrightness = "osd.brightness", osdInput = "osd.input", osdFocus = "osd.focus"
    case featureEmoji = "feature.emoji", emojiFirstTab = "emoji.firstTab"
    // 앱이 기억하는 상태(설정 화면에는 없음)
    case audioHeard = "audio.heard"
    case appLastVersion = "app.lastVersion"
    case clearedBefore = "clearedBefore"
    case dismissedNotifications = "dismissedNotifications"
    case menuBarHeights = "menuBarHeights"
    /// 알림이 온 그 밖의 앱(번들 ID). 설정의 앱 목록에 보인다.
    case notiSeenApps = "noti.seenApps"

    /// 앱별 알림 설정의 키. app은 AppSettings.appKey가 주는 "kakao", "discord", "other"(그 밖의 앱), field는 on, sender, message, scope, photo.
    static func app(_ app: String, _ field: String) -> SettingKey? { SettingKey(rawValue: "\(app).\(field)") }
}
