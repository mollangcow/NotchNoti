// NotchModel.swift: 노치 모양(NotchShape), 인라인 종류, 움직임 곡선, 노치 상태(NotchModel).

import Cocoa
import SwiftUI
import Combine
import CoreAudio

// MARK: - 모양

/// 실제 노치처럼 위아래 모서리가 모두 둥근 모양. 모서리는 Apple식 부드러운 모서리(continuous)다.
/// 위쪽은 화면 윗변에서 바깥으로 오목하게 휘어 들어오는 곡선(반지름 top)이고, 아래쪽은 볼록한 모서리(반지름 bottom)다.
/// 위쪽 곡선이 몸통 양옆으로 earWidth(top)만큼 튀어나오므로, 그리는 영역은 몸통 폭 + 2 × earWidth(top)이다.
/// top이 0이면 몸통만 그린다(내용을 자르는 클립 모양으로 쓴다).
struct NotchShape: Shape {
    var top: CGFloat
    var bottom: CGFloat
    /// 양쪽 옆선을 안쪽으로 살짝 파내는 홈(><)의 세로 위치(위에서부터 pt)와 깊이. 깊이 0이면 홈이 없다.
    /// 대시보드에서 음악 플레이어와 알림 목록 사이를 구분하는 데 쓴다.
    var pinchY: CGFloat = 0
    var pinchDepth: CGFloat = 0
    /// 두 번째 홈의 세로 위치(0이면 없음). 대시보드에 음악 플레이어와 디스코드 통화 카드가 함께 있을 때 쓴다.
    var pinchY2: CGFloat = 0
    /// 아일랜드 체계: 네 모서리가 모두 반지름 bottom으로 둥근 모양(귀 없음). 알약(반지름이 높이 절반)일 때는 Apple 연속 곡률
    /// 캡슐로, 반지름이 높이 절반보다 작은 대시보드는 부드러운 모서리로 그리고, 그 사이(펼치는 중)는 원호에서 섞어서 이어지게 한다.
    var island = false
    /// 홈의 세로 길이 절반(pt)
    static let pinchHalf: CGFloat = 9

    /// 부드러운 모서리 정도. 원호(1.0)와 Apple식 모서리(1.528)의 딱 중간으로, 효과를 절반만 준다.
    /// 곡선이 반지름의 1.264배 앞에서 휘기 시작한다.
    static let smoothing: CGFloat = 1.264
    /// 제어점을 꼭짓점 쪽으로 당기는 비율. smoothing과 짝을 맞춰 모서리 가운데가 같은 반지름의 원호와 같은 자리에 오게 한다
    /// (원호 0.552, Apple식 0.822, 절반 0.715).
    static let pull: CGFloat = 0.715
    static func earWidth(_ top: CGFloat) -> CGFloat { top * smoothing }

    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<AnimatablePair<CGFloat, CGFloat>, CGFloat>> {
        get { AnimatablePair(AnimatablePair(top, bottom), AnimatablePair(AnimatablePair(pinchY, pinchY2), pinchDepth)) }
        set {
            top = newValue.first.first; bottom = newValue.first.second
            pinchY = newValue.second.first.first; pinchY2 = newValue.second.first.second; pinchDepth = newValue.second.second
        }
    }

