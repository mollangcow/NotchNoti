// NotchActions.swift: 노치 화면에서 생기는 동작(NotchViewAction)과 노치가 앱에 알리는 일(NotchEvent).
//
// 기능을 더할 때:
//   - 노치 화면(인라인, 대시보드, 이모지 패널)의 새 버튼은 NotchViewAction에 한 줄을 넣고 NotchController.handle(_:)에서 처리한다.
//   - 음악 앱, 디스코드, 설정 창처럼 노치 밖에 맡길 일은 NotchEvent에 한 줄을 넣고 AppDelegate.handle(_:)에서 처리한다.
//   - 여러 화면에 함께 적용할 일(통화 표시 숨김 등)은 NotchHub.route(_:)가 먼저 받아 처리한다.

import Foundation

/// 노치 화면(NotchView, 대시보드)에서 생기는 동작. NotchController.handle(_:)이 받는다.
enum NotchViewAction {
    /// 인라인 표시를 눌렀을 때(알림이면 그 앱을 연다)
    case tapInline
    /// 알림 미리보기의 ×(미리보기만 닫고 알림 센터에는 남긴다)
    case closePreview
    /// 검은 모양의 크기가 바뀌었을 때(마우스를 받는 범위를 맞춘다)
    case shapeSize(CGSize)
    case music(MusicAction)
    case openItem(NotiItem)
    case clearAll
    case dismissItem(NotiItem)
    /// 알림 묶음 하나만 지우기, 펼치고 접기(앱 번들 ID 소문자)
    case clearGroup(String)
    case toggleGroup(String)
    case emoji(String)
    case voice(VoiceAction)
    /// 통화 카드의 눈 버튼(노치와 아일랜드의 통화 표시 숨기기, 다시 보이기)
    case toggleVoiceHidden
    /// 제어 센터의 타이머 버튼(시간 고르기 메뉴)과 스톱워치 버튼(바로 시작, 도는 중이면 메뉴)
    case timerMenu, stopwatchButton
    /// 제어 센터의 계산기 버튼(알림 센터를 닫고 화면의 숫자로 계산)
    case calculatorButton
    /// 제어 센터의 스크롤 캡처 버튼
    case captureButton
    /// 제어 센터의 클립보드 버튼과 클립보드 패널 동작
    case clipboardButton
    case clipboard(ClipboardAction)
    /// 제어 센터 더보기(⊞) 펼치고 접기
    case toggleControlCenter
    /// 타이머 카드와 끝남 카드의 버튼
    case timer(TimerAction)
    /// 음악 카드의 소리 출력 기기 버튼(기기 고르기 메뉴)
    case outputMenu
}

/// 노치가 앱에 알리는 일. 각 노치(NotchController)가 보내고 NotchHub가 모아 AppDelegate.handle(_:)로 넘긴다.
enum NotchEvent {
    /// 재생 조작(MediaRemote 명령 번호: 0 재생, 1 일시정지, 2 재생/일시정지, 4 다음 곡, 5 이전 곡)
    case musicCommand(Int)
    case musicSeek(Double)
    case musicMode(MusicModeAction)
    /// 음악 표시 닫기(음악 카드의 ×). 음악 기능이 그 앱의 재생을 숨긴다(MusicHide).
    case musicClose
    case voice(VoiceAction)
    case timer(TimerAction)
    /// 화면 계산기 열기(띄울 화면과 카드 자리)
    case calculator(CalcPlace)
    /// 스크롤 캡처 열기(계산기와 같은 자리에 카드가 뜬다)
    case capture(CalcPlace)
    case clipboard(ClipboardAction)
    /// 통화 표시 숨김(허브가 모든 화면에 적용하고 앱으로는 보내지 않는다)
    case voiceHidden(Bool)
    case openSettings
    /// 알림 미리보기 닫기(허브가 같은 알림이 뜬 모든 화면에서 닫는다)
    case previewClosed
    /// 대시보드가 열려 있는지(허브는 어느 화면에서든 열려 있는지로 모아 보낸다)
    case dashboard(Bool)
    /// 이모지 패널이 열려 있는지(허브는 어느 화면에서든 열려 있는지로 모아 보낸다). fn 키 감시가 Esc를 받을지 정한다.
    case emojiOpen(Bool)
    /// 파형이 보이는지(허브는 어느 화면에서든 보이는지로 모아 보낸다)
    case waveformVisible(Bool)
    /// 통화 파형이 보이는지(허브는 어느 화면에서든 보이는지로 모아 보낸다). 안 보이면 통화 기능이 소리 받기를 끈다.
    case voiceWaveVisible(Bool)
}