    func path(in r: CGRect) -> Path {
        if island { return islandPath(in: r) }
        let k = Self.pull
        // e: 위쪽 오목 곡선이 차지하는 가로·세로 길이, d: 아래 모서리 곡선이 차지하는 길이
        let e = max(0, min(Self.earWidth(top), r.height / 2, r.width / 4))
        let d = max(0, min(bottom * Self.smoothing, r.height - e, (r.width - 2 * e) / 2))
        func corner(_ p: inout Path, from a: CGPoint, via c: CGPoint, to z: CGPoint) {
            p.addCurve(to: z,
                       control1: CGPoint(x: a.x + (c.x - a.x) * k, y: a.y + (c.y - a.y) * k),
                       control2: CGPoint(x: z.x + (c.x - z.x) * k, y: z.y + (c.y - z.y) * k))
        }
        let l = r.minX + e, rr = r.maxX - e
        // 홈: 모양이 아직 홈 자리까지 내려오지 않았으면(펼쳐지는 중) 깊이를 줄여 자연스럽게 나타나게 한다
        let hh = Self.pinchHalf
        /// 홈 하나(세로 위치 py와, 모양이 그 자리까지 내려온 정도에 따른 깊이)
        let pinches: [(py: CGFloat, depth: CGFloat)] = [pinchY, pinchY2].filter { $0 > 0 }.sorted().map { y in
            let py = r.minY + y
            let room = min(py - hh - (r.minY + e), (r.maxY - d) - (py + hh))
            // 여유(room)가 4pt만 있어도 제 깊이로 판다. 예전(20pt)엔 다 펼친 뒤에도 아래 모서리와 가까운 홈
            // (알림이 없을 때 통화 카드 아래 등)이 얕고 넓게 그려져 다른 홈과 크기가 달라 보였다(2026-12-07).
            return (py, pinchDepth * max(0, min(1, room / 4)))
        }.filter { $0.depth > 0.01 }
        /// 옆선(x)에서 안쪽(dir: 왼쪽 +1, 오른쪽 -1)으로 파낸 홈. down이면 위→아래로 그린다.
        /// 어깨는 옆선과 부드럽게 이어지고, 끝(안쪽)도 둥글게 굴린 V(><) 모양이다.
        func pinch(_ p: inout Path, x: CGFloat, dir: CGFloat, down: Bool, py: CGFloat, depth: CGFloat) {
            let s: CGFloat = down ? 1 : -1
            let start = py - s * hh, end = py + s * hh
            let tip = CGPoint(x: x + dir * depth, y: py)
            p.addLine(to: CGPoint(x: x, y: start))
            // 끝(안쪽)의 둥글기: 끝에서 세로로 hh·0.5만큼 곧게 지나가게 해 둥글게 만든다
            p.addCurve(to: tip, control1: CGPoint(x: x, y: start + s * hh * 0.5),
                       control2: CGPoint(x: tip.x, y: py - s * hh * 0.5))
            p.addCurve(to: CGPoint(x: x, y: end), control1: CGPoint(x: tip.x, y: py + s * hh * 0.5),
                       control2: CGPoint(x: x, y: end - s * hh * 0.5))
        }
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        corner(&p, from: CGPoint(x: r.minX, y: r.minY), via: CGPoint(x: l, y: r.minY), to: CGPoint(x: l, y: r.minY + e))
        for h in pinches { pinch(&p, x: l, dir: 1, down: true, py: h.py, depth: h.depth) }
        p.addLine(to: CGPoint(x: l, y: r.maxY - d))
        corner(&p, from: CGPoint(x: l, y: r.maxY - d), via: CGPoint(x: l, y: r.maxY), to: CGPoint(x: l + d, y: r.maxY))
        p.addLine(to: CGPoint(x: rr - d, y: r.maxY))
        corner(&p, from: CGPoint(x: rr - d, y: r.maxY), via: CGPoint(x: rr, y: r.maxY), to: CGPoint(x: rr, y: r.maxY - d))
        for h in pinches.reversed() { pinch(&p, x: rr, dir: -1, down: false, py: h.py, depth: h.depth) }
        p.addLine(to: CGPoint(x: rr, y: r.minY + e))
        corner(&p, from: CGPoint(x: rr, y: r.minY + e), via: CGPoint(x: rr, y: r.minY), to: CGPoint(x: r.maxX, y: r.minY))
        p.closeSubpath()
        return p
    }

    /// 아일랜드: 네 모서리가 같은 부드러운 모서리. 반지름이 높이의 절반이면 알약이 된다.
    /// 대시보드에서는 노치처럼 묶음 사이 양쪽 옆선에 홈(><)을 판다(2026-12-07 사용자 요청).
    private func islandPath(in r: CGRect) -> Path {
        // 알약(반지름이 높이 절반): Apple 연속 곡률 캡슐(2026-12-17 상우님). 펼치는 중(반지름이 높이 절반보다
        // 작아짐)부터는 아래 식으로 대시보드 모서리까지 이어 간다. 이 크기에서 두 곡선의 차이는 끝 한 줄에서 1픽셀 안쪽이다.
        if bottom * 2 >= r.height - 0.5 {
            return Path(roundedRect: r, cornerRadius: min(bottom, r.height / 2, r.width / 2), style: .continuous)
        }
        // 곡선이 반지름의 smoothing배 앞에서 휘기 시작하므로, 알약(반지름 = 높이 절반)에서도 넘치지 않게 줄인다
        let smoothD = max(0, min(bottom * Self.smoothing, r.height / 2, r.width / 2))
        // 반지름이 높이 절반에 가까울수록(알약) 원호(제어점 0.5523)와 반지름 그대로의 길이로 바꾼다
        let t: CGFloat = max(0, min(1, (bottom * 2 / max(r.height, 1) - 0.8) / 0.2))
        let k = Self.pull + (0.5523 - Self.pull) * t
        let d = smoothD + (max(0, min(bottom, r.height / 2, r.width / 2)) - smoothD) * t
        func corner(_ p: inout Path, from a: CGPoint, via c: CGPoint, to z: CGPoint) {
            p.addCurve(to: z,
                       control1: CGPoint(x: a.x + (c.x - a.x) * k, y: a.y + (c.y - a.y) * k),
                       control2: CGPoint(x: z.x + (c.x - z.x) * k, y: z.y + (c.y - z.y) * k))
        }
        // 홈: 노치와 같은 모양. 모양이 아직 그 자리까지 내려오지 않았으면(펼쳐지는 중) 깊이를 줄여 자연스럽게 나타나게 한다
        let hh = Self.pinchHalf
        let pinches: [(py: CGFloat, depth: CGFloat)] = [pinchY, pinchY2].filter { $0 > 0 }.sorted().map { y in
            let py = r.minY + y
            let room = min(py - hh - (r.minY + d), (r.maxY - d) - (py + hh))
            // 여유(room)가 4pt만 있어도 제 깊이로 판다. 예전(20pt)엔 다 펼친 뒤에도 아래 모서리와 가까운 홈
            // (알림이 없을 때 통화 카드 아래 등)이 얕고 넓게 그려져 다른 홈과 크기가 달라 보였다(2026-12-07).
            return (py, pinchDepth * max(0, min(1, room / 4)))
        }.filter { $0.depth > 0.01 }
        func pinch(_ p: inout Path, x: CGFloat, dir: CGFloat, down: Bool, py: CGFloat, depth: CGFloat) {
            let s: CGFloat = down ? 1 : -1
            let start = py - s * hh, end = py + s * hh
            let tip = CGPoint(x: x + dir * depth, y: py)
            p.addLine(to: CGPoint(x: x, y: start))
            p.addCurve(to: tip, control1: CGPoint(x: x, y: start + s * hh * 0.5),
                       control2: CGPoint(x: tip.x, y: py - s * hh * 0.5))
            p.addCurve(to: CGPoint(x: x, y: end), control1: CGPoint(x: tip.x, y: py + s * hh * 0.5),
                       control2: CGPoint(x: x, y: end - s * hh * 0.5))
        }
        var p = Path()
        p.move(to: CGPoint(x: r.minX + d, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - d, y: r.minY))
        corner(&p, from: CGPoint(x: r.maxX - d, y: r.minY), via: CGPoint(x: r.maxX, y: r.minY), to: CGPoint(x: r.maxX, y: r.minY + d))
        for h in pinches { pinch(&p, x: r.maxX, dir: -1, down: true, py: h.py, depth: h.depth) }   // 오른쪽 옆선(위→아래)
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - d))
        corner(&p, from: CGPoint(x: r.maxX, y: r.maxY - d), via: CGPoint(x: r.maxX, y: r.maxY), to: CGPoint(x: r.maxX - d, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX + d, y: r.maxY))
        corner(&p, from: CGPoint(x: r.minX + d, y: r.maxY), via: CGPoint(x: r.minX, y: r.maxY), to: CGPoint(x: r.minX, y: r.maxY - d))
        for h in pinches.reversed() { pinch(&p, x: r.minX, dir: 1, down: false, py: h.py, depth: h.depth) }   // 왼쪽 옆선(아래→위)
        p.addLine(to: CGPoint(x: r.minX, y: r.minY + d))
        corner(&p, from: CGPoint(x: r.minX, y: r.minY + d), via: CGPoint(x: r.minX, y: r.minY), to: CGPoint(x: r.minX + d, y: r.minY))
        p.closeSubpath()
        return p
    }
}

// MARK: - 상태

/// 노치 높이 한 줄(인라인)에 무엇을 보이는지. 우선순위는 HUD > 알림 > 음악.
/// trackInfo: 곡이 바뀐 직후 잠깐(3초) 좌우로 넓어져 왼쪽에 노래 제목, 오른쪽에 가수를 보이는 음악 표시
/// voice: 디스코드 보이스 채널에 연결된 동안 마이크·헤드셋 상태
/// musicVoice: 음악과 디스코드 보이스가 함께 있을 때(왼쪽 커버와 파형, 오른쪽 마이크와 헤드셋)
/// 웹 재생의 미리보기에서 가릴 것: 이름(제목), 앨범 커버(커버 대신 브라우저 아이콘)
struct WebPreviewMask: Equatable {
    var hideTitle = false
    var hideArt = false
}

enum InlineKind: Equatable { case none, music, trackInfo, notification, hud, voice, musicVoice }

/// 인라인 파형 모양: 기본은 Siri풍 물결, --wave-style bars면 막대 다섯 개
/// 설정(음악 탭)에서 고른 모양. 개발용 --wave-style이 있으면 그것이 우선한다.
/// 기본은 막대(2026-12-07 사용자 요청)
var waveStyle: String { LaunchOptions.waveStyle.first ?? AppSettings.string(.musicWave, "bars") }

/// 진단용: --slow <배수>를 주면 모든 애니메이션을 그 배수만큼 느리게 한다(중간 장면 확인용).
let animScale = Double(LaunchOptions.slow.first ?? "") ?? 1
func easeOutAnim(_ duration: Double) -> Animation { .easeOut(duration: duration * animScale) }
/// HUD와 이어서 바뀌는 인라인 내용에 쓰는 감속 곡선: 첫 프레임부터 움직여 바로 반응하되, 초반에 툭 튀지 않게
/// 너무 가파르지 않은 곡선(0.3초)을 쓴다.
var quickAnim: Animation { .timingCurve(0.25, 0.6, 0.3, 1, duration: 0.3 * animScale) }

/// 알림 그룹 접기·펴기 곡선(부드러운 감속)
let groupAnim = Animation.timingCurve(0.25, 0.1, 0.25, 1, duration: 0.38 * animScale)

/// 대시보드 펼치기·닫기 곡선: ease-out(easeOutQuint). 첫 프레임부터 빠르게 움직이고 끝에서 천천히 멈춘다.
var dashAnim: Animation { .timingCurve(0.22, 1, 0.36, 1, duration: 0.42 * animScale) }
/// 대시보드 내용(날짜, 음악 플레이어, 알림 목록)이 나타나는 곡선. 패널이 ease-out이라 0.1초쯤이면 이미 대부분
/// 커져 있으므로, 내용은 0.08초부터 0.2초 동안 나타나 패널을 바짝 따라가게 한다.
var dashContentIn: Animation { .easeOut(duration: 0.2 * animScale).delay(0.08 * animScale) }

/// 열린 대시보드에서 음악 카드가 생기거나 없어질 때 판과 목록이 움직이는 곡선: 카드가 먼저 흐려진 뒤(cardFadeOut) 빈자리가
/// 부드럽게 접히게, 천천히 시작해 천천히 멈춘다(easeOutQuint로는 목록이 순식간에 올라와 사라지는 커버와 겹쳤다, 2026-12-22)
var cardAnim: Animation { .timingCurve(0.3, 0, 0.2, 1, duration: 0.36 * animScale) }
/// 음악 카드와 커버가 사라지는 시간(초)과 곡선. 이 시간이 지난 뒤 빈자리가 접힌다.
let cardFadeSeconds = 0.12
var cardFadeOut: Animation { easeOutAnim(cardFadeSeconds) }

/// 빈 노치에서 인라인(음악·알림)이 펼쳐지고 접히는 곡선: 대시보드와 같은 ease-out(easeOutQuint)
var inlineAnim: Animation { .timingCurve(0.22, 1, 0.36, 1, duration: 0.36 * animScale) }

final class NotchModel: ObservableObject {
    @Published var notch = CGSize(width: 200, height: 32) { didSet { restyle() } }
    @Published var hasNotch = false { didSet { restyle() } }
    /// 인라인 치수(DesignSystem.swift의 InlineMetrics). 그릴 때마다 여러 번 읽으므로 화면 모양, 높이, 알약 모양 설정이
    /// 바뀔 때만 다시 만든다(설정이 바뀌면 NotchController.refitInline이 부른다).
    private(set) var metrics = InlineMetrics.island(height: 32)
    func restyle() { metrics = hasNotch ? .notch(height: notch.height) : .island(height: notch.height) }
    /// 디자인 체계: 실제 노치가 있으면 노치, 없으면 아일랜드(DesignSystem.swift)
    var form: NotchForm { hasNotch ? .notch : .island }
    var style: FormStyle { hasNotch ? .notch : .island(height: notch.height, topGap: islandTopGap) }
    /// 아일랜드: 메뉴 막대 안 위 여백(Island.topGap, 화면 픽셀에 맞춘 값)
    @Published var islandTopGap: CGFloat = 3
    /// 이 화면의 메뉴 막대가 활성인지(여러 화면일 때 NotchHub가 정한다). 비활성이면 아일랜드 알약을 흐리게 한다.
    @Published var menuBarActive = true
    /// 바탕(검정)의 불투명도: 아일랜드 알약은 70%, 펼친 대시보드와 이모지 패널, 노치는 불투명
    var shapeFillOpacity: Double { form == .island && !dashboard && !emojiMode ? Island.fillOpacity : 1 }
    /// 알약 전체(바탕과 내용)의 불투명도: 메뉴 막대가 비활성인 화면에서 흐리게(펼쳤거나 마우스를 올렸으면 그대로)
    var shapeGroupOpacity: Double {
        form == .island && !menuBarActive && !dashboard && !emojiMode && !hovering ? Island.inactiveOpacity : 1
    }
    /// 인라인 표시에서 노치 양옆으로 똑같이 늘어나는 폭(pt)
    @Published var wing: CGFloat = 0
    @Published var inline: InlineKind = .none
    /// 인라인 내용이 바뀔 때마다 1씩 늘어난다. 이 번호로 이전 내용은 위로, 새 내용은 아래에서 바꿔 끼운다.
    @Published var seq = 0

    // 알림
    @Published var item: NotiItem?
    /// 인라인 왼쪽에 보일 보낸 사람(설정에 따라 그대로나 숨김, 카카오톡은 최대 7글자)
    @Published var displayTitle = ""
    /// 인라인 오른쪽에 보일 본문(디스코드는 "새로운 메시지"/"새로운 이모티콘")
    @Published var displayBody = ""

    // HUD, 음악
    @Published var hud = HUDState(kind: .volume, level: 0)
    /// 마지막 입력 소스 글자("한", "A"). 볼륨·밝기 HUD가 hud를 덮어써도 남아, 다음 전환이 이전 글자 자리에서 출발한다.
    @Published var inputGlyph = ""
    /// 입력 소스 칸(켜 둔 입력 소스의 글자들). 비어 있으면 칸 대신 지금 글자와 이름(inputName)을 보인다.
    @Published var inputOptions = ["한", "A"]   // 번역 안 함: 입력 소스 글자
    @Published var inputName = ""
    /// 마지막 볼륨 상태와 마지막 밝기 상태. 둘은 따로 그리는 별개의 표시라 값도 따로 둔다
    /// (하나를 같이 쓰면 볼륨에서 밝기로 바뀔 때 같은 막대가 볼륨 값에서 밝기 값으로 움직여 같은 막대처럼 보였다).
    @Published var volumeHUD = HUDState(kind: .volume, level: 0)
    @Published var brightnessHUD = HUDState(kind: .brightness, level: 0)
    /// 마지막 집중 모드(방해금지) 표시 상태
    @Published var focusHUD = HUDState(kind: .focus, level: 0, symbol: "moon.fill")
    /// 대시보드 자리에 이모지 패널을 보이는 중인지(fn 키로 연다)
    @Published var emojiMode = false
    /// 이모지 패널에서 마우스를 올린 이모지의 한국어 이름(위쪽 줄에 보인다)
    @Published var emojiHover = ""
    /// 이모지 검색어
    @Published var emojiQuery = ""
    /// 디스코드 보이스 채널 상태(연결, 마이크 음소거, 헤드셋 음소거)
    @Published var voice = VoiceState()
    /// 대시보드 통화 카드의 눈 버튼으로 노치와 아일랜드의 통화 표시를 숨겼는지(통화 카드는 그대로 보인다).
    /// 보이스 채널 연결이 끊기면 풀린다(NotchHub.updateVoice).
    @Published var voiceHidden = false
    /// 숨긴 동안 마이크나 헤드셋이 바뀌어 잠깐 보이는 중인지(NotchController.updateVoice)
    @Published var voicePeek = false
    /// 노치와 아일랜드에 통화 표시(마이크와 헤드셋)를 보일지
    var voiceShown: Bool { voice.connected && (!voiceHidden || voicePeek) }

    func levelState(_ kind: HUDKind) -> HUDState { kind == .brightness ? brightnessHUD : volumeHUD }
    func setLevelState(_ state: HUDState) {
        if state.kind == .brightness { brightnessHUD = state } else { volumeHUD = state }
    }
    @Published var music = MusicState()
    /// 지금 음악 앱의 셔플, 반복 상태(대시보드가 열려 있는 동안만 읽는다. 모르면 버튼을 숨긴다)
    @Published var modes = PlaybackModes()
    /// 웹 재생을 미리보기(인라인)에서 가리는 것(설정 → 지금 재생 중 → 웹). 대시보드 음악 카드는 그대로 보인다.
    @Published var webMask = WebPreviewMask()
    var inlineTitleHidden: Bool { webMask.hideTitle && music.isWeb }
    var inlineArtHidden: Bool { webMask.hideArt && music.isWeb }
    /// 앨범 커버의 대표 색조(파형 막대와 재생 막대 색). 커버가 없거나 무채색이면 흰색.
    @Published var musicTint: Color = .white
    /// 일시정지 중(음악 카드의 커버를 조금 줄이고 흐리게). 웹의 순간 멈춤과 곡이 바뀌는 순간은 조금 기다렸다 바뀐다(updateMusic).
    @Published var coverPaused = false
    /// 곡이 바뀔 때 커버를 미는 방향: 1 위로(다음 곡, 저절로 넘어갈 때), -1 아래로(이전 곡 버튼)
    @Published var coverDirection: CGFloat = 1
    /// 열린 대시보드에서 음악 카드가 없어지기 직전: 카드와 커버를 먼저 함께 흐린 다음 빈자리를 접는다(updateMusic)
    @Published var cardLeaving = false

    // 마우스 오버 대시보드
    @Published var dashboard = false
    /// 마우스가 모양 위에 있는지. 올리면 모양이 움찔하며 조금 커지고(hoverScale), 아일랜드 숨김일 때도 알약이 뜬다(2026-12-07 상우님)
    @Published var hovering = false
    /// 마우스를 올렸을 때 모양 크기 배율: 빠르게 1.06까지 커졌다가 1.03에 머문다. 펼친 알림 센터에는 쓰지 않는다.
    @Published var hoverScale: CGFloat = 1
    /// 이 화면이 전체 화면 앱으로 덮여 있는지(설정 "전체 화면에서 숨기기"가 켜져 있을 때만). 그동안 빈 모양과 음악, 통화 표시는
    /// 숨기고 알림과 OSD(볼륨, 밝기, 입력 소스, 집중 모드)만 띄운다(2026-12-07 상우님 요청).
    @Published var fullscreen = false
    @Published var notifications: [NotiItem] = []
    /// 알림 센터에서 펼친 묶음(앱 번들 ID 소문자). 알림 센터를 열 때 비워서 늘 모두 접힌 채 시작한다.
    /// (--demo-expand: 데모 확인용으로 카카오톡 묶음을 펼친 채 시작)
    @Published var expandedGroups: Set<String> = []
    static let initialExpandedGroups: Set<String> = LaunchOptions.demoExpand ? ["com.kakao.kakaotalkmac"] : []

    let maxWing: CGFloat = 200

    // MARK: 인라인 치수(값은 DesignSystem.swift의 InlineMetrics에서 노치와 아일랜드를 나란히 정한다)
    var musicInnerGap: CGFloat { metrics.innerGap }
    var coverWaveGap: CGFloat { metrics.coverWaveGap }
    var inlineArtSize: CGFloat { metrics.artSize }
    var inlineTop: CGFloat { metrics.top }
    var inlineArtMargin: CGFloat { metrics.artMargin }
    var inlineTextSize: CGFloat { metrics.textSize }
    var inlineIconSize: CGFloat { metrics.iconSize }
    var inlineRadius: CGFloat { metrics.radius }
    var inlineArtCorner: CGFloat { metrics.artCorner }
    /// 인라인 양 끝 칸(커버, 파형, 알림 아이콘, 디스코드 아이콘, 마이크·헤드셋)의 크기, 끝에서의 여백, 더 내리는 양
    var inlineSlotSize: CGFloat { metrics.slotSize }
    var inlineSlotInset: CGFloat { metrics.slotInset }
    var inlineSlotTop: CGFloat { metrics.slotTop }
    var voiceRightBlock: CGFloat { metrics.voiceRightBlock }
    var levelBarTrailing: CGFloat { metrics.levelBarTrailing }
    var centerTitleLimit: CGFloat { metrics.centerTitleLimit }
    /// 곡 정보 글자 자리: 왼쪽 끝에서 제목까지(커버 다음), 오른쪽 끝에서 가수까지(파형, 통화 중 노치는 마이크·헤드셋 다음).
    /// 폭 계산(measureTrack)과 배치(trackRooms)가 같이 쓴다.
    var trackTextLeading: CGFloat { inlineSlotInset + inlineSlotSize + InlineMetrics.trackTextGap }
    var trackTextTrailing: CGFloat {
        (voiceLayout ? voiceRightBlock : inlineSlotInset + inlineSlotSize) + InlineMetrics.trackTextGap
    }

    /// 인라인 음악의 양쪽 칸 폭: 바깥 여백 + 커버(파형) + 노치 쪽 간격
    var musicWing: CGFloat { inlineArtMargin + inlineArtSize + musicInnerGap }
    /// 음악과 디스코드를 함께 보일 때 양쪽 칸 폭: 왼쪽(여백 + 커버 + 간격 + 파형 + 노치 쪽 간격)과
    /// 오른쪽(노치 쪽 간격 + 마이크 + 헤드셋 + 여백) 중 긴 쪽
    var musicVoiceWing: CGFloat {
        max(inlineArtMargin + inlineArtSize * 2 + coverWaveGap + musicInnerGap,
            musicInnerGap + inlineArtSize * 2 + inlineArtMargin)
    }
    /// 한/A 세그먼트 한 칸 폭과 두 칸이 들어가는 폭(바깥 여백 + 두 칸 + 노치 쪽 간격, 디스코드 통화도 같은 폭을 쓴다)
    var inputSegment: CGFloat { inlineArtSize }
    var inputWing: CGFloat { inlineArtMargin + inputSegment * 2 + musicInnerGap }
    /// 입력 소스 글자와 이름의 글꼴(칸 높이에 맞춘 크기, 28pt 칸이면 13pt)
    var inputFont: NSFont { .systemFont(ofSize: max(9, inlineArtSize * 0.46), weight: .semibold) }
    /// 입력 소스 표시 오른쪽 묶음의 폭: 칸 수만큼, 또는 지금 글자 원과 이름
    var inputBlock: CGFloat {
        if inputOptions.isEmpty {
            return inlineArtSize + inlineArtSize * 0.2 + min(textWidth(inputName, inputFont), InlineMetrics.inputNameMax) + inlineArtSize * 0.3
        }
        return inputSegment * CGFloat(inputOptions.count)
    }
    /// 입력 소스 표시의 칸 폭(바깥 여백 + 오른쪽 묶음 + 노치 쪽 간격)
    var inputHUDWing: CGFloat { inlineArtMargin + inputBlock + musicInnerGap }
    /// 대시보드 음악 플레이어의 앨범 커버 크기와 대시보드 안쪽 여백
    let cardArtSize: CGFloat = 116
    var cardArtCorner: CGFloat { style.cardArtCorner }
    let dashPadH: CGFloat = 18
    let dashPadTop: CGFloat = 8
    /// 대시보드 디스코드 통화 카드 높이(옆선 홈 위치 계산에 쓴다)
    let voiceCardHeight: CGFloat = 60
    /// 대시보드 묶음(음악 플레이어, 통화 카드, 알림 목록) 사이 간격
    var dashSectionGap: CGFloat { style.sectionGap }
    /// 음악 플레이어 카드의 안쪽 여백(아일랜드만 카드로 감싼다)
    var musicCardInset: CGFloat { style.musicCardInset }
    /// 아일랜드 인라인의 원형 아이콘 지름과, 알약 끝 반원과 동심원이 되게 하는 바깥(위·아래·옆) 여백
    var islandIcon: CGFloat { Island.iconSize(height: notch.height) }
    var islandIconInset: CGFloat { (notch.height - islandIcon) / 2 }
    /// 아일랜드 알약 양 끝(좌우)의 아이콘 여백: 위아래 여백보다 조금 더 띄운다(Island.sideExtra)
    var islandSideInset: CGFloat { islandIconInset + Island.sideExtra }
    /// 대시보드 위쪽 줄을 알약(노치) 높이보다 더 높이는 만큼(아일랜드만)
    var dashHeaderExtra: CGFloat { hasNotch ? 0 : Island.dashHeaderExtra }
    /// 알림 센터 위쪽 줄 항목의 좌우 여백(노치는 카드와 같은 선, 아일랜드는 큰 모서리를 피해 더 안쪽)
    var dashHeaderInset: CGFloat { hasNotch ? dashPadH : Island.dashHeaderInset }
    /// 노치가 없는 화면은 가운데(카메라 자리)가 비어 있어, 계속 떠 있는 인라인(음악, 디스코드 통화)의 가운데에
    /// 음악 제목을 보인다
    var showsCenterInfo: Bool { !hasNotch }
    /// 음악과 디스코드 통화를 함께 보이는 배치(왼쪽 커버와 파형, 오른쪽 마이크와 헤드셋)인지.
    /// 통화 중에 곡이 바뀌어 곡 정보를 보일 때도 이 배치를 그대로 두어, 파형이 반대편으로 건너가지 않게 한다.
    /// 아일랜드는 음악과 통화를 한 캡슐에 넣지 않고 사이드 캡슐로 나누므로(sideCapsuleShown) 이 배치를 쓰지 않는다.
    var voiceLayout: Bool { hasNotch && (inline == .musicVoice || (inline == .trackInfo && voiceShown)) }
    /// 아일랜드: 음악과 디스코드 통화가 함께일 때 오른쪽에 마이크·헤드셋 사이드 캡슐을 띄우는지.
    /// 가운데 캡슐은 음악(곡이 바뀌면 곡 정보)만 보인다. 대시보드가 열리면 통화 카드가 있으므로 숨긴다.
    var sideCapsuleShown: Bool {
        !hasNotch && !dashboard && voiceShown && (inline == .musicVoice || inline == .trackInfo)
    }
    var sideCapsuleWidth: CGFloat { Island.sideWidth(height: notch.height) }
    /// 소리 출력 기기 목록과 지금 macOS 기본 출력 기기(AudioOutput)
    @Published var outputs: [AudioOutputDevice] = []
    @Published var outputID: AudioObjectID = 0
    var currentOutput: AudioOutputDevice? { outputs.first { $0.id == outputID } }
    /// 대시보드를 빈 상태(인라인 없음)에서 열었는지. 아일랜드 빈 알약의 날짜가 대시보드 왼쪽 위 날짜로 이어서
    /// 움직이는 것은 이때뿐이다(음악 등이 떠 있다가 열면 알약에 날짜가 없었으므로 대시보드 날짜가 그냥 나타난다).
    @Published var dashFromIdle = false
    /// 아일랜드 빈 알약의 날짜를 대시보드 날짜로 이어서 쓰는 중인지(이때는 따로 그리는 대시보드 날짜를 숨긴다)
    var islandDateLinked: Bool { !hasNotch && islandIdle == .date && dashFromIdle && showsDashDate }
    /// 알림 센터 위쪽 줄의 날짜와 소리 출력 기기를 보이는지(설정)
    var showsDashDate: Bool { AppSettings.isOn(.dashDate) }
    var showsDashOutput: Bool { AppSettings.isOn(.dashOutput) }
    /// 아일랜드가 비어 있을 때 보일 것(설정)과 그 폭. 날짜·시간이면 가장 긴 글자가 들어가는 폭으로 고정한다.
    var islandIdle: Island.IdleInfo { hasNotch ? .empty : Island.IdleInfo.current }
    /// 검은 모양의 폭. 대시보드가 열려 있으면 늘 대시보드 폭이다(그동안 인라인 줄은 숨기므로, 넓은 알림 인라인이 와도
    /// 대시보드가 따라 넓어지지 않게 한다). 인라인이면 노치 + 양쪽 칸, 비어 있으면 빈 모양 폭.
    var shapeWidth: CGFloat {
        if dashboard { return dashboardWidth }
        return inline != .none ? inlineWidth : idleWidth
    }

    // MARK: 메뉴 막대 아이콘을 피하는 자리(MenuBarRoom.swift)

    /// 아일랜드가 쓸 수 있는 자리. nil이면 제한 없음(실제 노치, 아직 못 읽음).
    @Published var barRoom: BarRoom?
    /// 인라인의 전체 폭: 노치 + 양쪽 칸. 아일랜드는 메뉴 막대에 남은 자리까지 줄인다.
    var inlineWidth: CGFloat { inlinePlace.width }
    /// 모양을 화면 가운데에서 옮기는 양(왼쪽이 −). 펼친 알림 센터는 늘 가운데에 둔다.
    var shapeShift: CGFloat {
        if dashboard { return 0 }
        return inline != .none ? inlinePlace.shift : idlePlace.shift
    }
    private var inlinePlace: (width: CGFloat, shift: CGFloat, fits: Bool) {
        let w = notch.width + wing * 2
        guard let barRoom, form == .island else { return (w, 0, true) }
        return barRoom.place(w, side: sideCapsuleShown ? Island.splitGap + sideCapsuleWidth : 0, minimum: inlineMinimum(w))
    }
    private var idlePlace: (width: CGFloat, shift: CGFloat, fits: Bool) {
        let w = idleWidth
        guard let barRoom, form == .island else { return (w, 0, true) }
        return barRoom.place(w, minimum: w)   // 날짜와 시간은 줄이지 않고, 안 들어가면 숨긴다(shapeVisible)
    }
    /// 줄일 수 있는 가장 좁은 폭: 음악은 커버와 파형, 볼륨과 밝기는 짧은 막대, 글자 표시는 몇 글자. 나머지는 줄일 것이 없다.
    private func inlineMinimum(_ full: CGFloat) -> CGFloat {
        switch inline {
        case .music, .musicVoice: return (inlineSlotInset + inlineSlotSize) * 2 + coverWaveGap
        case .notification, .trackInfo: return 120
        case .hud: return hud.kind == .volume || hud.kind == .brightness ? 100 : full
        case .voice, .none: return full
        }
    }
    /// 검은 모양이 보이는지. 아일랜드 대기 표시가 "숨김"이면 보일 것이 없을 때 알약을 숨긴다
    /// (그 자리에 마우스를 올리면 알림 센터는 그대로 열린다).
    var shapeVisible: Bool {
        if inline != .none || dashboard { return true }
        if fullscreen { return false }
        if hovering { return true }
        return style.idleVisible && !(form == .island && islandIdle == .hidden) && idlePlace.fits
    }
    /// 빈 아일랜드의 날짜, 시간 글자를 보일지. 알약이 보일 때만 보인다(전체 화면에서 알약만 숨고 글자가 떠 있던 것,
    /// 2026-12-15 상우님 확인).
    var idleTextShown: Bool { !dashboard && inline == .none && shapeVisible }
    /// 빈 알약 폭: 빈 알약이면 notch.width, 날짜와 시간이면 지금 글자 + 양 끝 같은 여백(Island.textEdge).
    /// 글자와 폭은 idleNow(매분 바뀜) 하나로 함께 바뀐다.
    var idleWidth: CGFloat {
        let info = islandIdle
        guard info == .date || info == .time else { return notch.width }
        return ceil(idleInk.width) + Island.idleTextMargin(height: notch.height) * 2
    }
    /// 빈 알약 글자의 모양 범위(Island.ink). 폭과 가운데 맞춤에 같이 쓴다.
    var idleInk: (minX: CGFloat, width: CGFloat, advance: CGFloat) {
        Island.ink(islandIdle.text(at: idleNow), .monospacedDigitSystemFont(ofSize: inlineTextSize, weight: metrics.textNSWeight))
    }
    /// 빈 알약 날짜, 시간의 기준 시각. 컨트롤러가 분이 바뀔 때마다 고친다(글자와 알약 폭을 같은 애니메이션으로 바꾸려고).
    @Published var idleNow = Date()
    /// 스포티파이 소리의 대역별 세기(파형 막대용). 값이 자주 바뀌어 따로 둔다.
    let audioLevels = AudioLevels.shared
    /// 노치 창이 화면에 실제로 보이는지(화면 잠금·디스플레이 꺼짐 등으로 가려지면 false)
    @Published var panelOnScreen = true
    let dashboardWidth: CGFloat = 480
    /// 볼륨·밝기 표시의 양쪽 칸 폭: 전체 폭이 대시보드(확장 패널)와 같아지게 한다
    var hudWing: CGFloat { max((dashboardWidth - notch.width) / 2, musicWing) }
    /// 대시보드가 노치 아래로 내려올 수 있는 최대 높이(pt). 실제 높이는 내용에 맞춰진다.
    /// 화면이 낮으면(외장 모니터를 낮은 해상도로 쓸 때) 화면 안에 들어가게 줄인다(NotchController.layoutScreen)
    var dashboardMaxHeight: CGFloat = 540

    /// 대시보드 안에서 알림 목록(스크롤 영역)이 쓸 수 있는 최대 높이
    func listMaxHeight(hasMusic: Bool) -> CGFloat {
        // 대시보드 최대 높이 − (위 여백 + 음악 플레이어와 간격 + 알림 머리줄과 간격 + 아래 여백)
        let used = dashHeaderExtra + dashPadTop + (hasMusic ? cardArtSize + musicCardInset * 2 + dashSectionGap : 0) + 22 + 8 + 16
        return max(80, dashboardMaxHeight - used)
    }
}
