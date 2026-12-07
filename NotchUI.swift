// NotchUI.swift: 노치 모양, 인라인 표시(알림·음악·볼륨/밝기 HUD), 마우스 오버 대시보드(음악 플레이어 + 알림 목록).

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
    /// 아일랜드 체계: 네 모서리가 모두 반지름 bottom으로 둥근 모양(귀와 홈 없음)
    var island = false
    /// 아일랜드 캡슐 모양: 알약(반지름이 높이 절반)일 때 끝을 원호(반원)로 그린다. 반지름이 높이 절반보다 작은
    /// 대시보드는 예전처럼 부드러운 모서리로, 그 사이(펼치는 중)는 섞어서 이어지게 한다.
    var circular = false
    /// 홈의 세로 길이 절반(pt)
    static let pinchHalf: CGFloat = 9

    /// 부드러운 모서리(스쿼클) 정도. 원호(1.0)와 Apple식 모서리(1.528)의 딱 중간으로, 효과를 절반만 준다.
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
        // 곡선이 반지름의 smoothing배 앞에서 휘기 시작하므로, 알약(반지름 = 높이 절반)에서도 넘치지 않게 줄인다
        let squircleD = max(0, min(bottom * Self.smoothing, r.height / 2, r.width / 2))
        // 캡슐: 반지름이 높이 절반에 가까울수록(알약) 원호(제어점 0.5523)와 반지름 그대로의 길이로 바꾼다
        let t: CGFloat = circular ? max(0, min(1, (bottom * 2 / max(r.height, 1) - 0.8) / 0.2)) : 0
        let k = Self.pull + (0.5523 - Self.pull) * t
        let d = squircleD + (max(0, min(bottom, r.height / 2, r.width / 2)) - squircleD) * t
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
enum InlineKind: Equatable { case none, music, trackInfo, notification, hud, voice, musicVoice }

/// 인라인 파형 모양: 기본은 Siri풍 물결, --wave-style bars면 막대 다섯 개
/// 설정(음악 탭)에서 고른 모양. 개발용 --wave-style이 있으면 그것이 우선한다.
/// 기본은 막대(2026-12-07 사용자 요청)
var waveStyle: String { optionValues("--wave-style").first ?? AppSettings.string("music.wave", "bars") }

/// 진단용: --slow <배수>를 주면 모든 애니메이션을 그 배수만큼 느리게 한다(중간 장면 확인용).
let animScale = Double(optionValues("--slow").first ?? "") ?? 1
func easeOutAnim(_ duration: Double) -> Animation { .easeOut(duration: duration * animScale) }
/// HUD와 이어서 바뀌는 인라인 내용에 쓰는 감속 곡선: 첫 프레임부터 움직여 바로 반응하되, 초반에 툭 튀지 않게
/// 너무 가파르지 않은 곡선(0.3초)을 쓴다.
var quickAnim: Animation { .timingCurve(0.25, 0.6, 0.3, 1, duration: 0.3 * animScale) }

/// 알림 그룹 접기·펴기 곡선(부드러운 감속)
let groupAnim = Animation.timingCurve(0.25, 0.1, 0.25, 1, duration: 0.38)

/// 대시보드 펼치기·닫기 곡선: ease-out(easeOutQuint). 첫 프레임부터 빠르게 움직이고 끝에서 천천히 멈춘다.
var dashAnim: Animation { .timingCurve(0.22, 1, 0.36, 1, duration: 0.42 * animScale) }
/// 대시보드 내용(날짜, 음악 플레이어, 알림 목록)이 나타나는 곡선. 패널이 ease-out이라 0.1초쯤이면 이미 대부분
/// 커져 있으므로, 내용은 0.08초부터 0.2초 동안 나타나 패널을 바짝 따라가게 한다.
var dashContentIn: Animation { .easeOut(duration: 0.2 * animScale).delay(0.08 * animScale) }

/// 빈 노치에서 인라인(음악·알림)이 펼쳐지고 접히는 곡선: 대시보드와 같은 ease-out(easeOutQuint)
var inlineAnim: Animation { .timingCurve(0.22, 1, 0.36, 1, duration: 0.36 * animScale) }

final class NotchModel: ObservableObject {
    @Published var notch = CGSize(width: 200, height: 32)
    @Published var hasNotch = false
    /// 디자인 체계: 실제 노치가 있으면 노치, 없으면 아일랜드(DesignSystem.swift)
    var form: NotchForm { hasNotch ? .notch : .island }
    var style: FormStyle { hasNotch ? .notch : .island(height: notch.height) }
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

    func levelState(_ kind: HUDKind) -> HUDState { kind == .brightness ? brightnessHUD : volumeHUD }
    func setLevelState(_ state: HUDState) {
        if state.kind == .brightness { brightnessHUD = state } else { volumeHUD = state }
    }
    @Published var music = MusicState()
    /// 앨범 커버의 대표 색조(파형 막대와 재생 막대 색). 커버가 없거나 무채색이면 흰색.
    @Published var musicTint: Color = .white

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

    let maxWing: CGFloat = 200
    /// 인라인 음악에서 커버(파형)와 노치 사이 간격
    /// 커버·아이콘과 글자 사이(노치 쪽) 간격. 노치가 없는 낮은 화면은 바깥 여백(4pt)에 맞춰 조금 좁힌다.
    var musicInnerGap: CGFloat { hasNotch ? 8 : 6 }
    /// 인라인 음악의 양쪽 칸 폭: 바깥 여백 + 커버(파형) + 노치 쪽 간격
    var musicWing: CGFloat { inlineArtMargin + inlineArtSize + musicInnerGap }
    /// 커버와 파형 사이 간격(음악과 디스코드를 함께 보일 때 왼쪽 칸)
    var coverWaveGap: CGFloat { hasNotch ? 6 : 4 }
    /// 음악과 디스코드를 함께 보일 때 양쪽 칸 폭: 왼쪽(여백 + 커버 + 간격 + 파형 + 노치 쪽 간격)과
    /// 오른쪽(노치 쪽 간격 + 마이크 + 헤드셋 + 여백) 중 긴 쪽
    var musicVoiceWing: CGFloat {
        max(inlineArtMargin + inlineArtSize * 2 + coverWaveGap + musicInnerGap,
            musicInnerGap + inlineArtSize * 2 + inlineArtMargin)
    }
    /// 한/A 세그먼트 한 칸 폭과 입력 소스 표시의 칸 폭(바깥 여백 + 두 칸 + 노치 쪽 간격)
    var inputSegment: CGFloat { inlineArtSize }
    var inputWing: CGFloat { inlineArtMargin + inputSegment * 2 + musicInnerGap }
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
    /// 인라인 앨범 커버(와 파형, 아이콘 칸) 크기. 실제 노치는 28pt.
    /// 아일랜드는 알약 높이에서 위아래 여백(Island.pad)을 뺀 만큼.
    var inlineArtSize: CGFloat { hasNotch ? 28 : max(12, notch.height - Island.pad * 2) }
    /// 인라인 내용의 위쪽 여백. 실제 노치는 위쪽이 베젤에 가려지므로 0, 아일랜드는 위아래 가운데.
    var inlineTop: CGFloat { hasNotch ? 0 : (notch.height - inlineArtSize) / 2 }
    /// 인라인 커버·파형의 바깥쪽(왼쪽/오른쪽)과 아래 여백. 실제 노치는 위쪽을 0으로 붙이고
    /// 남는 높이만큼 바깥쪽과 아래 여백을 같게 둔다(38pt 노치, 28pt 커버면 10pt). 노치가 없는 화면은 위아래 여백과 같게.
    var inlineArtMargin: CGFloat { hasNotch ? max(0, notch.height - inlineArtSize) : inlineTop }
    /// 인라인 글자와 아이콘 크기: 실제 노치는 12pt, 13pt. 낮은 화면(메뉴 막대 높이)은 칸 크기에 맞춰 줄인다.
    var inlineTextSize: CGFloat { hasNotch ? 12 : Island.textSize(height: notch.height) }
    var inlineIconSize: CGFloat { hasNotch ? 13 : max(9, (inlineArtSize * 0.62).rounded()) }
    /// 인라인 표시 때 노치 아래 모서리 반지름. 아일랜드는 높이의 절반(알약).
    var inlineRadius: CGFloat { hasNotch ? 14 : notch.height / 2 }
    /// 아일랜드 인라인의 원형 아이콘 지름과, 알약 끝 반원과 동심원이 되게 하는 바깥(위·아래·옆) 여백
    var islandIcon: CGFloat { Island.iconSize(height: notch.height) }
    var islandIconInset: CGFloat { (notch.height - islandIcon) / 2 }
    /// 아일랜드 알약 양 끝(좌우)의 아이콘 여백: 위아래 여백에 캡슐 모양이면 더 띄운다(Island.sideExtra)
    var islandSideInset: CGFloat { islandIconInset + Island.sideExtra }
    /// 디스코드 통화 표시의 오른쪽 묶음(마이크, 헤드셋) 폭: 모양 가장자리부터 마이크 왼쪽 끝까지
    var voiceRightBlock: CGFloat { hasNotch ? inlineArtMargin + inlineArtSize * 2 : islandSideInset + islandIcon * 2 + Island.iconGap }
    /// 대시보드 위쪽 줄을 알약(노치) 높이보다 더 높이는 만큼(아일랜드만)
    var dashHeaderExtra: CGFloat { hasNotch ? 0 : Island.dashHeaderExtra }
    /// 알림 센터 위쪽 줄 항목의 좌우 여백(노치는 카드와 같은 선, 아일랜드는 큰 모서리를 피해 더 안쪽)
    var dashHeaderInset: CGFloat { hasNotch ? dashPadH : Island.dashHeaderInset }
    /// 인라인 앨범 커버 모서리. 노치는 노치 아래 모서리와 동심원(반지름 − 여백), 아일랜드는 알약 끝에 걸리지 않는 둥근 사각형.
    /// 아일랜드는 앱 아이콘과 같은 크기(islandIcon)로 알약 끝 곡선의 중심에 두고, 모서리를 크기의 절반으로 해서
    /// 알약 끝과 같은 곡선(동심원)이 되게 한다(2026-12-07 사용자 요청: 디스코드 아이콘처럼).
    var inlineArtCorner: CGFloat { hasNotch ? max(inlineRadius - inlineArtMargin, 2) : islandIcon / 2 }
    /// 인라인 앨범 커버 크기와 가장자리 여백(노치는 칸 크기, 아일랜드는 앱 아이콘과 같게)
    var inlineCoverSize: CGFloat { hasNotch ? inlineArtSize : islandIcon }
    var inlineCoverInset: CGFloat { hasNotch ? inlineArtMargin : islandSideInset }
    /// 인라인 커버·파형을 인라인 줄(inlineTop)에서 더 내리는 양. 노치는 위쪽에 붙이므로 0, 아일랜드는 작아진 만큼 위아래 가운데로.
    /// (2026-12-07 버그: 노치에서도 inlineCoverInset − inlineTop(10pt)만큼 내려 커버가 노치 아래로 삐져나왔다)
    var inlineCoverTop: CGFloat { hasNotch ? 0 : islandIconInset - inlineTop }
    /// 노치가 없는 화면은 가운데(카메라 자리)가 비어 있어, 계속 떠 있는 인라인(음악, 디스코드 통화)의 가운데에
    /// 음악 제목과 통화 누적 시간을 보인다
    var showsCenterInfo: Bool { !hasNotch }
    /// 음악과 디스코드 통화를 함께 보이는 배치(왼쪽 커버와 파형, 오른쪽 마이크와 헤드셋)인지.
    /// 통화 중에 곡이 바뀌어 곡 정보를 보일 때도 이 배치를 그대로 두어, 파형이 반대편으로 건너가지 않게 한다.
    /// 아일랜드는 음악과 통화를 한 캡슐에 넣지 않고 사이드 캡슐로 나누므로(sideCapsuleShown) 이 배치를 쓰지 않는다.
    var voiceLayout: Bool { hasNotch && (inline == .musicVoice || (inline == .trackInfo && voice.connected)) }
    /// 아일랜드: 음악과 디스코드 통화가 함께일 때 오른쪽에 마이크·헤드셋 사이드 캡슐을 띄우는지.
    /// 가운데 캡슐은 음악(곡이 바뀌면 곡 정보)만 보인다. 대시보드가 열리면 통화 카드가 있으므로 숨긴다.
    var sideCapsuleShown: Bool {
        !hasNotch && !dashboard && voice.connected && (inline == .musicVoice || inline == .trackInfo)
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
    var showsDashDate: Bool { AppSettings.isOn("dash.date") }
    var showsDashOutput: Bool { AppSettings.isOn("dash.output") }
    /// 아일랜드가 비어 있을 때 보일 것(설정)과 그 폭. 날짜·시간이면 가장 긴 글자가 들어가는 폭으로 고정한다.
    var islandIdle: Island.IdleInfo { hasNotch ? .empty : Island.IdleInfo.current }
    /// 검은 모양의 폭. 대시보드가 열려 있으면 늘 대시보드 폭이다(그동안 인라인 줄은 숨기므로, 넓은 알림 인라인이 와도
    /// 대시보드가 따라 넓어지지 않게 한다). 인라인이면 노치 + 양쪽 칸, 비어 있으면 빈 모양 폭.
    var shapeWidth: CGFloat {
        if dashboard { return dashboardWidth }
        return inline != .none ? notch.width + wing * 2 : idleWidth
    }
    /// 검은 모양이 보이는지. 아일랜드 대기 표시가 "숨김"이면 보일 것이 없을 때 알약을 숨긴다
    /// (그 자리에 마우스를 올리면 알림 센터는 그대로 열린다).
    var shapeVisible: Bool {
        if inline != .none || dashboard { return true }
        if fullscreen { return false }
        if hovering { return true }
        return style.idleVisible && !(form == .island && islandIdle == .hidden)
    }
    var idleWidth: CGFloat {
        let info = islandIdle
        guard info == .date || info == .time else { return notch.width }
        let w = (info.widest as NSString).size(withAttributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: inlineTextSize, weight: .semibold)]).width
        return max(notch.width, ceil(w) + 2 + Island.textEdge(height: notch.height) * 2)
    }
    /// 가운데 음악 제목의 최대 폭(넘치면 끝을 "…"로 줄인다)과 제목·통화 시간 사이 간격
    let centerTitleMax: CGFloat = 150
    /// 가운데 음악 제목이 쓸 수 있는 최대 폭. 아일랜드는 음악 캡슐 폭이 고정이라 양쪽(커버, 파형)을 뺀 나머지.
    var centerTitleLimit: CGFloat {
        guard !hasNotch else { return centerTitleMax }
        return max(0, Island.musicWidth(height: notch.height) - (inlineCoverInset + inlineCoverSize + musicInnerGap) * 2 - 4)
    }
    let centerInfoGap: CGFloat = 8
    /// 볼륨·밝기 막대 오른쪽 끝 여백(노치 가장자리에서)
    var levelBarTrailing: CGFloat { hasNotch ? 20 : inlineArtMargin + 8 }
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

// MARK: - 화면

struct NotchView: View {
    @ObservedObject var model: NotchModel
    var onTapInline: () -> Void
    var onShapeSize: (CGSize) -> Void
    var onMusic: (MusicAction) -> Void
    var onOpenItem: (NotiItem) -> Void
    var onClearAll: () -> Void
    var onDismissItem: (NotiItem) -> Void
    var onEmoji: (String) -> Void = { _ in }
    var onVoice: (VoiceAction) -> Void = { _ in }
    /// 대시보드 날짜 줄 오른쪽의 소리 출력 기기 버튼
    var onOutputMenu: () -> Void = {}

    /// 이전 내용은 위로 빠지고 새 내용은 아래에서 올라온다.
    static let swap = AnyTransition.asymmetric(
        insertion: .move(edge: .bottom).combined(with: .opacity),
        removal: .move(edge: .top).combined(with: .opacity))

    var body: some View {
        let showingInline = model.inline != .none
        let expanded = showingInline || model.dashboard
        let inlineW = model.notch.width + model.wing * 2
        // 대시보드가 열려 있으면 폭은 늘 대시보드 폭이다. 그동안 인라인 줄은 숨기므로(hideInline, HUD는 대시보드 폭 기준),
        // 넓은 알림 인라인이 와도 대시보드가 따라 넓어지지 않게 한다(2026-12-07: 예전엔 max(대시보드, 인라인)이라 늘어났다).
        let w = model.shapeWidth
        let h = model.notch.height
        // 모서리와 위쪽 오목 곡선(귀)의 반지름은 디자인 체계(노치, 아일랜드)에 따른다
        let style = model.style
        let island = model.form == .island
        let radius: CGFloat = model.dashboard ? style.dashboardRadius : (expanded ? model.inlineRadius : style.idleRadius)
        let topRadius: CGFloat = model.dashboard ? style.dashboardEar : (expanded ? style.inlineEar : style.idleEar)
        // 대시보드에 음악 플레이어가 있으면 플레이어와 알림 목록 사이(두 영역 사이 24pt 간격의 가운데) 양옆을 살짝 파낸다
        // 대시보드 묶음(음악 플레이어, 디스코드 통화 카드) 아래, 알림 목록과의 사이마다 홈을 판다(묶음 사이 간격의 가운데)
        let pinches: [CGFloat] = {
            guard style.pinches, model.dashboard, !model.emojiMode else { return [] }
            var out: [CGFloat] = []
            // 아일랜드는 위쪽 줄이 더 높고(dashHeaderExtra) 플레이어가 카드로 감싸여(musicCardInset) 그만큼 더한다(노치는 0)
            var y = model.notch.height + model.dashHeaderExtra + model.dashPadTop
            if model.music.hasTrack {
                y += model.cardArtSize + model.musicCardInset * 2
                out.append(y + model.dashSectionGap / 2); y += model.dashSectionGap
            }
            if model.voice.connected { y += model.voiceCardHeight; out.append(y + model.dashSectionGap / 2) }
            return out
        }()
        let pinchDepth: CGFloat = pinches.isEmpty ? 0 : 5
        let pinchY = pinches.first ?? model.notch.height + model.dashPadTop + model.cardArtSize + model.dashSectionGap / 2
        let pinchY2 = pinches.count > 1 ? pinches[1] : 0

        // 대시보드가 열리면 노치 줄의 음악·알림은 숨긴다(아래 플레이어와 알림 목록에 같은 내용이 있다).
        // 볼륨·밝기 HUD는 키를 누른 순간의 반응이라 그대로 둔다.
        let hideInline = model.dashboard && model.inline != .hud

        VStack(spacing: 0) {
            ZStack {
                if !hideInline {
                    inlineRow
                        .id(model.seq)
                        .transition(Self.swap)
                }
            }
            .frame(width: w, height: h)
            .clipped()
            .contentShape(Rectangle())
            .onTapGesture { onTapInline() }

            if model.dashboard && model.dashHeaderExtra > 0 {
                // 아일랜드: 위쪽 줄(날짜, OSD)을 더 높여 큰 모서리에 걸리지 않게 한다
                Color.clear.frame(height: model.dashHeaderExtra)
            }
            if model.dashboard {
                // 내용은 항상 최종 폭으로 그려 두고(늘어나는 동안 다시 배치되지 않게), 아래 clipShape로
                // 늘어나는 노치 모양만큼만 드러낸다. 모양이 조금 커진 뒤에 서서히 나타난다.
                // fn 키로 연 이모지 패널은 같은 모양을 쓰고 내용만 이모지 모음으로 바꾼다.
                if model.emojiMode {
                    EmojiPickerView(model: model, onPick: onEmoji)
                        .frame(width: model.dashboardWidth)
                        .transition(.asymmetric(
                            insertion: .opacity.animation(dashContentIn),
                            removal: .opacity.animation(easeOutAnim(0.1))))
                } else {
                    DashboardView(model: model, onMusic: onMusic, onOpenItem: onOpenItem, onClearAll: onClearAll,
                                  onDismissItem: onDismissItem, onVoice: onVoice)
                        .frame(width: model.dashboardWidth)
                        .transition(.asymmetric(
                            insertion: .opacity.animation(dashContentIn),
                            removal: .opacity.animation(easeOutAnim(0.1))))
                }
            }
        }
        .foregroundStyle(Color.white)
        .frame(width: w, alignment: .top)
        // 앨범 커버는 인라인과 플레이어가 함께 쓰는 하나의 뷰다. 상태가 바뀌면 위치·크기·모서리가 같이 움직여
        // 작은 커버가 큰 커버로 자연스럽게 이어진다.
        .overlay(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
                sharedArtwork(w: w, inlineW: inlineW)
                inlineWaveform(w: w, inlineW: inlineW)
                inlineNotiIcon(w: w, inlineW: inlineW)
                inlineInputHUD(w: w, inlineW: inlineW)
                inlineFocusHUD(w: w, inlineW: inlineW)
                inlineVoice(w: w, inlineW: inlineW)
                inlineCenterInfo()
                inlineLevelHUD(.volume, w: w, inlineW: inlineW)
                inlineLevelHUD(.brightness, w: w, inlineW: inlineW)
                trackInfoTexts(w: w, inlineW: inlineW)
                islandTitle(w: w, inlineW: inlineW)
                islandIdleInfo()
                islandDate(w: w)
                dashboardDate(w: w)
                dashboardOutputButton(w: w)
                emojiTitle(w: w)
            }
            .padding(.top, model.inlineTop)   // 노치가 없는 화면에서는 인라인 내용을 위아래 가운데로
        }
        // 검은 모양의 크기를 컨트롤러에 알려, 마우스가 그 안에 있는지 판정하게 한다.
        .background(GeometryReader { g in Color.clear.preference(key: ShapeSizeKey.self, value: g.size) })
        .clipShape(NotchShape(top: 0, bottom: radius, pinchY: pinchY, pinchDepth: pinchDepth, pinchY2: pinchY2, island: island,
                              circular: island && Island.shape == .capsule))   // 배경과 같은 부드러운 모서리로 자른다
        .background(alignment: .top) {
            let shape = NotchShape(top: topRadius, bottom: radius, pinchY: pinchY, pinchDepth: pinchDepth, pinchY2: pinchY2, island: island,
                                   circular: island && Island.shape == .capsule)
            ZStack {
                shape.fill(Color.black)
                    // 아일랜드 대시보드는 떠 있는 판이라 옅은 그림자를 둔다
                    .shadow(color: Color.black.opacity(style.dashboardShadow && model.dashboard ? 0.35 : 0), radius: 14, y: 5)
                // 대시보드가 열리면 겉에 옅은 테두리(안쪽 1pt). 노치는 화면 맨 윗줄을 따라가는 윗변을 가리고,
                // 아일랜드는 떠 있으므로 위쪽까지 두른다. 접힌 모양과 인라인은 테두리 없이 둔다.
                shape.stroke(Color.white.opacity(0.14), lineWidth: 2)
                    .clipShape(shape)
                    .mask(VStack(spacing: 0) { Color.clear.frame(height: style.borderTop ? 0 : 1.5); Color.black })
                    .opacity(model.dashboard ? 1 : 0)
            }
            .padding(.horizontal, -NotchShape.earWidth(topRadius))   // 위쪽 곡선은 몸통 바깥으로 튀어나온다
            .opacity(model.shapeVisible ? 1 : 0)
        }
        // 아일랜드 사이드 캡슐(음악과 통화가 함께일 때 마이크·헤드셋). 가운데 캡슐 뒤에 두어, 나타날 때는
        // 가운데 캡슐 오른쪽 끝 뒤에서 오른쪽으로 빠져나오고, 사라질 때는 그 뒤로 들어간다.
        .background(alignment: .topLeading) {
            if island { sideCapsule(mainWidth: w) }
        }
        // 마우스를 올리면 움찔하며 조금 커진다. 노치는 화면 윗변에 붙어 있어 위를 기준으로, 아일랜드는 가운데를 기준으로 키운다.
        // 펼친 알림 센터는 커지지 않는다(열리는 애니메이션 안에서 1로 돌아온다).
        .scaleEffect(model.dashboard ? 1 : model.hoverScale, anchor: island ? .center : .top)
        .onPreferenceChange(ShapeSizeKey.self) { onShapeSize($0) }
        // 아일랜드는 메뉴 막대 안에서 위쪽을 조금 띄운다
        .padding(.top, style.topGap)
        .environment(\.cardRadius, style.cardRadius)
        // 애니메이션은 NotchController가 상태를 바꿀 때 withAnimation으로 건다(여기서 또 걸면 이중으로 걸린다).
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    // MARK: 아일랜드 사이드 캡슐

    @ViewBuilder
    private func sideCapsule(mainWidth w: CGFloat) -> some View {
        let shown = model.sideCapsuleShown
        let h = model.notch.height
        let sw = model.sideCapsuleWidth
        let v = model.voice
        let symbol = Island.symbolSize(height: h)
        HStack(spacing: Island.iconGap) {
            VoiceIcon(symbol: v.muted ? "mic.slash.fill" : "mic.fill", off: v.muted, slash: false, size: symbol)
                .frame(width: model.islandIcon, height: model.islandIcon)
            VoiceIcon(symbol: "headphones", off: v.deafened, slash: v.deafened, size: symbol)
                .frame(width: model.islandIcon, height: model.islandIcon)
        }
        .foregroundStyle(Color.white)
        .frame(width: sw, height: h)
        .background(NotchShape(top: 0, bottom: h / 2, island: true, circular: Island.shape == .capsule).fill(Color.black))
        // 숨었을 때는 가운데 캡슐 오른쪽 끝 안쪽(가려지는 자리)에 둔다
        .offset(x: shown ? w + Island.splitGap : max(0, w - sw))
        .opacity(shown ? 1 : 0)
        .allowsHitTesting(false)
    }

    // MARK: 공유 앨범 커버

    /// 인라인: 위쪽은 0(베젤에 가려짐), 노치 왼쪽 가장자리와 아래쪽에서 같은 여백(inlineArtMargin).
    ///         모서리는 노치 아래 모서리와 동심원이 되게 (노치 반지름 − 여백).
    /// 대시보드: 플레이어 카드의 커버 자리(cardArtSize).
    @ViewBuilder
    private func sharedArtwork(w: CGFloat, inlineW: CGFloat) -> some View {
        let inCard = model.dashboard && !model.emojiMode && model.music.hasTrack
        let inInline = !model.dashboard && (model.inline == .music || model.inline == .trackInfo || model.inline == .musicVoice)
        if inCard || inInline {
            let size = inCard ? model.cardArtSize : model.inlineCoverSize
            // 인라인 모서리는 노치 아래 모서리와 동심원: (노치 반지름 − 여백)
            let corner = inCard ? model.cardArtCorner : model.inlineArtCorner
            let inset = model.musicCardInset   // 아일랜드는 플레이어를 카드로 감싸 그 안쪽 여백만큼 들어간다
            let x = inCard ? (w - model.dashboardWidth) / 2 + model.dashPadH + inset : (w - inlineW) / 2 + model.inlineCoverInset
            // 오버레이 전체에 inlineTop만큼 위 여백이 있으므로 카드 자리에서는 그만큼 뺀다
            // (아일랜드 인라인은 커버가 작아 위아래 가운데로 내린다)
            let y = inCard ? model.notch.height + model.dashHeaderExtra + model.dashPadTop + inset - model.inlineTop
                           : model.inlineCoverTop
            // 위치 이동(offset) 대신 노치 모양 가장자리에서의 여백(padding)으로 놓는다. 그래야 노치가 넓어지거나
            // 좁아지는 동안 가장자리에 붙어서 정확히 같이 움직인다(offset은 크기 변화와 따로 움직여 어긋났다).
            Artwork(music: model.music, size: size, corner: corner)
                .padding(.leading, x)
                .padding(.top, y)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .transition(.opacity)
        }
    }

    /// 인라인 파형: 앨범 커버와 좌우 대칭. 커버와 같은 크기의 정사각 영역을 노치 오른쪽 가장자리와 아래쪽에서
    /// inlineArtMargin만큼, 위쪽은 0으로 두고, 막대가 그 영역을 왼쪽 끝부터 오른쪽 끝까지 채우고 영역의 세로 가운데를 기준으로 위아래로 자란다.
    @ViewBuilder
    private func inlineWaveform(w: CGFloat, inlineW: CGFloat) -> some View {
        if !model.dashboard && (model.inline == .music || model.inline == .trackInfo || model.inline == .musicVoice) {
            // 아일랜드는 커버와 같은 크기(앱 아이콘 크기)로 알약 오른쪽 끝 곡선의 중심에 둔다(커버와 좌우 대칭)
            let m = model.inlineCoverInset
            let size = model.inlineCoverSize
            // 평소에는 노치 오른쪽 끝(커버와 대칭), 디스코드와 함께면 왼쪽 커버 바로 옆.
            // 둘 다 왼쪽 가장자리에서의 여백으로 놓아, 자리를 옮길 때 미끄러지듯 움직이고 넓어지는 가장자리도 따라간다.
            let x = model.voiceLayout
                ? (w - inlineW) / 2 + m + size + model.coverWaveGap
                : (w + inlineW) / 2 - m - size
            Group {
                if waveStyle == "bars" {
                    MusicBars(playing: model.music.playing, levels: model.audioLevels, onScreen: model.panelOnScreen, tint: model.musicTint, box: size)
                } else {
                    SiriWave(playing: model.music.playing, levels: model.audioLevels, onScreen: model.panelOnScreen, tint: model.musicTint, box: size)
                }
            }
            .padding(.leading, x)
            .padding(.top, model.inlineCoverTop)   // 아일랜드: 작아진 만큼 위아래 가운데로(노치는 0)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            // 통화 중에 곡 정보를 보이는 동안은 파형을 제자리에서 숨겨 제목 자리를 내준다(반대편으로 건너가지 않게)
            .opacity(model.inline == .trackInfo && model.voiceLayout ? 0 : 1)
            .transition(.opacity)
        }
    }

    /// 곡이 바뀐 직후의 제목(왼쪽)·가수(오른쪽). 글자 영역은 노치 가장자리에서 잘라 두고, 글자만 넣고 빼서
    /// 제목은 노치 왼쪽 가장자리에서 왼쪽으로, 가수는 노치 오른쪽 가장자리에서 오른쪽으로 밀려 나오고 들어가게 한다.
    /// 제목은 커버 오른쪽 8pt부터 왼쪽 정렬, 가수는 파형 왼쪽 8pt까지 오른쪽 정렬. 곡 정보 폭에 안 들어가면 끝을 "…"로 줄인다.
    @ViewBuilder
    private func trackInfoTexts(w: CGFloat, inlineW: CGFloat) -> some View {
        let show = !model.dashboard && model.inline == .trackInfo
        let art = model.inlineArtSize
        // 각 글자 영역: 바깥쪽은 노치 가장자리에서 (여백 + 커버/파형 + 8), 안쪽은 노치 자리까지.
        // 위치는 노치 가장자리에서의 여백(padding)으로 잡아 넓어지는 가장자리에 붙어 움직인다.
        // 통화 중이면 왼쪽은 커버와 파형, 오른쪽은 마이크와 헤드셋 두 칸 다음부터 글자를 둔다
        let (leftUsed, rightUsed, roomL, roomR) = trackRooms(inlineW: inlineW)
        ZStack(alignment: .leading) {
            // 아일랜드의 제목은 islandTitle이 음악 캡슐 가운데 제목과 하나로 이어서 그린다
            if show && model.form == .notch {
                Text(model.music.title)
                    .font(.system(size: model.inlineTextSize, weight: .semibold))
                    .foregroundStyle(Color.white)   // 노치 화면의 흰색 글자 설정 바깥이라 직접 지정
                    .lineLimit(1)
                    .truncationMode(.tail)
                    // 처음부터 최종 폭으로 잘라 두어, 넓어지는 동안 "…" 위치가 바뀌며 출렁이지 않게 한다
                    .frame(width: roomL, alignment: .leading)
                    // 빠질 때는 흐려지기도 해서, 좁아지는 영역 끝에 글자 조각이 남아 보이지 않게 한다
                    .transition(.asymmetric(insertion: .move(edge: .trailing),
                                            removal: .move(edge: .trailing).combined(with: .opacity)))
            }
        }
        .frame(width: roomL, height: art, alignment: .leading)
        .clipped()
        .padding(.leading, (w - inlineW) / 2 + leftUsed)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

        ZStack(alignment: .trailing) {
            if show {
                Text(model.music.artist)
                    .font(.system(size: model.inlineTextSize))
                    .foregroundStyle(Color.white.opacity(0.7))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(width: roomR, alignment: .trailing)
                    // 노치: 노치 가장자리에서 밀려 나오고 들어간다. 아일랜드: 제목이 가운데와 왼쪽 사이를 오가므로
                    // 가수가 가운데 쪽으로 미끄러지면 제목과 겹쳐 보여, 제자리에서 흐려지며 나타나고(제목이 비킨 뒤) 사라진다.
                    .transition(model.form == .island
                        ? .asymmetric(insertion: .opacity.animation(easeOutAnim(0.2).delay(0.14 * animScale)),
                                      removal: .opacity.animation(easeOutAnim(0.08)))
                        : .asymmetric(insertion: .move(edge: .leading),
                                      removal: .move(edge: .leading).combined(with: .opacity)))
            }
        }
        .frame(width: roomR, height: art, alignment: .trailing)
        .clipped()
        .padding(.trailing, (w - inlineW) / 2 + rightUsed)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
    }

    /// 곡 정보 글자 자리: 왼쪽(커버 다음)과 오른쪽(파형 앞)에서 쓰는 폭, 제목 폭, 가수 폭
    private func trackRooms(inlineW: CGFloat) -> (leftUsed: CGFloat, rightUsed: CGFloat, roomL: CGFloat, roomR: CGFloat) {
        // 통화 중이면 왼쪽은 커버와 파형, 오른쪽은 마이크와 헤드셋 두 칸 다음부터 글자를 둔다
        let leftUsed = model.inlineCoverInset + model.inlineCoverSize + 8   // 통화 중이면 파형은 숨기고 그 자리를 제목이 쓴다
        let rightUsed = (model.voiceLayout ? model.voiceRightBlock : model.inlineCoverInset + model.inlineCoverSize) + 8
        if model.form == .notch {
            // 노치: 가운데 노치(카메라) 자리를 피해 제목은 왼쪽 칸, 가수는 오른쪽 칸에만 둔다
            let half = (inlineW - model.notch.width) / 2
            return (leftUsed, rightUsed, max(0, half - leftUsed), max(0, half - rightUsed))
        }
        // 아일랜드: 가운데에 피할 자리가 없어 제목과 가수가 한 줄을 나눠 쓴다(제목 먼저, 가수는 남는 폭)
        let avail = max(0, inlineW - leftUsed - rightUsed - Island.trackGap)
        let tw = textWidth(model.music.title, .systemFont(ofSize: model.inlineTextSize, weight: .semibold))
        let aw = textWidth(model.music.artist, .systemFont(ofSize: model.inlineTextSize))
        let l = min(tw, max(avail - aw, avail * 0.6))
        return (leftUsed, rightUsed, l, max(0, avail - l))
    }

    /// 아일랜드의 음악 제목 하나. 음악 캡슐에서는 가운데, 곡이 바뀐 직후(곡 정보)에는 커버 바로 오른쪽에 둔다.
    /// 예전에는 곡 정보 제목과 가운데 제목이 다른 글자여서 하나가 빠지고 다른 하나가 나타나 끊겨 보였다(2026-12-07).
    /// 이제 같은 글자가 두 자리 사이를 캡슐이 줄고 느는 움직임과 함께 미끄러져 오간다.
    /// 넘치는 제목은 "…" 대신 오른쪽 끝을 흐리게 잘라, 자리를 옮기는 동안 잘리는 폭이 함께 부드럽게 바뀌게 한다.
    @ViewBuilder
    private func islandTitle(w: CGFloat, inlineW: CGFloat) -> some View {
        let k = model.inline
        let track = k == .trackInfo
        let active = model.form == .island && !model.dashboard && !model.music.title.isEmpty
            && (k == .music || k == .musicVoice || track)
        let tw = textWidth(model.music.title, .systemFont(ofSize: model.inlineTextSize, weight: .semibold))
        let rooms = trackRooms(inlineW: inlineW)
        let width = max(0, track ? rooms.roomL : min(tw, model.centerTitleLimit))
        let x = track ? (w - inlineW) / 2 + rooms.leftUsed : (w - width) / 2
        let fade: CGFloat = tw > width + 0.5 ? 16 : 0
        Text(model.music.title)
            .font(.system(size: model.inlineTextSize, weight: .semibold))
            .foregroundStyle(Color.white)
            .lineLimit(1)
            .fixedSize()
            .contentTransition(.identity)   // 곡이 바뀌어 제목이 바뀔 때 두 제목을 겹쳐 흐리지 않는다
            .frame(width: width, height: model.inlineArtSize, alignment: .leading)
            .mask(HStack(spacing: 0) {
                Rectangle()
                LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: fade)
            })
            .clipped()
            .padding(.leading, x)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .opacity(active ? 1 : 0)
            .allowsHitTesting(false)
    }

    /// 아일랜드가 비어 있을 때 가운데 날짜나 시간(설정). 시간은 매분 바뀐다.
    @ViewBuilder
    private func islandIdleInfo() -> some View {
        let info = model.islandIdle
        // 날짜는 대시보드 날짜와 이어서 움직이도록 islandDate가 따로 그린다
        let active = model.form == .island && !model.dashboard && model.inline == .none && info == .time
        TimelineView(.everyMinute) { ctx in
            Text(Self.timeString(ctx.date))
                .font(.system(size: model.inlineTextSize, weight: .semibold).monospacedDigit())
                .foregroundStyle(Color.white.opacity(0.9))
                .lineLimit(1)
        }
        .frame(height: model.inlineArtSize)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .opacity(active ? 1 : 0)
        .allowsHitTesting(false)
    }

    /// 아일랜드 날짜 하나. 비어 있을 때는 알약 가운데(인라인 글자 크기), 빈 상태에서 대시보드를 열면 같은 글자가
    /// 대시보드 왼쪽 위 날짜 자리(13pt)로 미끄러지며 커지고, 닫으면 다시 가운데로 돌아온다(2026-12-07 사용자 요청).
    /// 크기는 13pt로 그려 두고 scaleEffect로 줄여, 글자 크기도 위치와 함께 부드럽게 바뀌게 한다.
    @ViewBuilder
    private func islandDate(w: CGFloat) -> some View {
        let on = model.form == .island && model.islandIdle == .date
        let idle = !model.dashboard && model.inline == .none
        let inDash = model.dashboard && !model.emojiMode && model.inline != .hud && model.dashFromIdle && model.showsDashDate
        let base: CGFloat = 13
        let scale = model.dashboard ? 1 : model.inlineTextSize / base
        let tw = textWidth(Self.dateFormatter.string(from: Date()), .monospacedDigitSystemFont(ofSize: base, weight: .semibold))
        // 대시보드: 아래 카드와 같은 왼쪽 선. 그 밖: 알약 가운데(줄인 글자 폭 기준)
        let x = model.dashboard ? (w - model.dashboardWidth) / 2 + model.dashHeaderInset : (w - tw * scale) / 2
        TimelineView(.everyMinute) { ctx in
            Text(Self.dateFormatter.string(from: ctx.date))
                .font(.system(size: base, weight: .semibold).monospacedDigit())
                .foregroundStyle(Color.white.opacity(0.9))
                .lineLimit(1)
                .fixedSize()
        }
        .scaleEffect(scale, anchor: .leading)
        .frame(height: model.inlineArtSize)
        .padding(.leading, x)
        .padding(.top, headerShift)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .opacity(on && (idle || inDash) ? 1 : 0)
        .allowsHitTesting(false)
    }

    /// 빈 알약 시계 글자: 설정한 표기(24시간 "22:10", 12시간 "오후 10:10")로
    static func timeString(_ d: Date, _ format: Island.ClockFormat = Island.clock) -> String {
        (format == .h24 ? time24 : time12).string(from: d)
    }
    private static let time24: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ko_KR")
        f.dateFormat = Island.ClockFormat.h24.pattern
        return f
    }()
    private static let time12: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ko_KR")
        f.dateFormat = Island.ClockFormat.h12.pattern
        return f
    }()

    private func textWidth(_ s: String, _ font: NSFont) -> CGFloat {
        ceil((s as NSString).size(withAttributes: [.font: font]).width) + 1
    }

    /// 대시보드 맨 위 줄에서 아일랜드가 위쪽 줄을 높인 만큼 내용을 내리는 양(가운데로)
    private var headerShift: CGFloat { model.dashboard ? model.dashHeaderExtra / 2 : 0 }
    /// 대시보드 위쪽 줄 OSD의 좌우 여백: 노치는 인라인과 같은 여백, 아일랜드는 큰 모서리를 피해 대시보드 안쪽 여백
    private var headerEdge: CGFloat { model.dashboard && model.form == .island ? model.dashHeaderInset : model.inlineArtMargin }

    /// 대시보드 맨 위 노치 줄 왼쪽의 오늘 날짜("12월 6일 (일)"). 아래 커버·알림 목록과 같은 왼쪽 선(dashPadH)에 맞추고,
    /// 높이는 다른 인라인 글자와 같이 위에서 14pt. 1분마다 다시 그려 자정이 지나면 날짜가 바뀐다.
    @ViewBuilder
    private func dashboardDate(w: CGFloat) -> some View {
        // 대시보드에서 볼륨·밝기·한/A 표시가 노치 줄에 뜨면 날짜와 겹치므로, 그동안은 날짜를 숨겼다가 끝나면 다시 보인다.
        // 숨김은 빼고 넣기가 아니라 투명도로 해서, HUD가 나타나는 것과 같은 애니메이션 안에서 교차해 바뀌게 한다.
        // 아일랜드에서 빈 알약 날짜를 이어 쓰는 중이면 그 날짜(islandDate)가 이 자리로 온다
        if model.dashboard && !model.emojiMode && !model.islandDateLinked && model.showsDashDate {
            TimelineView(.everyMinute) { ctx in
                Text(Self.dateFormatter.string(from: ctx.date))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.9))
                    .lineLimit(1)
            }
            .frame(height: model.inlineArtSize)
            .opacity(model.inline == .hud ? 0 : 1)
            .padding(.leading, (w - model.dashboardWidth) / 2 + model.dashHeaderInset)
            .padding(.top, headerShift)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .transition(.asymmetric(
                insertion: .opacity.animation(dashContentIn),
                removal: .opacity.animation(easeOutAnim(0.1))))
        }
    }

    /// 대시보드 날짜 줄 오른쪽 끝: 지금 소리 출력 기기 기호. 누르면 기기 목록(메뉴)이 뜬다.
    /// 날짜처럼 볼륨, 밝기, 한/A 표시가 위쪽 줄에 뜨는 동안은 숨긴다.
    @ViewBuilder
    private func dashboardOutputButton(w: CGFloat) -> some View {
        if model.dashboard && !model.emojiMode && model.showsDashOutput {
            // 노치는 날짜 줄이 카메라와 같은 높이라, 이름이 카메라 자리(가운데)에 걸리지 않게 오른쪽 칸 안으로 줄인다
            let nameMax: CGFloat = model.form == .notch
                ? max(40, (model.dashboardWidth - model.notch.width) / 2 - model.dashPadH - 12 - 5 - 16 - 6) : 160
            OutputButton(symbol: model.currentOutput?.symbol ?? "speaker.wave.2", name: model.currentOutput?.name ?? "소리 출력",
                         nameMax: nameMax, size: model.inlineArtSize, action: onOutputMenu)
                .opacity(model.inline == .hud ? 0 : 1)
                .allowsHitTesting(model.inline != .hud)
                .padding(.trailing, (w - model.dashboardWidth) / 2 + model.dashHeaderInset - 4)
                .padding(.top, headerShift)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                .transition(.asymmetric(insertion: .opacity.animation(dashContentIn), removal: .opacity.animation(easeOutAnim(0.1))))
        }
    }

    /// 이모지 패널의 위쪽 줄(날짜 자리): 마우스를 올린 이모지의 이름, 없으면 "이모지"
    @ViewBuilder
    private func emojiTitle(w: CGFloat) -> some View {
        if model.dashboard && model.emojiMode {
            Text(model.emojiHover.isEmpty ? "이모지" : model.emojiHover)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.white.opacity(model.emojiHover.isEmpty ? 0.6 : 0.9))
                .lineLimit(1)
                .frame(height: model.inlineArtSize)
                .opacity(model.inline == .hud ? 0 : 1)
                .padding(.leading, (w - model.dashboardWidth) / 2 + model.dashHeaderInset)
                .padding(.top, headerShift)
                // 이름이 길어도 실제 노치(카메라) 자리에 걸리지 않게. 아일랜드는 피할 자리가 없어 대시보드 안쪽 폭까지 쓴다.
                .frame(maxWidth: model.form == .notch ? (w - model.notch.width) / 2 - 8 : w - (w - model.dashboardWidth) / 2 - model.dashPadH,
                       maxHeight: .infinity, alignment: .topLeading)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .transition(.asymmetric(
                    insertion: .opacity.animation(dashContentIn),
                    removal: .opacity.animation(easeOutAnim(0.1))))
        }
    }

    static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ko_KR")
        f.dateFormat = "M월 d일 (E)"
        return f
    }()

    /// 인라인 알림 아이콘: 음악 커버와 같은 자리·크기(위 0, 왼쪽·아래 inlineArtMargin, inlineArtSize).
    /// 이어서 오는 알림은 인라인 줄과 같은 위아래 교체 전환을 쓴다.
    @ViewBuilder
    private func inlineNotiIcon(w: CGFloat, inlineW: CGFloat) -> some View {
        if !model.dashboard && model.inline == .notification, let item = model.item {
            // 아일랜드: 알약 끝 반원과 동심원인 작은 원형 아이콘(반원의 중심에 둔다)
            let island = model.form == .island
            let size = island ? model.islandIcon : model.inlineArtSize
            SenderIcon(item: NotiPrivacy.apply(item, inline: true), size: size, fillAppIcon: true, circle: island)
                .padding(.leading, (w - inlineW) / 2 + (island ? model.islandSideInset : model.inlineArtMargin))
                .padding(.top, island ? model.islandIconInset - model.inlineTop : 0)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .id(model.seq)
                .transition(Self.swap)
        }
    }

    /// 입력 소스(한/A) 표시: 지구본은 노치 왼쪽 가장자리, 한/A 탭은 오른쪽 가장자리에서 inlineArtMargin만큼 띄운다.
    /// 뜰 때마다 새로 끼워 넣으면 새 뷰는 처음부터 최종 자리에 놓여(노치가 넓어지는 동안 가장자리를 따라가지 않고
    /// 가려진 채 드러나고), 위아래 이동 전환 중에는 글자와 원이 어긋나 보였다. 그래서 늘 그려 두고 투명도만 바꾼다.
    /// 그러면 노치 폭이 바뀔 때 가장자리에 붙어 함께 움직인다.
    @ViewBuilder
    private func inlineInputHUD(w: CGFloat, inlineW: CGFloat) -> some View {
        let active = model.inline == .hud && model.hud.kind == .input
        // 대시보드가 열려 있으면 대시보드 폭 양 끝에 둔다(지구본은 왼쪽 끝, 한/A는 오른쪽 끝)
        let span = model.dashboard ? model.dashboardWidth : inlineW
        let edge = (w - span) / 2 + headerEdge
        ZStack {
            Image(systemName: "globe")
                .font(.system(size: model.inlineIconSize, weight: .semibold))
                .frame(width: model.inlineArtSize, height: model.inlineArtSize)
                .padding(.leading, edge)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            InputSegments(selected: model.inputGlyph, segment: model.inputSegment, height: model.inlineArtSize)
                .padding(.trailing, edge)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
        }
        .foregroundStyle(Color.white)
        .padding(.top, headerShift)
        .opacity(active ? 1 : 0)
        .allowsHitTesting(false)
    }

    /// 집중 모드(방해금지) 표시: 왼쪽은 그 모드의 아이콘(방해금지는 달), 오른쪽은 "켬"/"끔".
    /// 켜지면 아이콘이 집중 모드 색(인디고)으로, 꺼지면 흐린 흰색으로 바뀐다. 한/A 표시처럼 늘 그려 두고 투명도만 바꾼다.
    /// 대시보드가 열려 있으면 대시보드 폭 양 끝에 둔다.
    @ViewBuilder
    private func inlineFocusHUD(w: CGFloat, inlineW: CGFloat) -> some View {
        let active = model.inline == .hud && model.hud.kind == .focus
        let st = model.focusHUD
        let span = model.dashboard ? model.dashboardWidth : inlineW
        let edge = (w - span) / 2 + headerEdge
        let indigo = Color(red: 0.369, green: 0.361, blue: 0.902)   // systemIndigo 어두운 모드 #5E5CE6
        ZStack {
            Image(systemName: st.symbol.isEmpty ? "moon.fill" : st.symbol)
                .font(.system(size: model.inlineIconSize, weight: .semibold))
                .foregroundStyle(st.focusOn ? indigo : Color.white.opacity(0.45))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: model.inlineArtSize, height: model.inlineArtSize)
                .padding(.leading, edge)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            Text(st.focusOn ? "켬" : "끔")
                .font(.system(size: model.inlineIconSize, weight: .semibold))
                .foregroundStyle(Color.white.opacity(st.focusOn ? 1 : 0.6))
                .contentTransition(.opacity)
                .frame(width: model.inlineArtSize, height: model.inlineArtSize)
                .padding(.trailing, edge)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
        }
        .padding(.top, headerShift)
        .opacity(active ? 1 : 0)
        .allowsHitTesting(false)
    }

    /// 디스코드 보이스 표시: 왼쪽은 디스코드 아이콘, 오른쪽은 마이크와 헤드셋(음소거면 빨간색에 사선).
    /// 다른 인라인 표시처럼 늘 그려 두고 투명도만 바꿔, 노치가 펼쳐질 때 가장자리를 따라 움직이게 한다.
    @ViewBuilder
    private func inlineVoice(w: CGFloat, inlineW: CGFloat) -> some View {
        let active = !model.dashboard && (model.inline == .voice || model.voiceLayout)
        let island = model.form == .island
        // 아일랜드: 디스코드 아이콘과 마이크·헤드셋을 작은 원형 칸에 두고, 양 끝 칸을 알약 끝 반원의 중심에 둔다(동심원)
        let slot = island ? model.islandIcon : model.inlineArtSize
        let edge = (w - inlineW) / 2 + (island ? model.islandSideInset : model.inlineArtMargin)
        let down = island ? model.islandIconInset - model.inlineTop : 0
        let symbol = island ? Island.symbolSize(height: model.notch.height) : model.inlineIconSize
        let v = model.voice
        ZStack {
            // 음악과 함께일 때는 왼쪽에 커버와 파형이 있으므로 디스코드 아이콘은 숨긴다
            Image(nsImage: appIcon("com.hnc.Discord"))
                .resizable()
                .frame(width: slot / 0.85 * (island ? 1.12 : 1), height: slot / 0.85 * (island ? 1.12 : 1))   // 아이콘 둘레 여백만큼 키움
                .frame(width: slot, height: slot)
                .clipShape(island ? AnyShape(SenderIcon.islandClip(slot)) : AnyShape(Rectangle()))   // 알약 끝과 같은 곡선
                .padding(.leading, edge)
                .padding(.top, down)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .opacity(model.inline == .voice ? 1 : 0)
            HStack(spacing: island ? Island.iconGap : 0) {
                VoiceIcon(symbol: v.muted ? "mic.slash.fill" : "mic.fill", off: v.muted, slash: false, size: symbol)
                    .frame(width: slot, height: slot)
                VoiceIcon(symbol: "headphones", off: v.deafened, slash: v.deafened, size: symbol)
                    .frame(width: slot, height: slot)
            }
            .padding(.trailing, edge)
            .padding(.top, down)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
        }
        .opacity(active ? 1 : 0)
        .allowsHitTesting(false)
    }

    /// 노치가 없는 화면의 가운데 정보: 음악이면 제목, 디스코드 통화면 누적 시간, 둘 다면 제목과 시간.
    /// 인라인은 화면 가운데에 놓이므로 오버레이 전체 폭의 가운데에 둔다. 가운데 폭은 컨트롤러가 내용에 맞춰 넓혀 둔다.
    @ViewBuilder
    private func inlineCenterInfo() -> some View {
        let k = model.inline
        let active = !model.dashboard && model.showsCenterInfo && (k == .music || k == .voice || k == .musicVoice)
        // 아일랜드의 음악 제목은 islandTitle이 그린다(곡 정보 제목과 하나로 이어 움직이게)
        let showTitle = (k == .music || k == .musicVoice) && !model.music.title.isEmpty && model.form == .notch
        let showTime = k == .voice || (k == .musicVoice && model.form == .notch)   // 아일랜드는 통화 시간을 빼고 사이드 캡슐에 마이크·헤드셋만
        HStack(spacing: model.centerInfoGap) {
            if showTitle {
                Text(model.music.title)
                    .font(.system(size: model.inlineTextSize, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: model.centerTitleLimit)
                    .fixedSize()   // 글자 본래 폭(최대 centerTitleLimit)만 차지하게: 남는 폭으로 늘어나지 않게 한다
                    // 제목이 바뀔 때 이전 제목과 새 제목을 겹쳐 흐리게 바꾸지 않고 바로 바꾼다(겹치면 두 제목이 엉켜 보인다)
                    .contentTransition(.identity)
            }
            if showTime && active && model.panelOnScreen {
                CallTimer(since: model.voice.since, size: model.inlineTextSize)
            }
        }
        .frame(height: model.inlineArtSize)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .opacity(active ? 1 : 0)
        // 사라질 때는 바로(0.08초) 흐려져, 곡 정보로 바뀌는 동안 이전 제목과 시간이 겹쳐 남지 않게 한다
        .animation(easeOutAnim(active ? 0.25 : 0.08), value: active)
        .allowsHitTesting(false)
    }

    /// 볼륨·밝기 표시: 아이콘은 음악 커버·알림 아이콘과 같은 28pt 칸(노치 왼쪽 가장자리에서 inlineArtMargin),
    /// 막대는 노치 오른쪽 칸에서 노치 쪽 간격 musicInnerGap부터 오른쪽 여백 20pt까지, 높이는 아이콘 중심(위에서 14pt).
    /// 한/A 표시와 같은 이유로 늘 그려 두고 투명도만 바꿔, 노치가 넓어지는 동안 가장자리에 붙어 움직이게 한다.
    /// 볼륨과 밝기는 각각 따로 그려, 서로 바뀔 때는 막대가 이어 움직이지 않고 교차해 바뀐다.
    @ViewBuilder
    private func inlineLevelHUD(_ kind: HUDKind, w: CGFloat, inlineW: CGFloat) -> some View {
        let active = model.inline == .hud && model.hud.kind == kind
        let st = model.levelState(kind)
        let m = model.inlineArtMargin
        // 대시보드가 열려 있으면 패널 폭이 그대로라 따라갈 가장자리가 없다. 그때는 처음부터 대시보드 폭 기준 최종 자리에
        // 두어, 뜰 때 안쪽(음악 인라인 폭 기준 자리)에서 바깥으로 미끄러지며 나타나지 않게 한다.
        let span = model.dashboard ? model.dashboardWidth : inlineW
        let wing = (span - model.notch.width) / 2
        let edge = (w - span) / 2 + headerEdge
        // 막대 오른쪽 끝은 노치 가장자리에서 barTrailing만큼 띄운다(아이콘 쪽 바깥 여백 10pt보다 넉넉하게)
        let islandDash = model.form == .island && model.dashboard
        let barTrailing = islandDash ? model.dashHeaderInset : model.levelBarTrailing
        let barW: CGFloat = {
            if model.form == .notch { return max(wing - model.musicInnerGap - barTrailing, 0) }
            // 아일랜드 대시보드: 노치처럼 오른쪽 절반. 인라인: 가운데에 피할 자리가 없어 아이콘 오른쪽부터 끝까지.
            if islandDash { return max(span / 2 - barTrailing, 0) }
            return max(span - m - model.inlineArtSize - model.musicInnerGap - barTrailing, 0)
        }()
        ZStack {
            // 음소거·해제나 볼륨 단계에 따라 아이콘이 바뀔 때 SF Symbols 교체 효과를 건다.
            // 애니메이션은 여기서 따로 걸지 않고 컨트롤러가 건다(따로 걸면 노치가 펼쳐지는 동안 자리가 어긋난다).
            // 볼륨은 물결 3개짜리 스피커 하나를 두고 볼륨만큼 물결을 그린다(variable draw). 예전처럼 물결 1·2·3개 아이콘을
            // 바꿔 끼우면 단계를 넘나들 때 아이콘 전체가 사라졌다 다시 생기는 것처럼 보였다.
            // 음소거·0일 때만 다른 아이콘(스피커에 사선)으로 바꿔 끼운다.
            Image(systemName: hudSymbol(st), variableValue: hudVariable(st))
                .symbolVariableValueMode(.draw)
                .font(.system(size: model.inlineIconSize, weight: .semibold))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: model.inlineArtSize, height: model.inlineArtSize)
                .padding(.leading, edge)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            // 음소거하면 막대를 0으로 떨어뜨리지 않고 원래 볼륨 자리에서 흐리게 한다(볼륨 값은 유지된다는 뜻)
            // 막대 색: iOS 제어 센터처럼 밝기는 노랑(systemYellow 어두운 모드 #FFD60A), 볼륨은 하늘색(systemCyan 어두운 모드 #64D2FF)
            LevelBar(level: CGFloat(st.level),
                     color: kind == .brightness ? Color(red: 1, green: 0.839, blue: 0.039) : Color(red: 0.392, green: 0.824, blue: 1),
                     dimmed: st.muted)
                .frame(width: barW, height: model.inlineArtSize)
                .padding(.trailing, (w - span) / 2 + barTrailing)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
        }
        .foregroundStyle(Color.white)
        .padding(.top, headerShift)
        .opacity(active ? 1 : 0)
        .allowsHitTesting(false)
    }

    // MARK: 인라인 한 줄

    @ViewBuilder
    private var inlineRow: some View {
        switch model.inline {
        case .none:
            Color.clear
        case .notification:
            // 아이콘 자리만 비워 둔다(아이콘은 inlineNotiIcon이 음악 커버와 같은 자리에 그린다).
            // 바깥 여백은 음악과 같은 inlineArtMargin, 노치 쪽 간격은 musicInnerGap.
            // 글자는 아이콘 중심 높이에 맞추려고 위에서 아이콘 높이만큼의 줄 안에서 가운데 정렬한다.
            if model.item != nil, model.form == .island {
                // 아일랜드: 가운데에 피할 자리가 없어 아이콘, 보낸 사람, 본문을 한 줄로 잇는다(본문은 오른쪽 끝에 붙인다)
                HStack(spacing: 0) {
                    Text(model.displayTitle)
                        .font(.system(size: model.inlineTextSize, weight: .semibold))
                        .lineLimit(1)
                        .layoutPriority(1)
                    Spacer(minLength: Island.textGap)
                    Text(model.displayBody)
                        .font(.system(size: model.inlineTextSize))
                        .foregroundStyle(Color.white.opacity(0.85))
                        .lineLimit(1)
                }
                .padding(.leading, model.islandSideInset + model.islandIcon + model.musicInnerGap)
                .padding(.trailing, Island.textEdge(height: model.notch.height))
                .frame(height: model.inlineArtSize)
                .padding(.top, model.inlineTop)
                .frame(maxHeight: .infinity, alignment: .top)
            } else if model.item != nil {
                let m = model.inlineArtMargin
                wings(outerLeading: m, outerTrailing: m, inner: model.musicInnerGap) {
                    Color.clear.frame(width: model.inlineArtSize, height: 1)
                    Text(model.displayTitle)
                        .font(.system(size: model.inlineTextSize, weight: .semibold))
                        .lineLimit(1)
                } right: {
                    // 메시지는 오른쪽 칸의 바깥쪽(오른쪽 끝)에 붙인다
                    Text(model.displayBody)
                        .font(.system(size: model.inlineTextSize))
                        .foregroundStyle(Color.white.opacity(0.85))
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
                .frame(height: model.inlineArtSize)
                .padding(.top, model.inlineTop)
                .frame(maxHeight: .infinity, alignment: .top)
            }
        case .music, .musicVoice:
            // 앨범 커버와 파형은 sharedArtwork, inlineWaveform이, 마이크·헤드셋은 inlineVoice가 정해진 자리에 그리므로 비워 둔다.
            Color.clear
        case .trackInfo:
            // 제목·가수는 trackInfoTexts가 따로 그린다(노치 쪽에서 좌우로 나오고 들어가는 전환을 위해)
            Color.clear
        case .hud, .voice:
            // 볼륨·밝기, 한/A, 디스코드 보이스 표시는 각각의 오버레이(inlineLevelHUD 등)가 노치 가장자리에 붙여 따로 그린다
            Color.clear
        }
    }

    private func hudSymbol(_ st: HUDState) -> String {
        let l = st.level
        switch st.kind {
        case .brightness: return l < 0.4 ? "sun.min.fill" : "sun.max.fill"
        case .input: return "globe"
        case .focus: return st.symbol
        case .volume:
            if st.muted || l == 0 { return "speaker.slash.fill" }
            return "speaker.wave.3.fill"
        }
    }

    /// 물결을 얼마나 그릴지(0~1). 볼륨 아이콘에만 쓴다.
    private func hudVariable(_ st: HUDState) -> Double? {
        guard st.kind == .volume, !st.muted, st.level > 0 else { return nil }
        return Double(st.level)
    }

    /// 노치 왼쪽 칸 | 노치 자리 | 오른쪽 칸. 양쪽 칸 폭은 같다(model.wing).
    /// outerLeading/outerTrailing: 노치 모양 바깥 가장자리에서 내용까지의 여백
    /// inner: 노치 쪽 간격(왼쪽 칸의 오른쪽, 오른쪽 칸의 왼쪽)
    private func wings<L: View, R: View>(outerLeading: CGFloat = 16, outerTrailing: CGFloat = 18, inner: CGFloat = 10,
                                         @ViewBuilder _ left: () -> L, @ViewBuilder right: () -> R) -> some View {
        HStack(spacing: 0) {
            HStack(spacing: model.musicInnerGap) { left() }   // 아이콘과 보낸 사람 사이
                .padding(.leading, outerLeading)
                .padding(.trailing, inner)
                .frame(width: model.wing, alignment: .leading)
            Color.clear.frame(width: model.notch.width)
            HStack(spacing: 0) { right() }
                .padding(.leading, inner)
                .padding(.trailing, outerTrailing)
                .frame(width: model.wing, alignment: .leading)
        }
    }
}

// MARK: - 작은 부품

/// 프로필 사진이 있으면 원형 사진에 작은 앱 아이콘 배지를, 없으면 앱 아이콘을 보여 준다.
struct SenderIcon: View {
    let item: NotiItem
    let size: CGFloat
    /// macOS 앱 아이콘 그림에는 둘레에 투명한 여백(실측 약 15%)이 있다. true면 그만큼 키워 그려서
    /// 보이는 아이콘 모양이 size를 꽉 채우게 한다(인라인 알림에서 음악 커버와 같은 크기로 보이게).
    var fillAppIcon = false
    /// 아일랜드: 알약 끝과 같은 곡선으로 잘라 동심원이 되게 한다. 알약 끝은 정확한 반원이 아니라 부드러운 모서리
    /// (NotchShape.smoothing)라, 원으로 자르면 간격이 고르지 않아 보였다(2026-12-06). 같은 모양을 줄인 것으로 자른다.
    var circle = false
    static func islandClip(_ size: CGFloat) -> NotchShape { NotchShape(top: 0, bottom: size / 2, island: true) }

    var body: some View {
        if let avatar = item.avatar {
            Image(nsImage: avatar)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(width: size, height: size)
                .clipShape(circle ? AnyShape(Self.islandClip(size)) : AnyShape(Circle()))
                .overlay(alignment: .bottomTrailing) {
                    Image(nsImage: item.icon)
                        .resizable()
                        .frame(width: size / 2, height: size / 2)
                        .offset(x: size * 0.14, y: size * 0.14)
                }
        } else {
            let drawn = fillAppIcon ? size / 0.85 : size
            Image(nsImage: item.icon)
                .resizable()
                .frame(width: circle ? drawn * 1.12 : drawn, height: circle ? drawn * 1.12 : drawn)   // 원으로 자르면 모서리 여백이 없어 조금 더 키운다
                .frame(width: size, height: size)
                .clipShape(circle ? AnyShape(Self.islandClip(size)) : AnyShape(Rectangle()))
        }
    }
}

/// 앨범 아트. 없으면 재생 중인 앱의 아이콘.
struct Artwork: View {
    let music: MusicState
    let size: CGFloat
    let corner: CGFloat

    /// 보여 줄 그림: 앨범 커버, 없으면 재생 앱 아이콘, 그것도 없으면 음표 기호
    private var picture: NSImage {
        if let art = music.artwork { return art }
        if !music.bundle.isEmpty { return appIcon(music.bundle) }
        return NSImage(systemSymbolName: "music.note", accessibilityDescription: nil) ?? NSImage()
    }

    /// 이미지 뷰 하나에 그림만 바꿔 넣는다. 그림 종류마다 다른 뷰로 갈아 끼우면, 곡이 바뀌어 커버가 잠깐 없어질 때
    /// 새로 생긴 뷰가 애니메이션 없이 최종 위치에 바로 놓여서 노치가 넓어지는 동안 커버만 먼저 가 있는 것처럼 보였다.
    var body: some View {
        Image(nsImage: picture)
            .resizable()
            .aspectRatio(contentMode: .fill)
            .frame(width: size, height: size)
        .clipShape(SmoothRect(radius: corner))   // 노치와 같은 정도의 부드러운 모서리
        // 어두운 커버가 검은 노치 배경에 묻히지 않도록 옅은 테두리(1픽셀, 흰색 26%)로 윤곽을 잡는다
        .overlay(SmoothRect(radius: corner).stroke(Color.white.opacity(0.26), lineWidth: 0.5))
    }
}

/// 네 모서리가 NotchShape와 같은 정도(smoothing, pull)로 부드러운 사각형
struct SmoothRect: Shape {
    var radius: CGFloat
    var animatableData: CGFloat {
        get { radius }
        set { radius = newValue }
    }

    func path(in r: CGRect) -> Path {
        let k = NotchShape.pull
        let d = max(0, min(radius * NotchShape.smoothing, r.width / 2, r.height / 2))
        func corner(_ p: inout Path, from a: CGPoint, via c: CGPoint, to z: CGPoint) {
            p.addCurve(to: z,
                       control1: CGPoint(x: a.x + (c.x - a.x) * k, y: a.y + (c.y - a.y) * k),
                       control2: CGPoint(x: z.x + (c.x - z.x) * k, y: z.y + (c.y - z.y) * k))
        }
        var p = Path()
        p.move(to: CGPoint(x: r.minX + d, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - d, y: r.minY))
        corner(&p, from: CGPoint(x: r.maxX - d, y: r.minY), via: CGPoint(x: r.maxX, y: r.minY), to: CGPoint(x: r.maxX, y: r.minY + d))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - d))
        corner(&p, from: CGPoint(x: r.maxX, y: r.maxY - d), via: CGPoint(x: r.maxX, y: r.maxY), to: CGPoint(x: r.maxX - d, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX + d, y: r.maxY))
        corner(&p, from: CGPoint(x: r.minX + d, y: r.maxY), via: CGPoint(x: r.minX, y: r.maxY), to: CGPoint(x: r.minX, y: r.maxY - d))
        p.addLine(to: CGPoint(x: r.minX, y: r.minY + d))
        corner(&p, from: CGPoint(x: r.minX, y: r.minY + d), via: CGPoint(x: r.minX, y: r.minY), to: CGPoint(x: r.minX + d, y: r.minY))
        p.closeSubpath()
        return p
    }
}

/// 스포티파이 소리의 대역별 세기(0~1, 낮은음 → 높은음 5개). AudioLevelTap이 초당 약 30번 갱신한다.
/// 소리 세기. 화면을 다시 그리게 하지 않는 보통 클래스다: 파형은 자기 TimelineView가 그릴 때마다
/// 이 값을 읽는다(초당 15번). (예전엔 @Published라 값이 들어올 때마다 따로 다시 그려, 타임라인과 합쳐 초당 수십 번 그렸다)
final class AudioLevels {
    /// 화면마다 노치가 있어도 소리 세기는 하나를 함께 쓴다
    static let shared = AudioLevels()
    var values: [Float] = []
    /// 마지막으로 값을 받은 시각. 0.5초 넘게 안 오면 소리를 못 받는 것으로 본다.
    var updated = Date.distantPast
    var live: Bool { Date().timeIntervalSince(updated) < 0.5 && values.count == 5 }
}

/// 파형 막대 다섯 개. 스포티파이 소리를 받으면 대역별 세기를 그대로 보여 주고,
/// 못 받으면(권한 없음 등) 재생 중일 때만 임의로 움직인다.
struct MusicBars: View {
    let playing: Bool
    let levels: AudioLevels
    /// 화면에 실제로 보이는지(가려지거나 화면이 꺼지면 멈춘다)
    var onScreen = true
    /// 앨범 커버 색조
    var tint: Color = .white
    /// 막대가 놓이는 정사각 영역의 한 변(pt, 앨범 커버와 같은 크기). 막대 묶음은 영역 가운데에 놓이고 세로 가운데를 기준으로 위아래로 자란다.
    var box: CGFloat = 28
    /// 막대 폭, 묶음 폭, 최대 높이는 모두 영역 크기에 비례한다(2026-12-07). 예전에는 폭 2.4pt, 높이 16pt로 고정이고
    /// 막대가 영역 끝에서 끝까지 퍼져서, 노치(28pt)에서는 넓게 퍼져 커버보다 커 보이고 아일랜드(16pt)에서는 촘촘하고
    /// 높이가 영역을 꽉 채워 서로 달라 보였다. 이제 두 곳 모두 같은 비율이고 커버보다 작은 묶음이다.
    /// 막대 폭(영역의 7%)과 막대 사이 간격(막대 폭의 1.4배). 다섯 막대 묶음 폭은 영역의 약 74%.
    private var barWidth: CGFloat { box * 0.07 }
    private let gapRatio: CGFloat = 1.4
    /// 막대가 가장 클 때의 높이(영역의 60%)
    private var barMaxHeight: CGFloat { box * 0.6 }
    @Environment(\.displayScale) private var scale

    /// i번째 막대의 높이 비율(0~1). 소리를 받으면 대역 세기, 못 받으면 재생 중일 때만 임의로 움직인다.
    private func level(_ i: Int, live: Bool, t: Double) -> Double {
        if live { return 0.18 + 0.82 * Double(levels.values[i]) }
        guard playing else { return 0.25 }
        let phase = t * (2.1 + Double(i) * 0.65) + Double(i) * 1.3
        return 0.3 + 0.7 * abs(sin(phase))
    }

    /// 막대마다 두께가 달라 보이지 않도록, 폭과 가로 위치를 화면 픽셀 단위로 맞춰 직접 그린다.
    /// (2.4pt처럼 픽셀과 안 맞는 폭을 그대로 쓰면 막대마다 픽셀 경계에 걸치는 정도가 달라 두께가 달라 보였다.)
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 15, paused: !playing || !onScreen)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            let live = levels.live
            let values: [Double] = (0..<5).map { level($0, live: live, t: t) }
            Canvas { gc, size in
                let s = max(scale, 1)
                let wPx = max(1, (barWidth * s).rounded())              // 막대 폭(픽셀, 정수)
                let gapPx = max(1, (wPx * gapRatio).rounded())          // 막대 사이 간격(픽셀, 정수: 모든 간격이 같게)
                let spanPx = wPx * 5 + gapPx * 4
                let leftPx = ((size.width * s - spanPx) / 2).rounded()  // 묶음을 영역 가운데에
                for (i, v) in values.enumerated() {
                    let xPx = leftPx + (wPx + gapPx) * CGFloat(i)       // 막대 왼쪽 위치(픽셀, 정수)
                    let h = barMaxHeight * CGFloat(v)
                    let rect = CGRect(x: xPx / s, y: (size.height - h) / 2, width: wPx / s, height: h)
                    gc.fill(Path(roundedRect: rect, cornerRadius: wPx / s / 2), with: .color(tint))
                }
            }
            .frame(width: box, height: box)
        }
    }
}

/// 애플 인텔리전스 Siri 느낌의 파형. 덩어리 세 겹을 가로로 나눠 왼쪽은 낮은음, 가운데는 중간음, 오른쪽은 높은음에
/// 맞춰 부풀린다. 겹은 빛을 더하듯(plusL) 겹친다.
///
/// SwiftUI(Canvas + TimelineView)로 그리면 프레임마다 노치 창 전체를 다시 배치·렌더링해 CPU를 많이 썼다.
/// 그래서 Core Animation 레이어 세 개(CAShapeLayer)를 직접 두고, 디스플레이 링크(초당 15번)로 모양만 바꾼다.
/// SwiftUI는 색조나 재생 상태가 바뀔 때만 관여하고, 위치·투명도 전환은 그대로 SwiftUI가 맡는다.
struct SiriWave: NSViewRepresentable {
    let playing: Bool
    let levels: AudioLevels
    /// 화면에 실제로 보이는지(가려지거나 화면이 꺼지면 멈춘다)
    var onScreen = true
    var tint: Color = .white
    var box: CGFloat = 28

    func makeNSView(context: Context) -> WaveLayerView { WaveLayerView(levels: levels) }

    func updateNSView(_ v: WaveLayerView, context: Context) {
        v.colors = Self.palette(tint)
        v.playing = playing
        v.running = playing && onScreen
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: WaveLayerView, context: Context) -> CGSize? {
        CGSize(width: box, height: box)
    }

    /// 세 겹 모두 앨범 커버 색조(tint)의 색상 그대로 쓰고, 채도만 조금씩 달리해 겹을 구분한다.
    /// 밝기도 커버 색조의 밝기를 쓴다(예전에는 1로 올려서 어두운 커버도 연한 색이 나왔다).
    /// 커버가 무채색이면 밝은 회색(밝기 0.6)으로 맞춘다. 세 겹이 빛을 더하며 겹쳐도 흰색으로 날아가지 않게 낮춘 값이다.
    static func palette(_ tint: Color) -> [NSColor] {
        let ns = NSColor(tint).usingColorSpace(.sRGB) ?? .white
        var h: CGFloat = 0, sat: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        ns.getHue(&h, saturation: &sat, brightness: &b, alpha: &a)
        if sat < 0.15 { return Array(repeating: NSColor(white: 0.6, alpha: 1), count: 3) }
        return [1.0, 0.7, 0.85].map { k in
            NSColor(hue: h, saturation: min(0.9, sat * CGFloat(k)), brightness: b, alpha: 1)
        }
    }
}

/// SiriWave의 실제 그리기. 레이어 세 개의 path만 바꾸므로 창의 다른 부분은 다시 그리지 않는다.
final class WaveLayerView: NSView {
    /// 덩어리 한 겹: 가로 중심(0~1), 퍼짐 폭, 일렁임 주기 수·속도·시작 위상
    private struct Blob {
        let center: Double; let spread: Double
        let cycles: Double; let speed: Double; let offset: Double
    }
    private let blobs = [
        Blob(center: 0.22, spread: 0.20, cycles: 1.2, speed: 3.0, offset: 0.0),    // 왼쪽: 낮은음
        Blob(center: 0.50, spread: 0.20, cycles: 1.6, speed: -4.2, offset: 1.9),   // 가운데: 중간음
        Blob(center: 0.78, spread: 0.20, cycles: 2.0, speed: 5.4, offset: 3.7),    // 오른쪽: 높은음
    ]
    /// 채움 불투명도. 흐림 번짐 겹을 뺀 만큼 0.5 → 0.7로 올렸다.
    private let fillAlpha: CGFloat = 0.7
    private let levels: AudioLevels
    private var shapes: [CAShapeLayer] = []
    private var link: CADisplayLink?

    var colors: [NSColor] = [] {
        didSet { if colors != oldValue { applyColors() } }
    }
    var playing = false
    /// 디스플레이 링크를 돌릴지(재생 중이고 화면에 보일 때)
    var running = false {
        didSet {
            guard running != oldValue else { return }
            link?.isPaused = !running
            if !running { render() }   // 멈추면 마지막(평평한) 모양으로 한 번 그려 둔다
        }
    }

    init(levels: AudioLevels) {
        self.levels = levels
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = false
        for _ in blobs {
            let s = CAShapeLayer()
            s.compositingFilter = "plusL"    // 빛을 더하듯 겹친다(SwiftUI의 plusLighter)
            s.actions = ["path": NSNull(), "fillColor": NSNull(), "bounds": NSNull(), "position": NSNull()]
            layer?.addSublayer(s)
            shapes.append(s)
        }
    }
    required init?(coder: NSCoder) { fatalError() }

    /// 마우스는 아래 SwiftUI(인라인 누르기)로 넘긴다
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        link?.invalidate(); link = nil
        guard let window else { return }
        for s in shapes { s.contentsScale = window.backingScaleFactor }
        let l = displayLink(target: self, selector: #selector(tick))
        l.preferredFrameRateRange = CAFrameRateRange(minimum: 10, maximum: 15, preferred: 15)
        l.isPaused = !running
        l.add(to: .main, forMode: .common)
        link = l
        render()
    }

    override func layout() {
        super.layout()
        CATransaction.begin(); CATransaction.setDisableActions(true)
        for s in shapes { s.frame = bounds }
        CATransaction.commit()
        render()
    }

    @objc private func tick() { render() }

    private func applyColors() {
        CATransaction.begin(); CATransaction.setDisableActions(true)
        for (i, s) in shapes.enumerated() where i < colors.count {
            s.fillColor = colors[i].withAlphaComponent(fillAlpha).cgColor
        }
        CATransaction.commit()
    }

    private func render() {
        let paths = currentPaths(in: bounds.size, t: Date().timeIntervalSinceReferenceDate)
        CATransaction.begin(); CATransaction.setDisableActions(true)
        for (i, s) in shapes.enumerated() { s.path = paths[i] }
        CATransaction.commit()
    }

    /// 데모 스냅샷(cacheDisplay)은 레이어를 찍지 못해, 화면이 아닌 곳에 그릴 때만 같은 모양을 직접 그린다.
    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current, !ctx.isDrawingToScreen else { return }
        let cg = ctx.cgContext
        cg.setBlendMode(.plusLighter)
        let paths = currentPaths(in: bounds.size, t: Date().timeIntervalSinceReferenceDate)
        for (i, p) in paths.enumerated() where i < colors.count {
            cg.addPath(p)
            cg.setFillColor(colors[i].withAlphaComponent(fillAlpha).cgColor)
            cg.fillPath()
        }
    }

    private func currentPaths(in size: CGSize, t: Double) -> [CGPath] {
        let amps = amplitudes(t)
        let mid = size.height / 2, maxA = size.height * 0.46
        return blobs.enumerated().map { i, b in path(b, width: size.width, mid: mid, amp: maxA * CGFloat(amps[i]), t: t) }
    }

    /// 세 겹(낮은음·중간음·높은음)의 세기(0~1). 소리를 받으면 대역 세기, 못 받으면 재생 중일 때만 임의로 움직인다.
    /// 멈추면 거의 평평하게.
    private func amplitudes(_ t: Double) -> [Double] {
        if levels.live {
            let v = levels.values.map(Double.init)
            let bands = [(v[0] + v[1]) / 2, v[2], (v[3] + v[4]) / 2]
            return bands.map { 0.06 + 0.94 * $0 }
        }
        guard playing else { return [0.07, 0.06, 0.05] }
        return (0..<3).map { i in 0.35 + 0.5 * abs(sin(t * (1.3 + Double(i) * 0.7) + Double(i))) }
    }

    /// 자기 구역 가운데가 볼록한 덩어리를 위아래 대칭으로 그린다.
    /// 높이 = 세기 × 가우스 모양(구역 중심) × 양 끝 가늘게(sin^0.6) × 살짝 일렁임(0.8~1.0)
    private func path(_ l: Blob, width: CGFloat, mid: CGFloat, amp: CGFloat, t: Double) -> CGPath {
        let steps = 44
        func h(_ k: Int) -> CGFloat {
            let u = Double(k) / Double(steps)
            let g = exp(-pow((u - l.center) / l.spread, 2))
            let edge = pow(sin(Double.pi * u), 0.6)
            let wobble = 0.9 + 0.1 * sin(2 * Double.pi * l.cycles * u + t * l.speed + l.offset)
            return amp * CGFloat(g * edge * wobble)
        }
        let p = CGMutablePath()
        p.move(to: CGPoint(x: 0, y: mid))
        for k in 0...steps { p.addLine(to: CGPoint(x: width * CGFloat(k) / CGFloat(steps), y: mid - h(k))) }
        for k in stride(from: steps, through: 0, by: -1) {
            p.addLine(to: CGPoint(x: width * CGFloat(k) / CGFloat(steps), y: mid + h(k)))
        }
        p.closeSubpath()
        return p
    }
}

/// 볼륨·밝기 막대
/// 한/A 세그먼트 탭(캡슐 바탕 + 원형 선택). 흰 원(고른 쪽)이 좌우로 미끄러지고 글자 색이 함께 바뀐다.
/// 상태(@State) 없이 고른 글자만 보고 그린다. 원의 이동은 글자를 바꾸는 쪽의 애니메이션을 그대로 따른다:
/// 노치가 펼쳐질 때는 노치와 같은 애니메이션 안에서, 떠 있는 동안 바뀌면 컨트롤러의 미끄러짐 곡선으로 움직인다.
/// 뷰는 늘 그려 두고 마지막 글자를 기억하므로, 다시 뜰 때 이전 글자 자리에서 새 글자 자리로 미끄러진다.
/// 한·영이 아닌 입력 소스(あ, 中 등)는 그 글자 한 칸만 보인다.
struct InputSegments: View {
    let selected: String
    let segment: CGFloat
    let height: CGFloat
    private let options = ["한", "A"]
    private let inset: CGFloat = 2

    /// 아직 입력 소스를 받기 전("")에도 같은 뷰를 유지하려고 0(한)으로 둔다
    private var target: Int? { selected.isEmpty ? 0 : options.firstIndex(of: selected) }

    var body: some View {
        if let target {
            let idx = target
            ZStack(alignment: .leading) {
                // 바깥은 캡슐, 고른 칸은 원(캡슐 안쪽에 inset만큼 띄운 지름 height - 2·inset)
                Capsule().fill(Color.white.opacity(0.14))
                Circle().fill(Color.white)
                    .frame(width: height - inset * 2, height: height - inset * 2)
                    .offset(x: (segment - (height - inset * 2)) / 2 + CGFloat(idx) * segment)
                HStack(spacing: 0) {
                    ForEach(options.indices, id: \.self) { i in
                        Text(options[i])
                            .font(.system(size: max(9, height * 0.46), weight: .semibold))   // 칸 높이에 맞춘 글자 크기(28pt 칸이면 13pt)
                            .foregroundStyle(i == idx ? Color.black : Color.white.opacity(0.55))
                            .frame(width: segment, height: height)
                    }
                }
            }
            .frame(width: segment * CGFloat(options.count), height: height)
            // 캡슐·원·글자를 한 장으로 그린다. 따로 두면 노치가 펼쳐지고 접히는 동안 글자와 도형이 서로 다른 자리에서
            // 출발해 따로 움직였다. 한 장으로 묶으면 안쪽 배치는 고정되고(원 이동만 안에서 그려진다) 전체가 하나로 움직인다.
            .drawingGroup()
        } else {
            Text(selected)
                .font(.system(size: 14, weight: .semibold))
                .frame(width: height, height: height)
        }
    }
}

struct LevelBar: View {
    let level: CGFloat
    var color: Color = .white
    /// 음소거처럼 값은 그대로 두고 꺼진 상태를 보일 때 채움을 흐리게 한다
    var dimmed = false

    var body: some View {
        // 재생바처럼 채운 부분(색)과 남은 부분(회색)을 틈을 두고 떨어진 캡슐 두 개로 그린다: <---> <----->
        // 두 캡슐 모두 막대 높이(동그라미)보다 좁아지지 않는다.
        // 최소(0)면 회색 캡슐 하나, 최대(1)면 색 캡슐 하나만 꽉 차게 남는다(틈도 없앤다).
        GeometryReader { g in
            let h = g.size.height, gap: CGFloat = 3
            let atMin = level <= 0, atMax = level >= 1
            let avail = max(g.size.width - gap, h * 2)
            let mid = h + max(0, min(1, level)) * (avail - h * 2)
            let filled: CGFloat = atMin ? 0 : (atMax ? g.size.width : mid)
            let rest: CGFloat = atMax ? 0 : (atMin ? g.size.width : avail - mid)
            HStack(spacing: atMin || atMax ? 0 : gap) {
                Capsule().fill(color)
                    .frame(width: filled)
                    .opacity(dimmed ? 0.3 : 1)
                Capsule().fill(Color.white.opacity(0.2))
                    .frame(width: rest)
            }
        }
        .frame(height: 5)
    }
}

/// 막대 채움 폭. 채움이 막대 높이보다 좁아지면 캡슐이 아니라 찌그러진 모양이 되므로,
/// 최소 폭을 막대 높이(동그라미)로 두고 나머지 길이를 비율만큼 늘린다.
func capsuleFill(_ fraction: CGFloat, width: CGFloat, height: CGFloat) -> CGFloat {
    let f = max(0, min(1, fraction))
    return height + f * max(0, width - height)
}

/// 앨범 커버의 대표 색조. 24×24로 줄인 뒤, 색상(hue)을 15도 단위 24칸으로 나눠 채도×밝기²만큼 무게를 실어 합하고,
/// 가장 무거운 칸(이웃 칸과 함께 본 값)을 고른다. 그 칸 근처(±20도) 픽셀들로만 색상·채도·밝기를 평균한다.
/// 여러 색을 통째로 평균하면 커버에 없는 색이 나와서(예: 남색 + 초록 → 청록) 가장 많이 쓰인 색을 고르는 방식이다.
/// 밝기를 제곱으로 반영하는 건, 눈에는 검정으로 보이는 아주 어두운 색(예: 짙은 청회색 옷)이 채도만 높다고 대표색이 되지
/// 않게 하려는 것이다. 고른 색이 그래도 어둡거나 흐리면 무채색(흰색)으로 처리한다.
/// 커버의 실제 느낌을 살리려고 밝기는 그대로 두되, 검은 배경에서 보이도록 최소 0.55까지만 올린다.
/// 무채색 커버이거나 커버가 없으면 흰색.
func artworkTint(_ image: NSImage?) -> Color {
    guard let image else { return .white }
    let side = 24
    var rect = NSRect(origin: .zero, size: image.size)
    guard let cg = image.cgImage(forProposedRect: &rect, context: nil, hints: nil),
          let ctx = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                              space: CGColorSpaceCreateDeviceRGB(),
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
          let data = ctx.data else { return .white }
    ctx.interpolationQuality = .medium
    ctx.draw(cg, in: CGRect(x: 0, y: 0, width: side, height: side))
    let px = data.bindMemory(to: UInt8.self, capacity: side * side * 4)

    var pixels: [(h: Double, s: Double, v: Double, w: Double)] = []
    var bins = [Double](repeating: 0, count: 24)
    for i in 0..<(side * side) {
        let c = NSColor(srgbRed: CGFloat(px[i * 4]) / 255, green: CGFloat(px[i * 4 + 1]) / 255,
                        blue: CGFloat(px[i * 4 + 2]) / 255, alpha: 1)
        var h: CGFloat = 0, s: CGFloat = 0, v: CGFloat = 0, a: CGFloat = 0
        c.getHue(&h, saturation: &s, brightness: &v, alpha: &a)
        let w = Double(s * v * v)   // 선명하고 밝은 색일수록 크게(어두운 색은 작게)
        pixels.append((Double(h), Double(s), Double(v), w))
        bins[Int(h * 24) % 24] += w
    }
    let total = bins.reduce(0, +)
    guard total > 6 else { return .white }   // 선명한 픽셀이 거의 없으면 무채색으로 본다
    // 이웃 칸과 함께 본 무게가 가장 큰 칸
    let smoothed: [Double] = (0..<24).map { i in
        let left = bins[(i + 23) % 24], right = bins[(i + 1) % 24]
        return left + bins[i] + right
    }
    let best = smoothed.indices.max { smoothed[$0] < smoothed[$1] } ?? 0
    let center = (Double(best) + 0.5) / 24
    var hx = 0.0, hy = 0.0, wSum = 0.0, sSum = 0.0, vSum = 0.0
    for p in pixels {
        var d = abs(p.h - center)
        d = min(d, 1 - d)
        guard d <= 20.0 / 360 else { continue }
        hx += cos(p.h * 2 * .pi) * p.w
        hy += sin(p.h * 2 * .pi) * p.w
        wSum += p.w
        sSum += p.s * p.w
        vSum += p.v * p.w
    }
    guard wSum > 0 else { return .white }
    // 고른 색이 어둡거나(눈에는 검정으로 보임) 흐리면 무채색으로 본다. 면적이 작아도 선명하고 밝은 색(예: 어두운
    // 커버 위의 빨간 글씨)은 그 색을 쓴다. 실측: 회색·검정 옷 커버는 청회색 밝기 0.27 → 무채색,
    // 어두운 초록 바탕에 빨간 글씨 커버는 빨강 밝기 0.49·채도 0.71 → 빨강.
    let avgS = sSum / wSum, avgV = vSum / wSum
    guard avgV >= 0.35, avgS >= 0.25 else { return .white }
    var hue = atan2(hy, hx) / (2 * .pi)
    if hue < 0 { hue += 1 }
    let sat = min(0.85, avgS * 1.05)
    let bri = max(0.55, avgV)
    return Color(hue: hue, saturation: sat, brightness: bri)
}

/// 2배 화면 기준으로 픽셀 경계(0.5pt)에 맞춘다.
func pixelRound(_ v: CGFloat, scale: CGFloat = 2) -> CGFloat { (v * scale).rounded() / scale }

func timeText(_ s: Double) -> String {
    guard s.isFinite, s >= 0 else { return "0:00" }
    let t = Int(s)
    return t >= 3600 ? String(format: "%d:%02d:%02d", t / 3600, t / 60 % 60, t % 60) : String(format: "%d:%02d", t / 60, t % 60)
}

func agoText(_ d: Date) -> String {
    let s = Int(Date().timeIntervalSince(d))
    if s < 60 { return "방금" }
    if s < 3600 { return "\(s / 60)분 전" }
    if s < 86400 { return "\(s / 3600)시간 전" }
    return "\(s / 86400)일 전"
}

// MARK: - 대시보드

/// fn 키로 여는 이모지 패널. 위에서부터 검색창, 분류 탭(최근 사용 + 8개 분류), 이모지 칸(12열, 5줄 보이고 스크롤).
/// 이모지를 누르면 지금 쓰고 있던 앱의 입력창에 들어간다. 마우스를 올린 이모지의 한국어 이름은 위쪽 줄(날짜 자리)에 보인다.
/// 탭을 바꾸면 이모지 칸이 탭 방향으로 밀려 바뀌고, 선택 표시(캡슐)도 따라 미끄러진다.
/// 칸 위·아래로 더 볼 이모지가 있으면 그쪽 가장자리에 그림자(검은 그라데이션)가 진다.
struct EmojiPickerView: View {
    @ObservedObject var model: NotchModel
    var onPick: (String) -> Void
    /// 처음 보이는 탭: 최근 사용 다음의 첫 분류(스마일리 및 사람). 2026-12-07 사용자 요청으로 최근 사용 대신 첫 분류.
    /// (--emoji-tab <id>: 데모 확인용으로 처음 탭을 고른다)
    /// (2026-12-07 상우님 요청으로 설정 → 이모지 → 처음 여는 탭에서 고른다. 기본은 얼굴(스마일리 및 사람), 최근 사용도 고를 수 있다)
    @State private var selected = optionValues("--emoji-tab").first ?? EmojiData.firstTab
    /// 탭을 오른쪽으로 옮기는 중인지(이모지 칸이 밀려 나가는 방향)
    @State private var forward = true
    @FocusState private var searchFocused: Bool
    @Namespace private var tabNS
    private let cell: CGFloat = 36
    private let columns = 12
    private let rows = 5

    private var tabs: [(id: String, symbol: String)] {
        [("recents", "clock")] + EmojiData.categories.map { ($0.id, $0.symbol) }
    }
    private var searching: Bool { !model.emojiQuery.trimmingCharacters(in: .whitespaces).isEmpty }

    private func emojis(_ id: String) -> [String] {
        id == "recents" ? EmojiData.recents : (EmojiData.categories.first { $0.id == id }?.emojis ?? [])
    }

    var body: some View {
        VStack(spacing: 10) {
            searchBar
            tabBar
            ZStack {
                // 분류마다(검색 중이면 검색 결과) 다른 뷰로 두어, 바뀔 때 밀려 들어오고 나가게 한다
                let key = searching ? "search:" + model.emojiQuery : selected
                EmojiGrid(list: searching ? EmojiData.search(model.emojiQuery) : emojis(selected),
                          empty: searching ? "검색 결과 없음" : "최근 사용한 이모지 없음",
                          cell: cell, columns: columns, rows: rows, model: model, onPick: onPick)
                    .id(key)
                    .transition(searching ? .opacity : .asymmetric(
                        insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity),
                        removal: .move(edge: forward ? .leading : .trailing).combined(with: .opacity)))
            }
            .frame(height: cell * CGFloat(rows))
            .clipped()
        }
        .padding(.horizontal, model.dashPadH)
        .padding(.top, model.dashPadTop)
        .padding(.bottom, 14)
        .onAppear {
            // 열리면 바로 검색어를 칠 수 있게 한다(패널이 키 창이 된 다음)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { searchFocused = true }
        }
    }

    private var searchBar: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.5))
            TextField("", text: $model.emojiQuery, prompt: Text("검색").foregroundStyle(Color.white.opacity(0.4)))
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .foregroundStyle(Color.white)
                .focused($searchFocused)
            if searching {
                Button { model.emojiQuery = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(Color.white.opacity(0.45))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 28)
        .background(Capsule().fill(Color.white.opacity(0.1)))
        .animation(.easeOut(duration: 0.15), value: searching)
    }

    private var tabBar: some View {
        HStack(spacing: 2) {
            ForEach(Array(tabs.enumerated()), id: \.element.id) { i, t in
                let on = !searching && selected == t.id
                Button { choose(t.id, index: i) } label: {
                    Image(systemName: t.symbol)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(on ? 1 : 0.45))
                        .frame(width: 44, height: 28)
                        .background {
                            if on {
                                Capsule().fill(Color.white.opacity(0.16))
                                    .matchedGeometryEffect(id: "tab", in: tabNS)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity)
    }

    /// 탭을 고르면: 검색어를 지우고, 먼저 방향을 정한 뒤(빠지는 칸이 그 방향을 쓰게) 다음 순간에 바꾼다
    private func choose(_ id: String, index: Int) {
        let from = tabs.firstIndex { $0.id == selected } ?? 0
        guard id != selected || searching else { return }
        forward = index >= from
        DispatchQueue.main.async {
            withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.32 * animScale)) {
                model.emojiQuery = ""
                selected = id
            }
        }
    }
}

/// 이모지 칸(스크롤). 위·아래로 더 볼 내용이 있으면 그쪽 가장자리에 그림자를 띄운다.
struct EmojiGrid: View {
    let list: [String]
    let empty: String
    let cell: CGFloat
    let columns: Int
    let rows: Int
    @ObservedObject var model: NotchModel
    var onPick: (String) -> Void
    @State private var hovered: String?
    @State private var moreAbove = false
    @State private var moreBelow = false

    private struct Edges: Equatable { var above: Bool; var below: Bool }

    var body: some View {
        if list.isEmpty {
            Text(empty)
                .font(.system(size: 12))
                .foregroundStyle(Color.white.opacity(0.5))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView(.vertical, showsIndicators: false) {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(cell), spacing: 0), count: columns), spacing: 0) {
                    ForEach(list, id: \.self) { e in
                        Text(e)
                            .font(.system(size: 22))   // 칸(36pt)에 넉넉한 크기. 🫡가 잘려 보이는 건 macOS 27.0.1 글꼴 그림 자체가 잘린 것(2026-12-07 확인)
                            .frame(width: cell, height: cell)
                            .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Color.white.opacity(hovered == e ? 0.16 : 0)))
                            .contentShape(Rectangle())
                            .onHover { inside in
                                if inside {
                                    hovered = e
                                    model.emojiHover = EmojiData.name(e) ?? ""
                                } else if hovered == e {
                                    hovered = nil
                                    model.emojiHover = ""
                                }
                            }
                            .onTapGesture { onPick(e) }
                    }
                }
                .padding(.horizontal, 4)   // 칸 밖으로 조금 튀어나오는 이모지(🫡 등)가 가장자리에서 잘리지 않게
            }
            // 처음엔 스크롤 변화가 없어 아래 알림이 오지 않으므로, 한 화면보다 많으면 아래 그림자를 먼저 켠다
            .onAppear {
                moreBelow = list.count > columns * rows
                if args.contains("--trace-emoji-scroll") { log("이모지 칸 나타남: \(list.count)개, 아래 그림자 \(moreBelow)") }
            }
            .onScrollGeometryChange(for: Edges.self) { g in
                Edges(above: g.contentOffset.y > 1,
                      below: g.contentOffset.y + g.containerSize.height < g.contentSize.height - 1)
            } action: { _, e in
                if args.contains("--trace-emoji-scroll") { log("이모지 스크롤: 위 \(e.above) 아래 \(e.below)") }
                withAnimation(.easeOut(duration: 0.15)) { moreAbove = e.above; moreBelow = e.below }
            }
            // 그림자는 스크롤 영역 위에 따로 겹친 층으로 그린다(스크롤 내용과 함께 움직이지 않게)
            .overlay {
                VStack(spacing: 0) {
                    edgeShade(top: true).opacity(moreAbove ? 1 : 0)
                    Spacer(minLength: 0)
                    edgeShade(top: false).opacity(moreBelow ? 1 : 0)
                }
                .allowsHitTesting(false)
            }
        }
    }

    /// 가장자리 그림자: 패널 바탕(검정)에서 투명으로 사라지는 띠
    private func edgeShade(top: Bool) -> some View {
        LinearGradient(colors: [Color.black.opacity(0.95), Color.black.opacity(0)],
                       startPoint: top ? .top : .bottom, endPoint: top ? .bottom : .top)
            .frame(height: 20)
            .allowsHitTesting(false)
    }
}

/// 디스코드 보이스 아이콘. 꺼진 상태(음소거)면 빨간색이고, slash면 사선을 그어 꺼졌음을 보인다(헤드셋은 사선 그림이 없다).
struct VoiceIcon: View {
    let symbol: String
    let off: Bool
    var slash = false
    /// 아이콘 글자 크기(인라인은 노치 높이에 맞춘 크기, 대시보드 카드는 13)
    var size: CGFloat = 13
    static let red = Color(red: 1, green: 0.27, blue: 0.23)   // systemRed 어두운 모드 #FF453A
    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size, weight: .semibold))
            .foregroundStyle(off ? Self.red : Color.white)
            .contentTransition(.symbolEffect(.replace))
            .overlay {
                if slash {
                    Capsule().fill(Self.red)
                        .frame(width: size >= 12 ? 2 : 1.5, height: size * 1.4)   // 기호 크기에 맞춘 사선(13pt면 18pt)
                        .rotationEffect(.degrees(-45))
                }
            }
    }
}

/// 대시보드의 디스코드 보이스 카드: 연결 상태와 마이크, 헤드셋, 연결 끊기 버튼
struct VoiceCard: View {
    let state: VoiceState
    var onAction: (VoiceAction) -> Void
    @Environment(\.cardRadius) private var cardRadius

    var body: some View {
        HStack(spacing: 12) {
            Image(nsImage: appIcon("com.hnc.Discord"))
                .resizable()
                .frame(width: 34, height: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text("음성 연결됨").font(.system(size: 14, weight: .semibold))
                Text(statusText).font(.system(size: 12)).foregroundStyle(Color.white.opacity(0.6))
            }
            Spacer(minLength: 8)
            button(state.muted ? "mic.slash.fill" : "mic.fill", on: state.muted, help: "마이크") { onAction(.toggleMute) }
            button("headphones", on: state.deafened, slash: state.deafened, help: "헤드셋") { onAction(.toggleDeafen) }
            Button { onAction(.disconnect) } label: {
                Image(systemName: "phone.down.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(VoiceIcon.red))
            }
            .buttonStyle(VoiceButtonStyle(hoverFill: Color.white.opacity(0.18)))
            .help("연결 끊기")
        }
        .padding(.horizontal, 12)
        .frame(height: 60)   // NotchModel.voiceCardHeight와 같게(옆선 홈 위치)
        .background(RoundedRectangle(cornerRadius: cardRadius, style: .continuous).fill(Color.white.opacity(0.08)))
    }

    private var statusText: String {
        let mic = state.muted ? "마이크 꺼짐" : "마이크 켜짐"
        let head = state.deafened ? "헤드셋 꺼짐" : "헤드셋 켜짐"
        return mic + ", " + head
    }

    /// 켜고 끄는 둥근 버튼: 꺼진 상태(음소거)면 빨간 바탕에 흰 아이콘
    private func button(_ symbol: String, on: Bool, slash: Bool = false, help: String,
                        action: @escaping () -> Void) -> some View {
        Button(action: action) {
            ZStack {
                Circle().fill(on ? VoiceIcon.red.opacity(0.25) : Color.white.opacity(0.12))
                VoiceIcon(symbol: symbol, off: on, slash: slash)
            }
            .frame(width: 36, height: 36)
            .contentShape(Circle())
        }
        .buttonStyle(VoiceButtonStyle(hoverFill: Color.white.opacity(0.12)))
        .help(help)
    }
}

/// 디스코드 통화 누적 시간("12:34", 한 시간이 넘으면 "1:02:03"). 1초마다 다시 그린다.
struct CallTimer: View {
    let since: Date?
    let size: CGFloat
    var body: some View {
        let start = since ?? Date()
        TimelineView(.periodic(from: start, by: 1)) { ctx in
            Text(Self.format(ctx.date.timeIntervalSince(start)))
                .font(.system(size: size, weight: .medium).monospacedDigit())
                .foregroundStyle(Color.white.opacity(0.75))
                .lineLimit(1)
        }
    }
    static func format(_ t: TimeInterval) -> String {
        let s = max(0, Int(t))
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
                         : String(format: "%d:%02d", s / 60, s % 60)
    }
}

/// 통화 카드 버튼의 호버·누름 효과: 마우스를 올리면 살짝 커지고 밝은 원이 덧씌워지며, 누르면 작아진다
struct VoiceButtonStyle: ButtonStyle {
    let hoverFill: Color
    func makeBody(configuration: Configuration) -> some View { HoverBody(configuration: configuration, hoverFill: hoverFill) }

    private struct HoverBody: View {
        let configuration: ButtonStyle.Configuration
        let hoverFill: Color
        @State private var hovering = false
        var body: some View {
            configuration.label
                .overlay(Circle().fill(hoverFill).opacity(hovering ? 1 : 0).allowsHitTesting(false))
                .scaleEffect(configuration.isPressed ? 0.9 : (hovering ? 1.08 : 1))
                .animation(.spring(response: 0.22, dampingFraction: 0.6), value: configuration.isPressed)
                .animation(.easeOut(duration: 0.15), value: hovering)
                .onHover { hovering = $0 }
        }
    }
}

struct DashboardView: View {
    @ObservedObject var model: NotchModel
    var onMusic: (MusicAction) -> Void
    var onOpenItem: (NotiItem) -> Void
    var onClearAll: () -> Void
    var onDismissItem: (NotiItem) -> Void
    var onVoice: (VoiceAction) -> Void = { _ in }
    /// 알림 목록 내용의 실제 높이(스크롤 영역 높이를 내용에 맞추려고 잰다)
    @State private var listHeight: CGFloat = 0
    /// 펼친 그룹(앱 번들 ID). 대시보드를 닫으면 사라져서 다음에 열 때는 모두 접혀 있다.
    /// (--demo-expand: 데모 확인용으로 카카오톡 그룹을 펼친 채 시작)
    @State private var expandedGroups: Set<String> = args.contains("--demo-expand") ? ["com.kakao.kakaotalkmac"] : []

    var body: some View {
        VStack(alignment: .leading, spacing: model.dashSectionGap) {   // 음악 플레이어와 알림 목록 사이(옆선 홈 위치와 같아야 한다)
            if model.music.hasTrack {
                // 아일랜드는 플레이어도 카드로 감싼다(노치는 옆선 홈으로 나누어 카드 없이 둔다)
                MusicCard(music: model.music, artSize: model.cardArtSize, tint: model.musicTint,
                          onAction: onMusic)
                    .padding(model.musicCardInset)
                    .background {
                        if model.musicCardInset > 0 {
                            RoundedRectangle(cornerRadius: model.style.cardRadius, style: .continuous).fill(Color(white: 0.08))
                        }
                    }
            }
            if model.voice.connected {
                VoiceCard(state: model.voice, onAction: onVoice)
            }
            notificationList
        }
        // 이 여백은 공유 앨범 커버의 위치 계산(sharedArtwork)과 같아야 한다
        .padding(.horizontal, model.dashPadH)
        .padding(.top, model.dashPadTop)
        .padding(.bottom, model.dashPadH)   // 아래 여백도 옆 여백과 같게(카드 모서리가 대시보드 아래 모서리와 동심원이 되게)
    }

    /// 알림 목록: 앱별 카드로 묶고(최근 알림이 온 앱 순), 패널 높이를 넘으면 목록 안에서 스크롤한다. 개수는 보여 주지 않는다.
    private var notificationList: some View {
        VStack(alignment: .leading, spacing: 8) {
            // "알림" 제목은 두지 않는다. 알림이 있을 때만 오른쪽에 "모두 지우기"를 둔다.
            if !model.notifications.isEmpty {
                HStack {
                    Spacer()
                    ClearAllButton(action: onClearAll)
                }
            }
            if model.notifications.isEmpty {
                Text("알림 없음")
                    .font(.system(size: 12))
                    .foregroundStyle(Color.white.opacity(0.5))
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity)   // 가운데 정렬
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 10) {
                        ForEach(groups(), id: \.bundle) { g in
                            NotificationGroupCard(items: g.items, expanded: expandedGroups.contains(g.bundle),
                                                  onToggle: { toggle(g.bundle) }, onOpen: onOpenItem,
                                                  onDismiss: onDismissItem)
                                .transition(.opacity.combined(with: .move(edge: .top)))
                        }
                    }
                    .background(GeometryReader { geo in
                        Color.clear.preference(key: ListHeightKey.self, value: geo.size.height)
                    })
                }
                .frame(height: min(listHeight, model.listMaxHeight(hasMusic: model.music.hasTrack)))
                // 내용 높이를 잰 뒤에 바뀌는 목록 영역 높이도 같은 곡선으로 움직여 덜컥거리지 않게 한다
                .onPreferenceChange(ListHeightKey.self) { h in withAnimation(groupAnim) { listHeight = h } }
            }
        }
    }

    private func toggle(_ bundle: String) {
        // 부드러운 감속 곡선
        withAnimation(groupAnim) {
            if expandedGroups.contains(bundle) { expandedGroups.remove(bundle) } else { expandedGroups.insert(bundle) }
        }
    }

    /// 앱별로 묶는다. 목록은 이미 최신순이라 처음 나온 순서가 곧 최근 알림이 온 앱 순서다.
    private func groups() -> [(bundle: String, items: [NotiItem])] {
        var order: [String] = []
        var byApp: [String: [NotiItem]] = [:]
        for item in model.notifications {
            let key = item.bundleID.lowercased()
            if byApp[key] == nil { order.append(key) }
            byApp[key, default: []].append(item)
        }
        return order.map { ($0, byApp[$0]!) }
    }
}

/// 소리 출력 기기 버튼: 기기 기호. 마우스를 올리면 옅은 원 배경이 생긴다.
/// 지금 출력 기기의 기호와 이름을 함께 보인다(2026-12-07 사용자 요청: 날짜 줄 오른쪽에 지금 출력 기기 표기).
/// 이름이 길면 끝을 "…"로 줄인다. 누르면 기기를 바꾸는 메뉴가 뜬다.
struct OutputButton: View {
    let symbol: String
    let name: String
    /// 이름이 쓸 수 있는 최대 폭
    var nameMax: CGFloat = 160
    let size: CGFloat
    let action: () -> Void
    @State private var hovering = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .semibold))
                    .contentTransition(.symbolEffect(.replace))
                Text(name)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: nameMax, alignment: .trailing)
                    .fixedSize(horizontal: true, vertical: false)
                    .contentTransition(.opacity)
            }
            .foregroundStyle(Color.white.opacity(hovering ? 1 : 0.8))
            .padding(.horizontal, 8)
            .frame(height: size)
            .background(Capsule().fill(Color.white.opacity(hovering ? 0.14 : 0)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help("소리 출력")
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hovering = h } }
    }
}

/// 알림 목록 "모두 지우기" 버튼. 호버하면 옅은 캡슐 배경이 생기고, 누르면 살짝 진해진다.
struct ClearAllButton: View {
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Text("모두 지우기")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Color.white.opacity(hovering ? 0.95 : 0.7))
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .contentShape(Capsule())
        }
        .buttonStyle(CapsuleHoverStyle(hovering: hovering))
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hovering = h } }
    }
}

struct CapsuleHoverStyle: ButtonStyle {
    let hovering: Bool
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(Capsule().fill(Color.white.opacity(configuration.isPressed ? 0.24 : (hovering ? 0.12 : 0))))
    }
}

/// 한 앱의 알림 묶음 카드.
/// 접힌 상태: 헤더(작은 앱 아이콘·앱 이름)와 가장 최근 알림 한 개. 알림이 더 있으면 카드 아래로 겹쳐 쌓인 얇은 층이 보인다.
/// 펼친 상태: 그 앱의 알림이 최신순으로 전부 나온다. 헤더를 누르면 다시 접힌다.
/// 위쪽 줄(앱 이름)을 누르면 펼치고 접는다. 알림을 누르면 알림 센터가 닫히며 그 앱의 묶음이 지워지고 그 앱이 열린다.
struct NotificationGroupCard: View {
    let items: [NotiItem]
    let expanded: Bool
    var onToggle: () -> Void
    var onOpen: (NotiItem) -> Void
    var onDismiss: (NotiItem) -> Void

    @Environment(\.cardRadius) private var cardRadius
    private var stackable: Bool { items.count > 1 }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let first = items.first {
                HStack(spacing: 6) {
                    Image(nsImage: first.icon)
                        .resizable()
                        .frame(width: 16, height: 16)
                    Text(first.appName)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.7))
                    Spacer()
                    if stackable {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Color.white.opacity(0.5))
                            .rotationEffect(.degrees(expanded ? 180 : 0))
                    }
                }
                .padding(.horizontal, 12)
                .padding(.top, 10)
                .padding(.bottom, 2)
                .contentShape(Rectangle())
                .onTapGesture { if stackable { onToggle() } }
            }
            ForEach(Array(items.prefix(expanded ? items.count : 1).enumerated()), id: \.element.id) { i, item in
                VStack(spacing: 0) {
                    if i > 0 {
                        Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1).padding(.leading, 58)
                    }
                    NotificationRow(item: item, onDismiss: { onDismiss(item) })
                        .contentShape(Rectangle())
                        .onTapGesture {
                            // 알림을 누르면 늘 그 앱을 연다(묶음 펼치기는 위쪽 줄, 2026-12-07 사용자 요청)
                            onOpen(item)
                        }
                }
                // 펼칠 때 새 줄은 살짝(8pt)만 내려오며 서서히 나타나고, 접을 때는 빠르게 사라진다
                .transition(.asymmetric(
                    insertion: .opacity.combined(with: .offset(y: -8)).animation(.easeOut(duration: 0.28).delay(0.06)),
                    removal: .opacity.animation(.easeIn(duration: 0.14))))
            }
        }
        // 알림 카드 배경(2026-12-07 사용자 요청으로 0.08에서 조금 밝게)
        .background(RoundedRectangle(cornerRadius: cardRadius, style: .continuous).fill(Color(white: 0.12)))
        // 접힌 그룹에 알림이 더 있으면, 카드 아래로 겹쳐 쌓인 얇은 층 두 개를 보인다
        .background(alignment: .bottom) {
            if stackable && !expanded {
                ZStack(alignment: .bottom) {
                    RoundedRectangle(cornerRadius: cardRadius - 2, style: .continuous)
                        .fill(Color(white: 0.07))
                        .frame(height: 20)
                        .padding(.horizontal, 16)
                        .offset(y: 10)
                    RoundedRectangle(cornerRadius: cardRadius - 1, style: .continuous)
                        .fill(Color(white: 0.095))
                        .frame(height: 20)
                        .padding(.horizontal, 8)
                        .offset(y: 5)
                }
                .transition(.opacity)
            }
        }
        .padding(.bottom, stackable && !expanded ? 10 : 0)
    }
}

/// 알림 한 개: 보낸 사람 아이콘(34pt), 보낸 사람(14pt), 본문(13pt, 두 줄까지), 받은 시각
struct NotificationRow: View {
    let item: NotiItem
    var onDismiss: () -> Void = {}
    /// (--demo-hover-rows: 데모 확인용으로 모든 줄을 마우스를 올린 상태로 시작)
    @State private var hovering = args.contains("--demo-hover-rows")

    var body: some View {
        // 보낸 사람, 메시지, 프로필 사진은 설정에 따라 바꿔 보인다(인라인과 같은 규칙)
        let item = NotiPrivacy.apply(self.item, inline: false)
        HStack(alignment: .top, spacing: 12) {
            SenderIcon(item: item, size: 34)
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline) {
                    Text(item.title)
                        .font(.system(size: 14, weight: .semibold))
                        .lineLimit(1)
                    Spacer(minLength: 6)
                    // 마우스를 올리면 시간 자리에 × 버튼이 나타난다. 버튼은 배치 계산에 넣지 않고 시간 글자 위에
                    // 겹쳐 그려서(overlay) 버튼이 글자보다 커도 줄 높이가 바뀌지 않는다.
                    Text(agoText(item.date))
                        .font(.system(size: 11))
                        .foregroundStyle(Color.white.opacity(0.45))
                        .opacity(hovering ? 0 : 1)
                        .overlay(alignment: .trailing) {
                            if hovering {
                                DismissButton(action: onDismiss)
                                    .transition(.opacity.combined(with: .scale(scale: 0.7)))
                            }
                        }
                }
                Text(item.body)
                    .font(.system(size: 13))
                    .foregroundStyle(Color.white.opacity(0.8))
                    .lineLimit(2)
            }
        }
        .padding(12)
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hovering = h } }
    }
}

/// 알림 한 개를 지우는 작은 × 버튼. 호버하면 배경이 진해진다.
struct DismissButton: View {
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(Color.white.opacity(0.85))
                .frame(width: 18, height: 18)
                .background(Circle().fill(Color.white.opacity(hovering ? 0.28 : 0.16)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hovering = h } }
    }
}

/// 알림 목록 내용 높이
struct ListHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

/// 음악 플레이어에서 일어나는 조작
enum MusicAction {
    case command(Int)        // MRCommand: 2 재생/일시정지, 4 다음, 5 이전
    case seek(Double)        // 재생 위치(초)로 이동
    case scrubbing(Bool)     // 재생 막대를 끄는 중인지(끄는 동안은 패널을 닫지 않는다)
}

struct MusicCard: View {
    let music: MusicState
    let artSize: CGFloat
    let tint: Color
    var onAction: (MusicAction) -> Void

    /// 구조: HStack { 앨범 커버, VStack { HStack { VStack { 제목, 가수 }, 제어 버튼 }, 재생 막대 } }
    /// 오른쪽 묶음은 앨범 커버 높이에 맞추고, 음악 정보와 제어 버튼은 위에, 재생 막대는 아래에 붙인다.
    /// 앨범 커버 자리는 비워 둔다(인라인과 함께 쓰는 공유 커버가 이 자리에 그려진다). 배경은 두지 않는다.
    var body: some View {
        HStack(spacing: 14) {
            Color.clear.frame(width: artSize, height: artSize)
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top, spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(music.title)
                            .font(.system(size: 16, weight: .semibold))
                            .lineLimit(1)
                        if !music.artist.isEmpty {
                            Text(music.artist)
                                .font(.system(size: 14))
                                .foregroundStyle(Color.white.opacity(0.6))
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                    HStack(spacing: 10) {
                        controlButton("backward.fill", 5)
                        controlButton(music.playing ? "pause.fill" : "play.fill", 2, size: 24)
                        controlButton("forward.fill", 4)
                    }
                }
                Spacer(minLength: 0)
                if music.duration > 0 {
                    ScrubBar(music: music, tint: tint, onAction: onAction)
                }
            }
            .frame(height: artSize)
        }
    }

    private func controlButton(_ symbol: String, _ command: Int, size: CGFloat = 18) -> some View {
        ControlButton(symbol: symbol, size: size) { onAction(.command(command)) }
    }
}

/// 음악 제어 버튼. 아이콘에는 SF Symbols 교체 효과만 걸고, 누름·호버 효과는 아이콘 뒤의 동그란 배경에만 건다.
/// (아이콘을 직접 줄이면 교체 효과와 겹쳐 아이콘이 두 개로 보이는 문제가 있었다.)
struct ControlButton: View {
    let symbol: String
    let size: CGFloat
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .contentTransition(.symbolEffect(.replace))
                .animation(.easeInOut(duration: 0.25), value: symbol)
                .frame(width: 34, height: 34)
                .contentShape(Circle())
        }
        .buttonStyle(ControlButtonStyle(hovering: hovering))
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hovering = h } }
    }
}

/// 호버하면 옅은 동그란 배경이 나타나고, 누르면 배경이 진해지며 살짝 작아졌다가 돌아온다.
struct ControlButtonStyle: ButtonStyle {
    let hovering: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                Circle()
                    .fill(Color.white.opacity(configuration.isPressed ? 0.24 : (hovering ? 0.12 : 0)))
                    .scaleEffect(configuration.isPressed ? 0.86 : 1)
                    .animation(.spring(response: 0.22, dampingFraction: 0.6), value: configuration.isPressed)
            )
    }
}

/// 끌어서 재생 위치를 옮기는 재생 막대(두께 8pt, 마우스를 올리거나 끄는 동안 12pt). 끄는 동안은 손가락 위치를 보여 주고,
/// 놓으면 그 위치로 이동한다.
/// 재생 중에는 0.25초마다 위치를 다시 재고 그 사이를 선형으로 이어서 끊기지 않게 움직인다.
struct ScrubBar: View {
    let music: MusicState
    let tint: Color
    var onAction: (MusicAction) -> Void
    @State private var dragPos: Double?
    @State private var hovering = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.25)) { ctx in
            let pos = dragPos ?? music.position(at: ctx.date)
            let barH: CGFloat = (hovering || dragPos != nil) ? 12 : 8
            VStack(spacing: 4) {
                GeometryReader { g in
                    let frac = music.duration > 0 ? max(0, min(1, pos / music.duration)) : 0
                    // 지난 부분(색조)과 남은 부분(회색)을 틈(gap)을 두고 따로 떨어진 캡슐 두 개로 그린다: <---> <----->
                    // 두 캡슐 모두 막대 높이보다 좁아지지 않게(동그라미) 해서 끝에서도 캡슐 모양을 유지한다.
                    let gap: CGFloat = 4
                    let avail = max(g.size.width - gap, barH * 2)
                    let played = barH + frac * (avail - barH * 2)
                    HStack(spacing: gap) {
                        Capsule().fill(tint)
                            .frame(width: played)
                        Capsule().fill(Color.white.opacity(hovering ? 0.28 : 0.2))
                            .frame(width: avail - played)
                    }
                    .frame(height: barH)
                    .frame(maxHeight: .infinity)   // 두꺼워질 때 위아래로 같이 커진다
                    // 끄는 중에는 손을 바로 따라가고, 그 밖에는 위치 변화를 부드럽게 잇는다
                    .animation(dragPos == nil ? .linear(duration: 0.25) : nil, value: frac)
                    .animation(.easeOut(duration: 0.15), value: barH)
                    .contentShape(Rectangle().inset(by: -6))   // 위아래로 6pt씩 더 잡히게
                    .onHover { hovering = $0 }
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { v in
                                if dragPos == nil { onAction(.scrubbing(true)) }
                                dragPos = max(0, min(1, v.location.x / g.size.width)) * music.duration
                            }
                            .onEnded { v in
                                let p = max(0, min(1, v.location.x / g.size.width)) * music.duration
                                onAction(.seek(p))
                                dragPos = nil
                                onAction(.scrubbing(false))
                            }
                    )
                }
                .frame(height: 12)
                HStack {
                    Text(timeText(pos))
                    Spacer()
                    Text("-" + timeText(music.duration - pos))
                }
                .font(.system(size: 10).monospacedDigit())
                .foregroundStyle(Color.white.opacity(0.5))
            }
        }
    }
}

// MARK: - 창과 제어

/// 키 창이 될 수 있는 패널(이모지 패널의 포커스를 돌려줄 때 잠깐 쓰는 보이지 않는 창)
final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

final class NotchPanel: NSPanel {
    /// 이모지 검색창에 글자를 칠 수 있게, 이모지 패널이 열려 있는 동안만 키 창(입력 포커스)이 될 수 있다.
    /// 다른 앱을 앞으로 가져오지 않는 패널이라 키 창이 돼도 쓰던 앱은 그대로 앞에 있다.
    var allowKey = false
    override var canBecomeKey: Bool { allowKey }
    override var canBecomeMain: Bool { false }
}

/// 앞에 있지 않은 창에서도 첫 클릭부터 버튼이 눌리게 한다.
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

struct ShapeSizeKey: PreferenceKey {
    static var defaultValue: CGSize = .zero
    /// 크기를 보내지 않는 다른 뷰는 기본값(0)을 내므로, 0이 아닌 값만 남긴다.
    static func reduce(value: inout CGSize, nextValue: () -> CGSize) {
        let n = nextValue()
        if n != .zero { value = n }
    }
}

final class NotchController {
    let model = NotchModel()
    private let panel: NotchPanel
    private var hovering = false
    private var notiUntil = Date.distantPast
    private var hudUntil = Date.distantPast
    private var notiWing: CGFloat = 60
    /// 지금 떠 있는 알림의 크기 규격(NotiSize)
    private(set) var notiSize = NotiSize.small
    /// 알림 인라인이 뜬 시각(몇 초 떠 있었는지 로그에 남기려고)
    private var notiShownAt: Date?
    private var refreshWork: DispatchWorkItem?
    private var closeWork: DispatchWorkItem?
    private var openWork: DispatchWorkItem?
    /// 마우스를 올린 뒤 이만큼(초) 머물러야 대시보드를 펼친다(스치듯 지나갈 때는 펼치지 않는다)
    private let openDelay: TimeInterval = 0.2
    private var listTimer: Timer?
    private var screenFrame = CGRect.zero
    /// 지금 검은 노치 모양의 크기(오목 곡선 제외). 마우스가 이 안에 있는지로 대시보드를 열고 닫는다.
    private var shapeSize = CGSize(width: 200, height: 32)
    private var mouseMonitors: [Any] = []
    /// 위쪽 오목 곡선이 양옆으로 튀어나오는 만큼 창을 더 넓힌다.
    private let earPad: CGFloat = 18   // ≥ NotchShape.earWidth(10)
    /// NotchNoti가 받은 최근 알림. 알림 기록에 반영되기 전(약 5초) 목록의 빈틈을 메운다.
    private var recent: [NotiItem] = []

    var onMusicCommand: (Int) -> Void = { _ in }
    var onMusicSeek: (Double) -> Void = { _ in }
    /// 대시보드 디스코드 보이스 카드의 버튼(마이크, 헤드셋, 연결 끊기)
    var onVoiceAction: (VoiceAction) -> Void = { _ in }
    /// 알림 센터의 오른쪽 클릭 메뉴에서 "설정…"을 골랐을 때
    var onOpenSettings: () -> Void = {}
    /// 재생 막대를 끄는 중. 이때는 마우스가 패널 밖으로 나가도 닫지 않고, 마우스를 계속 받는다.
    private var scrubbing = false
    /// 알림 센터에 남아 있는 대상 앱 알림(최신순). 읽을 수 없으면 nil.
    var listProvider: () -> [NotiItem]? = { nil }
    /// 파형이 화면에 보이는지가 바뀔 때 알린다(안 보이면 소리 탭을 끄는 데 쓴다)
    var onWaveformVisible: (Bool) -> Void = { _ in }
    private(set) var waveformVisible = false
    private var waveSub: AnyCancellable?
    /// 이 노치를 띄울 화면을 알려 준다(NotchHub가 정한다). nil이면 노치 있는 화면, 없으면 주 화면.
    var screenProvider: () -> NSScreen? = { nil }
    /// 지금 이 노치가 떠 있는 화면의 ID(디스플레이 UUID)
    private(set) var screenID = ""
    private var observers: [NSObjectProtocol] = []

    init() {
        panel = NotchPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                           backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        // 창은 크기를 바꾸지 않고 늘 최대 크기로 둔다. 마우스는 검은 모양 안에 있을 때만 받는다(mouseMoved).
        panel.ignoresMouseEvents = true
        panel.acceptsMouseMovedEvents = true
        let view = NotchView(model: model,
                             onTapInline: { [weak self] in self?.tappedInline() },
                             onShapeSize: { [weak self] in self?.shapeChanged($0) },
                             onMusic: { [weak self] in self?.handleMusic($0) },
                             onOpenItem: { [weak self] in self?.openFromList($0) },
                             onClearAll: { [weak self] in self?.clearAll() },
                             onDismissItem: { [weak self] in self?.dismiss($0) },
                             onEmoji: { [weak self] in self?.pickEmoji($0) },
                             onVoice: { [weak self] in self?.onVoiceAction($0) },
                             onOutputMenu: { [weak self] in self?.showOutputMenu() })
        panel.contentView = FirstMouseHostingView(rootView: view)
    }

    /// 노치 자리에 창을 띄워 둔다.
    /// 창 크기를 바꾸면 macOS가 한 프레임 동안 이전 내용을 커진 창의 아래쪽(화면 중간쯤)에 그리는 문제가 있어서,
    /// 창은 대시보드까지 들어가는 최대 크기로 고정하고 그 안에서 모양만 움직인다.
    func start() {
        layoutScreen()
        setPanel(fixedPanelSize())
        panel.orderFrontRegardless()
        observers.append(NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            self?.relayout()
            // 해상도를 바꾸면 메뉴 막대 창이 알림보다 늦게 새 높이로 바뀔 수 있어, 1초 뒤 한 번 더 잰다
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self?.relayout() }
        })
        if !demoMode { startMouseTracking() }
        // 소리 출력 기기: 처음 목록을 읽고, 기기가 바뀌면 다시 읽는다
        refreshOutputs()
        AudioOutput.observe { [weak self] in self?.refreshOutputs() }
        // 창이 가려지면(화면 잠금, 디스플레이 꺼짐 등) 파형 그리기를 멈춘다
        observers.append(NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification,
                                               object: panel, queue: .main) { [weak self] _ in
            guard let self else { return }
            let on = self.panel.occlusionState.contains(.visible)
            if on != self.model.panelOnScreen {
                self.model.panelOnScreen = on
                log("노치 창 \(on ? "보임" : "가려짐"): 파형 \(on ? "다시 그림" : "멈춤")")
            }
        })
        // 파형이 실제로 보이는 경우: 음악(또는 곡 정보) 인라인, 대시보드 닫힘, 창이 화면에 보임
        waveSub = Publishers.CombineLatest3(model.$inline, model.$dashboard, model.$panelOnScreen)
            .map { inline, dash, on in on && !dash && (inline == .music || inline == .trackInfo || inline == .musicVoice) }
            .removeDuplicates()
            .sink { [weak self] v in
                guard let self else { return }
                self.waveformVisible = v
                DispatchQueue.main.async { self.onWaveformVisible(v) }
            }
        log("노치 배치: 화면 \(screenFrame.size) 노치 \(model.notch) (실제 노치=\(model.hasNotch)) 창 \(panel.frame.size)")
    }

    // MARK: 마우스

    /// 마우스가 움직일 때마다 검은 모양 안에 있는지 본다. 다른 앱 위에서 움직일 때는 전역 감시로,
    /// NotchNoti 창 위에서 움직일 때는 앱 안 감시로 받는다.
    private func startMouseTracking() {
        let kinds: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged]
        if let g = NSEvent.addGlobalMonitorForEvents(matching: kinds, handler: { [weak self] _ in self?.checkMouse() }) {
            mouseMonitors.append(g)
        }
        if let l = NSEvent.addLocalMonitorForEvents(matching: kinds, handler: { [weak self] e in
            self?.checkMouse()
            return e
        }) {
            mouseMonitors.append(l)
        }
        // 알림 센터가 펼쳐져 있을 때 두 손가락 탭(오른쪽 클릭)하면 설정과 종료 메뉴를 띄운다(2026-12-07 상우님 요청).
        // 노치 창이 마우스를 받는 동안(모양 안)에만 이 창으로 오므로, 모양 밖의 오른쪽 클릭에는 반응하지 않는다.
        if let r = NSEvent.addLocalMonitorForEvents(matching: [.rightMouseDown], handler: { [weak self] e in
            guard let self, e.window === self.panel, self.model.dashboard, !self.model.emojiMode, !self.outputMenuOpen else { return e }
            self.showAppMenu()
            return nil
        }) {
            mouseMonitors.append(r)
        }
    }

    /// 알림 센터의 오른쪽 클릭 메뉴: 설정…, NotchNoti 종료. 메뉴가 떠 있는 동안은 마우스가 모양 밖으로 나가도 닫지 않는다.
    func showAppMenu() {
        guard let view = panel.contentView else { return }
        let menu = NSMenu()
        menuTargets = []
        func add(_ title: String, symbol: String, key: String = "", _ run: @escaping () -> Void) {
            let target = MenuAction(run)
            menuTargets.append(target)
            let item = NSMenuItem(title: title, action: #selector(MenuAction.fire), keyEquivalent: key)
            item.target = target
            item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            menu.addItem(item)
        }
        add("설정…", symbol: "gearshape", key: ",") { [weak self] in self?.onOpenSettings() }
        menu.addItem(.separator())
        add("NotchNoti 종료", symbol: "power", key: "q") { NSApp.terminate(nil) }
        log("알림 센터: 오른쪽 클릭 메뉴")
        let at = view.convert(panel.mouseLocationOutsideOfEventStream, from: nil)
        outputMenuOpen = true
        menu.popUp(positioning: nil, at: at, in: view)   // 메뉴가 닫힐 때까지 여기서 기다린다
        outputMenuOpen = false
        checkMouse()
    }

    private func shapeChanged(_ size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }
        if abs(size.height - shapeSize.height) > 1 || abs(size.width - shapeSize.width) > 1 {
            log("모양 크기: \(Int(size.width))×\(Int(size.height)) (대시보드=\(model.dashboard))")
        }
        shapeSize = size
        if !demoMode { checkMouse() }   // 마우스가 가만히 있어도 모양이 커지거나 줄면 다시 판정한다
    }

    /// 검은 모양(위쪽 오목 곡선 폭 10pt 포함)이 화면에서 차지하는 영역.
    /// 아일랜드는 모양 위 여백(topGap)까지 넣어, 마우스를 화면 맨 위로 밀어 올려도 안에 있는 것으로 본다.
    private func shapeRect() -> CGRect {
        let ear = NotchShape.earWidth(10)   // 대시보드일 때 가장 큰 위쪽 곡선 폭
        let gap = model.style.topGap
        // 아일랜드 사이드 캡슐이 떠 있으면 그 자리(오른쪽)까지 넣는다
        let side = model.sideCapsuleShown ? Island.splitGap + model.sideCapsuleWidth : 0
        return CGRect(x: screenFrame.midX - shapeSize.width / 2 - ear, y: screenFrame.maxY - gap - shapeSize.height,
                      width: shapeSize.width + ear * 2 + side, height: shapeSize.height + gap)
    }

    private func checkMouse() {
        let p = NSEvent.mouseLocation
        let r = shapeRect()
        // 화면 맨 위 줄도 포함되게 윗변은 1pt 여유를 둔다
        var inside = p.x >= r.minX - 2 && p.x <= r.maxX + 2 && p.y >= r.minY - 2 && p.y <= r.maxY + 1
        // 전체 화면에서는 마우스를 올려도 반응하지 않는다(메뉴 막대를 보려고 화면 위로 올릴 때 알림 센터가 열리지 않게).
        // 알림이 떠 있거나 알림 센터가 열려 있으면 평소처럼 누르고 볼 수 있게 둔다.
        if model.fullscreen && model.inline != .notification && !model.dashboard { inside = false }
        if scrubbing || outputMenuOpen { return }   // 끄는 중이나 출력 기기 메뉴가 떠 있는 동안은 창이 마우스를 계속 받아야 한다
        panel.ignoresMouseEvents = !inside
        if inside != hovering { hovered(inside) }
    }

    private func handleMusic(_ action: MusicAction) {
        switch action {
        case .command(let c):
            if c == 2 {
                // 재생/일시정지는 아이콘이 바로 바뀌도록 먼저 반영한다(곧 도우미가 실제 상태를 알려 준다).
                var m = model.music
                m.elapsed = m.position(at: Date())
                m.timestamp = Date()
                m.playing.toggle()
                m.rate = m.playing ? 1 : 0
                model.music = m
            }
            onMusicCommand(c)
        case .seek(let seconds):
            // 도우미가 새 위치를 알려 주기 전까지 막대가 되돌아가 보이지 않게 먼저 반영해 둔다.
            model.music.elapsed = seconds
            model.music.timestamp = Date()
            onMusicSeek(seconds)
        case .scrubbing(let on):
            scrubbing = on
            if !on { checkMouse() }   // 놓은 자리가 패널 밖이면 이제 닫는다
        }
    }

    private func layoutScreen() {
        let screen = screenProvider() ?? ScreenInfo.builtinOrMain()
        // --fake-no-notch: 노치가 없는 화면(외장 모니터)처럼 그려 본다(확인용)
        if !args.contains("--fake-no-notch"), screen.safeAreaInsets.top > 0,
           let l = screen.auxiliaryTopLeftArea, let r = screen.auxiliaryTopRightArea {
            model.notch = CGSize(width: screen.frame.width - l.width - r.width, height: screen.safeAreaInsets.top)
            model.hasNotch = true
        } else {
            // 노치가 없는 화면(외장 모니터 등): 아일랜드 체계. 메뉴 막대 안에 위아래로 Island.gap씩 띄운 알약이고,
            // 빈 알약의 폭은 높이에 비례한다. 인라인 내용은 inlineArtSize, inlineTop이 알약 높이에 맞춰 줄어든다.
            // 실제 메뉴 막대 창의 높이(없으면 24pt: macOS 26 이후 노치 없는 화면의 기본 메뉴 막대 높이)
            var bar = ScreenInfo.menuBarHeight(screen) ?? 24
            if let v = optionValues("--fake-menubar").first.flatMap(Double.init) { bar = v }   // 확인용: 외장 모니터 메뉴 막대 높이 흉내
            let h = Island.height(menuBar: bar)
            model.notch = CGSize(width: Island.idleWidth(height: h), height: h)
            model.hasNotch = false
        }
        screenFrame = screen.frame
        screenID = ScreenInfo.id(screen)
        // 대시보드는 화면 아래로 넘치지 않게: 화면 높이 − 노치(알약)와 위 여백 − 아래 여유 40pt, 최대 540pt
        let room = screen.frame.height - model.notch.height - model.style.topGap - model.dashHeaderExtra - 40
        model.dashboardMaxHeight = max(200, min(540, room))
    }

    /// 화면이 바뀌었을 때(연결·해제, NotchHub가 다른 화면을 고름) 그 화면 위쪽 가운데로 옮긴다
    func relayout() {
        let before = screenID
        layoutScreen()
        setPanel(fixedPanelSize())
        if before != screenID, !before.isEmpty { log("노치 화면 옮김: \(ScreenInfo.name(screenID))") }
        log("노치 배치(\(ScreenInfo.name(screenID))): 노치 \(Int(model.notch.width))×\(Int(model.notch.height)) 실제 노치=\(model.hasNotch)")
        // 위치 점검용(2026-12-07: 메뉴 막대 아이콘을 시스템 설정에서 끄면 아일랜드가 밀려 뜬다는 제보): 화면, 창 자리, 메뉴 막대 창 높이
        let sf = screenFrame, pf = panel.frame
        log("노치 자리: 화면 x\(Int(sf.minX)) y\(Int(sf.minY)) \(Int(sf.width))×\(Int(sf.height)), 창 x\(Int(pf.minX)) y\(Int(pf.minY)) \(Int(pf.width))×\(Int(pf.height)), 메뉴 막대 창 \(ScreenInfo.screen(withID: screenID).flatMap { ScreenInfo.menuBarWindowHeight($0) }.map { "\(Int($0))pt" } ?? "없음")")
    }

    /// 이 노치를 없앤다(모든 화면 표시에서 화면이 빠지거나 표시 방식을 바꿀 때)
    func stop() {
        closeEmoji()
        mouseMonitors.forEach { NSEvent.removeMonitor($0) }
        mouseMonitors.removeAll()
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        observers.removeAll()
        listTimer?.invalidate()
        refreshWork?.cancel(); closeWork?.cancel(); openWork?.cancel()
        waveSub?.cancel()
        panel.orderOut(nil)
    }

    // MARK: 알림

    func show(_ item: NotiItem) {
        recent.insert(item, at: 0)
        if recent.count > 30 { recent.removeLast(recent.count - 30) }
        // 볼륨, 밝기, 한/A 표시가 떠 있으면 그것이 먼저다(우선순위: HUD > 알림 > 음악). 알림은 내용만 넣어 두고
        // HUD가 끝나면 뜬다. 2026-12-07 자체 점검(겹친 동작)에서 찾음: 예전엔 알림이 HUD를 바로 밀어냈다.
        let hudFirst = hudUntil > Date()
        notiUntil = Date().addingTimeInterval(NotiSize.medium.seconds)   // 전환 판단용(크기를 잰 뒤 바로 고친다)
        if hudFirst {
            model.item = item
            measure(item)
        } else {
            transition(to: .notification) {
                self.model.item = item
                self.measure(item)
            }
        }
        // 떠 있는 시간은 크기 규격에 따라(작음 6초, 보통 7초). HUD 뒤에 뜨면 실제로 보이는 때부터 센다.
        let start = max(Date(), hudFirst ? hudUntil : Date())
        notiUntil = start.addingTimeInterval(notiSize.seconds)
        notiShownAt = start
        scheduleRefresh()
        log("인라인 알림: 크기 \(notiSize.label)(양쪽 칸 \(notiWing)), \(Int(notiSize.seconds))초, 보낸 사람 표시 \(lenOnly(model.displayTitle))")
        if model.dashboard { updateList() }
    }

    /// 지금 떠 있는 내용의 번호(늦게 찾은 프로필 사진을 넣을 때 쓴다)
    var currentSeq: Int { model.seq }

    /// 늦게 찾은 프로필 사진을 지금 떠 있는 그 알림에 넣는다
    func setAvatar(_ image: NSImage, itemID: String) {
        guard model.inline == .notification, var item = model.item, item.id == itemID, item.avatar == nil else { return }
        item.avatar = image
        withAnimation(easeOutAnim(0.2)) { model.item = item }
        if let i = recent.firstIndex(where: { $0.id == item.id }) { recent[i].avatar = image }
    }

    /// 보낸 사람과 본문 표시 문구를 정하고, 글자 폭을 재서 양쪽 칸 폭을 정한다.
    private func measure(_ item: NotiItem) {
        func width(_ s: String, _ font: NSFont) -> CGFloat {
            ceil((s as NSString).size(withAttributes: [.font: font]).width)
        }
        // 보낸 사람과 메시지는 설정(카카오톡, 디스코드별)에 따라 바꿔 보인다(NotiPrivacy)
        let p = NotiPrivacy.apply(item, inline: true)
        let shown = p.title
        model.displayBody = p.body
        model.displayTitle = shown
        // 왼쪽 칸: 바깥 여백 + 아이콘 + 간격 8 + 보낸 사람 + 노치 쪽 간격. 오른쪽 칸: 노치 쪽 간격 + 본문 + 바깥 여백.
        // 글자 폭은 반올림 오차로 "…"가 붙지 않게 1pt만 더한다. 좌우 칸은 더 긴 쪽에 맞춘 같은 폭이다.
        let m = model.inlineArtMargin, gap = model.musicInnerGap
        let leftNeed = m + model.inlineArtSize + model.musicInnerGap + width(shown, .systemFont(ofSize: model.inlineTextSize, weight: .semibold)) + 1 + gap
        let rightNeed = gap + width(model.displayBody, .systemFont(ofSize: model.inlineTextSize)) + 1 + m
        // 크기는 두 가지 규격(NotiSize) 중 내용이 들어가는 작은 것으로 고정한다(글자 폭에 따라 제각각이지 않게, 넘치면 "…")
        notiSize = NotiSize.fit(max(leftNeed, rightNeed), by: { $0.notchWing })
        notiWing = notiSize.notchWing
        if model.form == .island {
            // 아일랜드: 가운데 자리 없이 아이콘 + 보낸 사람 + 간격 + 본문 + 끝 여백이 들어가는 규격
            let h = model.notch.height
            let total = model.islandSideInset + model.islandIcon + gap
                + width(shown, .systemFont(ofSize: model.inlineTextSize, weight: .semibold)) + 1 + Island.textGap
                + width(model.displayBody, .systemFont(ofSize: model.inlineTextSize)) + 1 + Island.textEdge(height: h)
            notiSize = NotiSize.fit(total, by: { $0.islandWidth })
            notiWing = islandWing(notiSize.islandWidth)
        }
    }

    /// 아일랜드 인라인 전체 폭을 양쪽 칸 폭으로 바꾼다(빈 알약보다 좁아지지 않고, 대시보드 폭을 넘지 않는다)
    private func islandWing(_ total: CGFloat) -> CGFloat {
        // 빈 알약에 날짜·시간을 보이면 그 폭보다도 좁아지지 않게 한다(한/A 표시 등이 떴을 때 줄어들지 않게)
        (min(max(total, model.idleWidth), Island.maxWidth) - model.notch.width) / 2
    }

    /// 노치 줄을 눌렀을 때: 떠 있는 알림이면 그 앱을 열고, 아니면 (클릭으로 여는 설정일 때) 대시보드를 열고 닫는다
    private func tappedInline() {
        if model.inline == .notification, let item = model.item {
            open(item)
            notiUntil = .distantPast
            refresh()
            return
        }
        guard AppSettings.string("dashboard.open", "hover") == "click", !model.emojiMode else { return }
        if model.dashboard {
            closeWork?.cancel()
            withAnimation(model.style.dashCloseAnim) { model.dashboard = false }
            listTimer?.invalidate()
            refresh()
        } else {
            openDashboard()
        }
    }

    /// 앱 열기를 대신할 함수(자체 점검에서 실제 앱을 열지 않으려고 쓴다)
    var appOpener: ((NotiItem) -> Void)?

    /// 알림을 보낸 앱을 앞으로 가져온다.
    private func open(_ item: NotiItem) {
        if let appOpener { appOpener(item); return }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: item.bundleID) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    // MARK: HUD, 음악

    func showHUD(_ state: HUDState) {
        hudUntil = Date().addingTimeInterval(1.5)
        let input = state.kind == .input
        if model.inline == .hud && model.hud.kind == state.kind {
            // 같은 HUD면 내용만 바꾼다. 한/A는 원이 미끄러지는 곡선, 볼륨·밝기는 실제 값과 같은 0.18초 감속,
            // 음소거·해제는 막대가 흐려지고 아이콘이 바뀌는 0.2초. (노치가 펼쳐질 때는 transition의 곡선 하나로 함께 움직인다)
            let anim: Animation = input ? .timingCurve(0.3, 0, 0.2, 1, duration: 0.3 * animScale)
                : (state.muted != model.levelState(state.kind).muted ? .easeInOut(duration: 0.2 * animScale)
                   // 막대는 실제 값이 바뀌는 곡선(LevelRamp: 0.18초 ease-out)과 같게 움직인다
                   : .timingCurve(0.33, 1, 0.68, 1, duration: LevelRamp.duration * animScale))
            withAnimation(state.kind == .focus ? .easeInOut(duration: 0.2 * animScale) : anim) {
                model.hud = state
                applyHUD(state)
            }
            scheduleRefresh()
        } else {
            // 볼륨(또는 밝기) 표시가 안 보이던 상태에서 뜨면, 그 표시의 아이콘·막대 값은 애니메이션 없이 먼저 바꿔 둔다.
            // 펼쳐지는 동안 아이콘 모양이 함께 바뀌면 SF Symbols 교체 효과가 이전 아이콘을 이전 자리에 남겨 어긋나 보였다.
            // (한/A는 이전 글자 자리에서 새 글자 자리로 미끄러지는 것이 의도라 그대로 둔다)
            // 같은 HUD가 떠 있는 경우는 위에서 처리했으므로 여기 오면 그 표시는 안 보이는 상태다.
            if !input {
                var tr = Transaction(); tr.disablesAnimations = true
                withTransaction(tr) { applyHUD(state) }
            }
            transition(to: .hud) {
                self.model.hud = state
                self.applyHUD(state)
            }
        }
    }

    /// HUD 종류별로 따로 기억하는 상태에 넣는다(각 표시는 늘 그려 두고 자기 상태만 본다)
    private func applyHUD(_ state: HUDState) {
        switch state.kind {
        case .input: model.inputGlyph = state.glyph
        case .focus: model.focusHUD = state
        case .volume, .brightness: model.setLevelState(state)
        }
    }

    /// 앱을 켤 때의 입력 소스 글자를 넣어 둔다(첫 전환도 이전 글자 자리에서 출발하게).
    func setInitialInputGlyph(_ glyph: String) { model.inputGlyph = glyph }

    /// 디스코드 보이스 상태가 바뀌었을 때(음악이 있으면 음악과 함께, 없으면 보이스만 보인다)
    func updateVoice(_ v: VoiceState) {
        let k = { () -> InlineKind in
            let saved = self.model.voice
            self.model.voice = v
            let next = self.desiredInline()
            self.model.voice = saved
            return next
        }()
        if k != model.inline {
            transition(to: k) { self.model.voice = v }
        } else {
            withAnimation(.easeInOut(duration: 0.2 * animScale)) { model.voice = v }
            scheduleRefresh()
        }
    }

    /// 일시정지한 뒤에도 인라인 음악 표시를 남겨 두는 시간(초)
    private let pausedKeep: TimeInterval = 600
    /// 일시정지한 시각(재생 중이거나 곡이 없으면 nil)
    private var pausedSince: Date?
    private var pausedUntil: Date { pausedSince.map { $0.addingTimeInterval(pausedKeep) } ?? .distantPast }

    func updateMusic(_ m: MusicState) {
        if m.hasTrack && !m.playing {
            if pausedSince == nil { pausedSince = Date() }
        } else {
            pausedSince = nil
        }
        let trackChanged = m.title != model.music.title || m.bundle != model.music.bundle
        if m.artwork !== model.music.artwork {
            // 색조 계산은 그림을 줄이고 픽셀을 훑어서 무겁다. 전환이 시작되는 순간 메인 스레드를 막지 않게 별도 스레드에서 하고,
            // 끝나면 그 사이 커버가 또 바뀌지 않았을 때만 색을 부드럽게 바꾼다.
            let art = m.artwork
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                let tint = artworkTint(art)
                DispatchQueue.main.async {
                    guard let self, self.model.music.artwork === art else { return }
                    withAnimation(easeOutAnim(0.4)) { self.model.musicTint = tint }
                }
            }
        }
        // 다른 곡이 재생되기 시작하면(넘기기, 다음 곡 자동 재생, 음악 앱에서 다른 곡 고르기) 잠깐 곡 정보를 보인다.
        // 처음 켤 때(이전 곡 없음)나 일시정지 후 다시 재생(곡 그대로)은 해당하지 않는다.
        // 마지막으로 재생된 곡과 견준다: 음악 앱에서 곡을 고르면 새 제목이 "멈춤"으로 먼저 오고 곧 "재생"이 와서
        // (크롬 확인, 2026-12-06) 제목이 바뀌는 순간에는 재생 중이 아니기 때문이다. 예전에는 이때 곡 정보가 뜨지 않고
        // 노치 없는 화면의 가운데 제목이 바뀌며 이전 제목과 겹쳐 보였다.
        let playingKey = m.bundle + "\u{1}" + m.title
        let startedNew = m.hasTrack && m.playing && !lastPlayingKey.isEmpty && playingKey != lastPlayingKey
        if m.hasTrack && m.playing { lastPlayingKey = playingKey }
        if startedNew {
            trackInfoUntil = Date().addingTimeInterval(trackInfoSeconds)
            measureTrack(m)
            log("곡 정보 표시: 양쪽 칸 \(trackWing)")
        }
        // 보일 인라인 종류가 바뀌면(예: 음악 → 곡 정보) 새 음악 정보도 그 전환 애니메이션 안에서 함께 넣는다.
        // 따로 넣으면 바뀐 부분이 애니메이션 없이 먼저 최종 상태로 그려질 수 있다.
        let next = desiredInline(music: m)
        if next != model.inline {
            transition(to: next) { self.model.music = m }
        } else if trackChanged && (next == .music || next == .trackInfo) {
            transition(to: next) { self.model.music = m }   // 같은 종류면 바꿔 끼우는 전환
        } else {
            model.music = m
            scheduleRefresh()
        }
    }

    /// 곡 정보를 보이는 시간(초)
    private let trackInfoSeconds: TimeInterval = 3
    private var trackInfoUntil = Date.distantPast
    /// 마지막으로 재생 중이던 곡(앱과 제목). 다른 곡이 재생되기 시작했는지 볼 때 쓴다.
    private var lastPlayingKey = ""
    private var trackWing: CGFloat = 120

    /// 곡 정보 인라인의 폭은 대시보드(확장 패널) 폭과 같게 둔다. 제목·가수가 그 폭에 안 들어가면 끝을 "…"로 줄인다.
    private func measureTrack(_ m: MusicState) {
        trackWing = max((model.dashboardWidth - model.notch.width) / 2, model.musicWing)
        if model.form == .island {
            // 아일랜드: 대시보드 폭까지 늘 넓히지 않고 커버 + 제목 + 간격 + 가수 + 파형(통화 중이면 마이크, 헤드셋)만큼만
            func width(_ s: String, _ font: NSFont) -> CGFloat { ceil((s as NSString).size(withAttributes: [.font: font]).width) + 1 }
            let size = model.inlineTextSize
            let right = model.inlineCoverInset + model.inlineCoverSize   // 통화 중이어도 마이크·헤드셋은 사이드 캡슐에 있어 오른쪽은 파형

            let total = model.inlineCoverInset + model.inlineCoverSize + 8 + width(m.title, .systemFont(ofSize: size, weight: .semibold))
                + Island.trackGap + width(m.artist, .systemFont(ofSize: size)) + 8 + right
            // 제목과 가수가 짧아도 음악 캡슐(고정 폭)보다 좁아지지 않게 한다(곡 정보 → 음악으로 돌아갈 때 줄었다 늘지 않게)
            trackWing = islandWing(max(total, Island.musicWidth(height: model.notch.height)))
        }
    }



    // MARK: 인라인 전환

    /// music: 아직 화면 상태에 넣지 않은 새 음악 정보로 판단할 때(곡 바뀜 전환을 고를 때)
    /// (점검(SelfTest)이 지금 보이는 표시와 견주려고 밖에서도 부른다)
    func desiredInline(music: MusicState? = nil) -> InlineKind {
        let now = Date()
        let mu = music ?? model.music
        if hudUntil > now { return .hud }
        if notiUntil > now, model.item != nil { return .notification }
        // 전체 화면에서는 알림과 OSD만 띄운다(음악, 곡 정보, 통화는 숨김)
        if model.fullscreen { return .none }
        if trackInfoUntil > now, mu.hasTrack, mu.playing { return .trackInfo }
        // 재생 중이거나, 일시정지한 지 10분이 안 됐으면 음악을 보인다(스포티파이를 끄면 곡 정보가 비어 사라진다).
        // 디스코드 보이스 채널에도 연결돼 있으면 둘을 함께 보인다.
        if mu.hasTrack && (mu.playing || pausedUntil > now) { return model.voice.connected ? .musicVoice : .music }
        // 음악이 없을 때는 보이스 채널에 연결돼 있는 동안 계속 보인다
        if model.voice.connected { return .voice }
        return .none
    }

    /// 노치가 없는 화면에서 가운데 정보(음악 제목, 통화 시간)가 들어갈 만큼 양쪽 칸에 더할 폭.
    /// 통화 시간은 자릿수가 늘어도 폭이 흔들리지 않게 "0:00:00" 폭을 늘 잡아 둔다.
    private func centerExtra(_ k: InlineKind) -> CGFloat {
        guard model.showsCenterInfo, k == .music || k == .voice || k == .musicVoice else { return 0 }
        var parts: [CGFloat] = []
        let size = model.inlineTextSize
        if k != .voice, !model.music.title.isEmpty {
            let w = (model.music.title as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: size, weight: .semibold)]).width
            parts.append(min(ceil(w) + 1, model.centerTitleMax))
        }
        if k != .music {
            let w = ("0:00:00" as NSString).size(withAttributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: size, weight: .medium)]).width
            parts.append(ceil(w) + 1)
        }
        guard !parts.isEmpty else { return 0 }
        // 양쪽 칸에는 이미 노치 쪽 간격(musicInnerGap)이 들어 있으므로 내용 폭만 맞추고, 양끝에 2pt씩만 더 띄운다
        let content = parts.reduce(0, +) + model.centerInfoGap * CGFloat(parts.count - 1) + 4
        return max(0, (content - model.notch.width) / 2)
    }

    private func wing(for k: InlineKind) -> CGFloat {
        if model.form == .island, let total = islandTotal(k) { return islandWing(total) }
        let extra = centerExtra(k)
        switch k {
        case .none: return 0
        case .music: return model.musicWing + extra
        case .musicVoice: return model.musicVoiceWing + extra
        case .trackInfo: return trackWing
        // 입력 소스는 지구본과 한/A 세그먼트(28pt 두 칸)만 들어가는 폭으로 좁힌다
        case .hud:
            switch model.hud.kind {
            case .input: return model.inputWing
            case .focus: return model.musicWing   // 아이콘 칸 + 켬/끔 한 칸
            default: return model.hudWing
            }
        case .notification: return notiWing
        case .voice: return model.inputWing + extra   // 왼쪽 디스코드 아이콘, 오른쪽 마이크와 헤드셋 두 칸
        }
    }

    /// 아일랜드 인라인의 전체 폭. 노치처럼 가운데(카메라) 자리를 비우지 않고 내용만큼만 넓힌다.
    /// 왼쪽 묶음, 가운데 글자(음악 제목, 통화 시간), 오른쪽 묶음 순서이고, 가운데 글자가 알약 가운데에 오도록
    /// 양쪽 묶음은 더 긴 쪽에 맞춘다. nil이면 따로 재는 종류(곡 정보, 알림: measureTrack, measure).
    private func islandTotal(_ k: InlineKind) -> CGFloat? {
        let mg = model.inlineArtMargin, art = model.inlineArtSize, gap = model.musicInnerGap
        let icon = model.islandSideInset + model.islandIcon
        /// 가운데 글자 폭(제목, 통화 시간)
        func center() -> CGFloat {
            let size = model.inlineTextSize
            var parts: [CGFloat] = []
            if k != .voice, !model.music.title.isEmpty {
                let w = (model.music.title as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: size, weight: .semibold)]).width
                parts.append(min(ceil(w) + 1, model.centerTitleMax))
            }
            if k != .music {
                let w = ("0:00:00" as NSString).size(withAttributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: size, weight: .medium)]).width
                parts.append(ceil(w) + 1)
            }
            return parts.reduce(0, +) + model.centerInfoGap * CGFloat(max(parts.count - 1, 0))
        }
        func sides(_ l: CGFloat, _ r: CGFloat, _ c: CGFloat) -> CGFloat { max(l, r) * 2 + c }
        switch k {
        case .none: return model.notch.width
        // 음악 캡슐은 제목 길이와 상관없이 고정 폭(넘치는 제목은 자른다). 통화가 함께여도 가운데 캡슐은 음악만(통화는 사이드 캡슐).
        case .music, .musicVoice: return Island.musicWidth(height: model.notch.height)
        case .voice: return sides(icon + gap, gap + model.voiceRightBlock, center())
        case .hud:
            switch model.hud.kind {
            case .input: return mg + art + 16 + model.inputSegment * 2 + mg    // 지구본, 간격, 한/A
            case .focus: return mg + art + 16 + art + mg                        // 아이콘, 간격, 켬/끔
            default: return Island.levelWidth
            }
        case .trackInfo, .notification: return nil
        }
    }

    /// 지금 보여야 할 내용이 바뀌었으면 전환한다.
    private func refresh() {
        let k = desiredInline()
        if k != model.inline { transition(to: k) }
        scheduleRefresh()
    }

    /// 인라인 내용을 바꿔 끼운다. 내용과 폭은 같은 애니메이션 안에서 바뀐다.
    /// 곡선: 빈 노치가 펼쳐지거나 다시 접힐 때는 대시보드와 같은 ease-out(easeOutQuint, 0.36초).
    /// 볼륨·밝기 HUD가 끼어들거나 빠질 때, 떠 있는 내용이 다른 내용으로 바뀔 때(연달아 오는 알림 등)는
    /// 바로 반응하는 빠른 감속 곡선(0.24초)을 써서 키 입력이나 알림보다 전환이 늦게 밀려 보이지 않게 한다.
    private func transition(to k: InlineKind, update: (() -> Void)? = nil) {
        // 알림 인라인이 끝나면 몇 초 떠 있었는지, 무엇으로 바뀌었는지 남긴다("너무 빨리 닫힌다"를 확인하려고)
        if model.inline == .notification, k != .notification, let at = notiShownAt {
            let why = Date() >= notiUntil ? "시간이 다 됨" : (k == .hud ? "볼륨, 밝기 등 표시가 덮음" : "다른 표시로 바뀜")
            log("알림 인라인 끝: \(String(format: "%.1f", Date().timeIntervalSince(at)))초 떠 있음(\(why), 다음 \(k))")
            notiShownAt = nil
        }
        let fromNone = model.inline == .none, toNone = k == .none
        let involvesHUD = k == .hud || model.inline == .hud
        let anim = (!involvesHUD && (fromNone || toNone)) ? model.style.inlineAnim : model.style.quickAnim
        withAnimation(anim) {
            update?()
            model.inline = k
            model.wing = wing(for: k)
            model.seq += 1
        }
        scheduleRefresh()
    }

    /// HUD와 알림이 끝나는 시각에 다시 확인한다.
    private func scheduleRefresh() {
        refreshWork?.cancel()
        let now = Date()
        guard let next = [hudUntil, notiUntil, pausedUntil, trackInfoUntil].filter({ $0 > now }).min() else { return }
        let work = DispatchWorkItem { [weak self] in self?.refresh() }
        refreshWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + next.timeIntervalSince(now) + 0.01, execute: work)
    }

    // MARK: 대시보드

    /// immediate: 데모처럼 지연 없이 바로 펼칠 때
    private var bumpWork: DispatchWorkItem?

    /// 전체 화면 여부가 바뀌면 모양을 숨기거나 되살리고, 보일 내용을 다시 정한다. 전체 화면에서 나오면 메뉴 막대 높이를 다시 잰다.
    func setFullscreen(_ on: Bool) {
        guard on != model.fullscreen else { return }
        log("전체 화면 \(on ? "들어감" : "나옴")(\(ScreenInfo.name(screenID))): 기본 표시 \(on ? "숨김" : "다시 보임")")
        withAnimation(model.style.inlineAnim) { model.fullscreen = on }
        if !on { relayout() }
        refresh()
        if !demoMode { checkMouse() }
    }

    /// 마우스를 올렸을 때의 반응: 모양이 빠르게(0.09초) 6% 커졌다가 3%로 돌아와 머물고, 벗어나면 원래 크기로 돌아온다.
    /// 스프링 없이 ease-out만 쓴다(노치·아일랜드 움직임과 같은 규칙). 이모지 패널이 열려 있으면 반응하지 않는다.
    /// 아일랜드 숨김(대기 표시 "숨김")이어도 올리면 다른 옵션처럼 알약이 뜬다(shapeVisible).
    func hoverFeedback(_ inside: Bool) {
        bumpWork?.cancel()
        guard inside, !model.emojiMode else {
            if model.hovering || model.hoverScale != 1 {
                withAnimation(.easeOut(duration: 0.2 * animScale)) { model.hovering = false; model.hoverScale = 1 }
            }
            return
        }
        guard !model.hovering else { return }
        withAnimation(.easeOut(duration: 0.09 * animScale)) { model.hovering = true; model.hoverScale = 1.06 }
        let work = DispatchWorkItem { [weak self] in
            withAnimation(.easeOut(duration: 0.18 * animScale)) { self?.model.hoverScale = 1.03 }
        }
        bumpWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.09 * animScale, execute: work)
    }

    private func hovered(_ inside: Bool, immediate: Bool = false) {
        hovering = inside
        hoverFeedback(inside)
        closeWork?.cancel()
        openWork?.cancel()
        // 이모지 패널은 마우스가 아니라 fn·Esc·바깥 누르기로만 열고 닫는다
        if model.emojiMode { return }
        // 클릭으로 여는 설정이면 마우스를 올려도 열지 않는다(닫기는 마우스가 벗어날 때 그대로)
        if inside, AppSettings.string("dashboard.open", "hover") == "click", !immediate { return }
        if inside {
            guard !model.dashboard else { return }
            if immediate {
                openDashboard()
            } else {
                let work = DispatchWorkItem { [weak self] in
                    guard let self, self.hovering else { return }
                    self.openDashboard()
                }
                openWork = work
                DispatchQueue.main.asyncAfter(deadline: .now() + openDelay, execute: work)
            }
        } else {
            // 마우스가 벗어나도 바로 닫지 않고 0.3초 기다린다(그사이 돌아오면 그대로 둔다).
            let work = DispatchWorkItem { [weak self] in self?.closeDashboard() }
            closeWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work)
        }
    }

    // MARK: 이모지 패널

    var emojiOpen: Bool { model.emojiMode }
    private var outsideClickMonitor: Any?
    /// 이모지 패널을 열기 전에 앞에 있던 앱(이모지를 넣을 곳, 닫을 때 포커스를 돌려줄 곳)
    private var appBeforeEmoji: NSRunningApplication?

    /// fn 키를 눌렀다 뗐을 때: 이모지 패널을 열거나 닫는다
    func toggleEmoji() {
        if model.emojiMode { closeEmoji() } else { openEmoji() }
    }

    func openEmoji() {
        guard !model.emojiMode else { return }
        openWork?.cancel(); closeWork?.cancel()
        model.emojiHover = ""
        model.emojiQuery = ""
        if let front = NSWorkspace.shared.frontmostApplication,
           front.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            appBeforeEmoji = front
        }
        withAnimation(model.style.dashAnim) {
            model.emojiMode = true
            model.dashboard = true
        }
        // 검색창에 바로 칠 수 있게 패널이 입력 포커스를 갖는다(쓰던 앱은 앞에 그대로 있다)
        panel.allowKey = true
        panel.makeKey()
        // 패널 바깥을 누르면 닫는다(패널 밖에서는 창이 마우스를 받지 않으므로 다른 앱으로 가는 클릭이다)
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            self?.closeEmoji()
        }
        log("이모지 패널 열림")
    }

    func closeEmoji() {
        guard model.emojiMode else { return }
        if let m = outsideClickMonitor { NSEvent.removeMonitor(m); outsideClickMonitor = nil }
        releaseKey()
        withAnimation(model.style.dashCloseAnim) {
            model.dashboard = false
            model.emojiMode = false
        }
        model.emojiHover = ""
        refresh()
    }

    /// 이모지를 누르면: 최근 사용에 넣고, 지금 앞에 있는 앱의 입력창에 그 글자를 입력한다(클립보드는 건드리지 않는다)
    /// 검색창에 입력 포커스가 있으면 이모지가 그리로 들어가므로, 먼저 포커스를 쓰던 앱에 돌려주고 조금 뒤에 입력한다.
    private func pickEmoji(_ e: String) {
        EmojiData.addRecent(e)
        let hadKey = panel.isKeyWindow
        releaseKey(keepAllowed: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + (hadKey ? 0.06 : 0)) {
            let utf16 = Array(e.utf16)
            let src = CGEventSource(stateID: .hidSystemState)
            for down in [true, false] {
                guard let ev = CGEvent(keyboardEventSource: src, virtualKey: 0, keyDown: down) else { continue }
                ev.flags = []
                utf16.withUnsafeBufferPointer { ev.keyboardSetUnicodeString(stringLength: $0.count, unicodeString: $0.baseAddress) }
                ev.post(tap: .cghidEventTap)
            }
        }
    }

    /// 패널의 입력 포커스를 쓰던 앱(패널을 열기 전 앞에 있던 앱)에 돌려준다.
    /// 다른 앱을 가리지 않는 패널(nonactivating)은 다른 앱 창에 포커스를 줘도 키 창으로 남는다. 그래서 화면 밖의
    /// 보이지 않는 1×1 창에 키 창을 잠깐 넘겼다가 그 창을 내린다. 그러면 포커스가 쓰던 앱으로 돌아가고,
    /// 노치 창은 건드리지 않아 화면에 아무 변화가 없다.
    /// (예전: 노치 창을 내렸다 올려서 닫힘 애니메이션 중이나 끝난 뒤에 패널이 뜯어지거나 튀어 보였다)
    /// keepAllowed: 패널이 열려 있는 동안은 검색창을 다시 누르면 칠 수 있게 키 창 허용은 남겨 둔다.
    private func releaseKey(keepAllowed: Bool = false) {
        defer { panel.allowKey = keepAllowed }
        panel.allowKey = false
        guard panel.isKeyWindow else { return }
        if let app = appBeforeEmoji, NSRunningApplication.current.isActive,
           app.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            app.activate()
        }
        keyTrampoline.makeKeyAndOrderFront(nil)
        keyTrampoline.orderOut(nil)
        log("이모지 패널: 입력 포커스를 \(appBeforeEmoji?.localizedName ?? "?")에 돌려줌(패널 키 창 \(panel.isKeyWindow))")
    }

    /// 키 창을 잠깐 넘겨받을 보이지 않는 창(화면 밖, 투명, 1×1)
    private lazy var keyTrampoline: NSPanel = {
        let p = KeyPanel(contentRect: NSRect(x: -10000, y: -10000, width: 1, height: 1),
                         styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        p.alphaValue = 0
        p.ignoresMouseEvents = true
        p.isReleasedWhenClosed = false
        return p
    }()

    private func openDashboard() {
        guard !model.dashboard, !model.emojiMode else { return }
        updateList(animated: false)
        // 펼칠 때와 닫을 때 모두 ease-out(처음에 빠르게 움직이고 끝에서 천천히 멈춘다)
        model.dashFromIdle = model.inline == .none
        if model.inline == .notification, let at = notiShownAt {
            log("알림 인라인 가림: 대시보드가 열림(뜬 지 \(String(format: "%.1f", Date().timeIntervalSince(at)))초)")
        }
        withAnimation(model.style.dashAnim) { model.dashboard = true }
        listTimer?.invalidate()
        listTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            guard let self, self.model.dashboard else { return }
            self.updateList()
        }
    }

    private func closeDashboard() {
        guard model.dashboard, !model.emojiMode, !hovering, !scrubbing, !outputMenuOpen else { return }
        listTimer?.invalidate()
        withAnimation(model.style.dashCloseAnim) { model.dashboard = false }
        refresh()
    }

    /// 알림 센터의 알림 목록에, 아직 기록에 반영되지 않은 방금 받은 알림을 더한다.
    /// "모두 지우기"를 누른 시각. 이 시각 이전에 온 알림은 대시보드 목록에 보이지 않는다(앱을 다시 켜도 유지).
    /// macOS 알림 센터의 알림 자체를 지우지는 않는다(다른 앱이 지울 공식 방법이 없다).
    private var clearedBefore: Date {
        get { UserDefaults.standard.object(forKey: "clearedBefore") as? Date ?? .distantPast }
        set { UserDefaults.standard.set(newValue, forKey: "clearedBefore") }
    }

    private func clearAll() {
        clearedBefore = Date()
        log("알림 목록: 모두 지우기(\(model.notifications.count)개)")
        withAnimation(.easeInOut(duration: 0.25)) { model.notifications = [] }
    }

    /// 하나씩 지운 알림(앱|보낸 사람|본문, 받은 시각). 같은 내용이라도 받은 시각이 30초 넘게 다르면 다른 알림으로 본다.
    /// 앱을 다시 켜도 유지하고, 이틀 지난 기록은 버린다.
    private var dismissed: [(sig: String, date: Date)] {
        get {
            let raw = UserDefaults.standard.array(forKey: "dismissedNotifications") as? [[String: Any]] ?? []
            return raw.compactMap { d in
                guard let s = d["sig"] as? String, let t = d["date"] as? Date else { return nil }
                return (s, t)
            }
        }
        set {
            let cutoff = Date().addingTimeInterval(-2 * 86400)
            let raw = newValue.filter { $0.date > cutoff }.map { ["sig": $0.sig, "date": $0.date] as [String: Any] }
            UserDefaults.standard.set(raw, forKey: "dismissedNotifications")
        }
    }

    private func signature(_ item: NotiItem) -> String {
        item.bundleID.lowercased() + "|" + item.title + "|" + item.body
    }

    /// 알림 센터에서 알림을 눌렀을 때: 대시보드를 닫고, 그 앱의 알림 묶음을 목록에서 지우고, 그 앱을 연다(2026-12-07 사용자 요청).
    /// 마우스가 아직 노치 위에 있어도 닫는다(hovering은 그대로 두어, 벗어났다가 다시 올려야 열린다).
    /// 같은 앱 알림이 인라인에 떠 있으면 그것도 내린다.
    func openFromList(_ item: NotiItem) {
        let key = item.bundleID.lowercased()
        let group = model.notifications.filter { $0.bundleID.lowercased() == key }
        dismissed.append(contentsOf: group.map { (signature($0), $0.date) })
        log("알림 목록: 눌러서 앱 열기, 그 앱 묶음 \(group.count)개 지우고 알림 센터 닫음")
        closeWork?.cancel()
        openWork?.cancel()
        listTimer?.invalidate()
        if model.inline == .notification, model.item?.bundleID.lowercased() == key { notiUntil = .distantPast }
        withAnimation(model.style.dashCloseAnim) {
            model.dashboard = false
            model.notifications.removeAll { $0.bundleID.lowercased() == key }
        }
        open(item)
        refresh()
    }

    private func dismiss(_ item: NotiItem) {
        dismissed.append((signature(item), item.date))
        log("알림 목록: 하나 지우기")
        withAnimation(groupAnim) { model.notifications.removeAll { $0.id == item.id } }
    }

    /// 다시 읽은 목록이 지금과 같으면(같은 알림, 같은 순서) 화면 상태를 건드리지 않는다.
    /// 바뀌었으면(새 알림 도착 등) 부드럽게 바꾼다.
    private func updateList(animated: Bool = true) {
        let list = mergedList()
        guard list.map(\.id) != model.notifications.map(\.id) else { return }
        log("알림 목록 바뀜: \(model.notifications.count)개 → \(list.count)개")
        if animated { withAnimation(groupAnim) { model.notifications = list } } else { model.notifications = list }
    }

    private func mergedList() -> [NotiItem] {
        let cut = clearedBefore
        let gone = dismissed
        return unfilteredList().filter { item in
            // 설정에서 끈 앱의 알림은 목록에도 넣지 않는다
            guard item.date > cut, AppSettings.appEnabled(item.bundleID) else { return false }
            let sig = signature(item)
            return !gone.contains { $0.sig == sig && abs($0.date.timeIntervalSince(item.date)) < 30 }
        }
    }

    private func unfilteredList() -> [NotiItem] {
        guard var list = listProvider() else { return recent }
        let cutoff = Date().addingTimeInterval(-20)
        for r in recent where r.date > cutoff {
            let dup = list.contains {
                $0.bundleID.lowercased() == r.bundleID.lowercased() && $0.title == r.title && $0.body == r.body
            }
            if !dup { list.append(r) }
        }
        return list.sorted { $0.date > $1.date }
    }

    // MARK: 창 크기

    /// 대시보드와 가장 넓은 인라인 표시가 모두 들어가는 고정 크기
    private func fixedPanelSize() -> CGSize {
        let w = max(model.dashboardWidth, model.notch.width + model.maxWing * 2)
        // 아일랜드는 위 여백과 대시보드 그림자가 들어갈 만큼 더 둔다
        let extra = model.form == .island ? model.style.topGap + 24 : 0
        // 아일랜드 사이드 캡슐은 가운데 캡슐 오른쪽 바깥에 뜨므로 창을 양쪽으로 그만큼 넓힌다(창은 화면 가운데 기준)
        let side = model.form == .island ? (Island.splitGap + model.sideCapsuleWidth) * 2 : 0
        return CGSize(width: w + earPad * 2 + side, height: model.notch.height + model.dashboardMaxHeight + extra)
    }

    private func setPanel(_ s: CGSize) {
        let f = screenFrame
        // 창 자리는 정수 pt로(창 폭이 홀수면 가운데가 0.5pt에 걸려 1배 해상도 화면에서 흐려진다)
        panel.setFrame(NSRect(x: (f.midX - s.width / 2).rounded(.down), y: (f.maxY - s.height).rounded(.down),
                              width: s.width, height: s.height),
                       display: true)
    }

    // MARK: 소리 출력 기기

    /// 출력 기기 메뉴나 시스템 출력 선택 창이 떠 있는 동안(그사이 마우스가 모양 밖으로 나가도 대시보드를 닫지 않는다)
    private var outputMenuOpen = false
    private var menuTargets: [MenuAction] = []

    private func refreshOutputs() {
        let list = AudioOutput.devices(), cur = AudioOutput.current()
        if list != model.outputs || cur != model.outputID {
            withAnimation(easeOutAnim(0.2)) {
                model.outputs = list
                model.outputID = cur
            }
            log("소리 출력: 기기 \(list.count)개, 지금 \(list.first { $0.id == cur }?.kind ?? "없음")")
        }
    }

    /// 대시보드의 출력 기기 버튼: 기기 목록 메뉴(지금 기기에 체크), 아래에 사운드 설정 열기
    func showOutputMenu() {
        guard let view = panel.contentView else { return }
        refreshOutputs()
        let menu = NSMenu()
        menuTargets = []
        func add(_ title: String, symbol: String, on: Bool = false, _ run: @escaping () -> Void) {
            let target = MenuAction(run)
            menuTargets.append(target)
            let item = NSMenuItem(title: title, action: #selector(MenuAction.fire), keyEquivalent: "")
            item.target = target
            item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            item.state = on ? .on : .off
            menu.addItem(item)
        }
        let header = NSMenuItem(title: "소리 출력", action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        for d in model.outputs {
            add(d.name, symbol: d.symbol, on: d.id == model.outputID) { [weak self] in
                if AudioOutput.select(d) { self?.refreshOutputs() }
            }
        }
        menu.addItem(.separator())
        // 아직 연결하지 않은 AirPlay 기기(홈팟 등)는 CoreAudio 목록에 없다. 시스템 출력 선택 창(AVRoutePickerView)은
        // 앱 안 재생기 소리만 옮겨 Mac 출력이 넘어가지 않았고(2026-12-07 사용자 확인), AirPlay 기기의 데이터 소스도
        // macOS 27에서는 읽히지 않는다. 그래서 홈팟을 고를 수 있는 시스템 설정의 사운드 화면을 연다.
        add("사운드 설정 열기…", symbol: "gearshape") {
            if let url = URL(string: "x-apple.systempreferences:com.apple.Sound-Settings.extension") { NSWorkspace.shared.open(url) }
            log("소리 출력: 시스템 설정의 사운드 열기")
        }
        let at = view.convert(panel.mouseLocationOutsideOfEventStream, from: nil)
        outputMenuOpen = true
        menu.popUp(positioning: nil, at: at, in: view)   // 메뉴가 닫힐 때까지 여기서 기다린다
        outputMenuOpen = false
        checkMouse()   // 메뉴를 닫은 자리가 모양 밖이면 이제 닫는다
    }

    // MARK: 데모·진단

    /// 데모 확인용: 마우스를 올리고 내린 것처럼 동작시킨다.
    func simulateHover(_ inside: Bool) { hovered(inside, immediate: true) }

    /// 데모 확인용: 노치 창의 현재 모습을 PNG로 저장한다(화면 녹화 권한 없이 동작).
    /// 전환 중에도 실제로 화면에 보이는 값(애니메이션 중간값)으로 찍으려고, 레이어의 표시용 사본(presentation)을 그린다.
    /// cacheDisplay는 애니메이션 중간값을 반영하지 않아, 겹친 동작 점검에서 전환 중 모습이 멈춰 있거나 비어 보였다(2026-12-07).
    func snapshot(to path: String) {
        guard let v = panel.contentView else { return }
        let scale = panel.backingScaleFactor
        let size = v.bounds.size
        // --snap-top <pt>: 창 위쪽 그만큼만 그린다(인라인 점검용). 창 전체를 0.04초마다 그리면 메인 스레드가 밀려
        // 애니메이션이 제때 진행되지 못하고 그림이 실제 상태보다 늦게 따라갔다.
        let top = min(size.height, optionValues("--snap-top").first.flatMap(Double.init).map { CGFloat($0) } ?? size.height)
        if let layer = v.layer {
            let w = Int(size.width * scale), h = Int(top * scale)
            if let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                   space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
                ctx.scaleBy(x: scale, y: scale)
                if !layer.isGeometryFlipped && !v.isFlipped { ctx.translateBy(x: 0, y: -(size.height - top)) }
                else { ctx.translateBy(x: 0, y: top); ctx.scaleBy(x: 1, y: -1) }
                (layer.presentation() ?? layer).render(in: ctx)
                if let img = ctx.makeImage() {
                    try? NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
                    log("스냅샷 저장: \(path) (표시 \(model.inline), HUD \(model.hud.kind), 대시보드 \(model.dashboard))")
                    return
                }
            }
        }
        guard let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
        v.cacheDisplay(in: v.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        log("스냅샷 저장: \(path)")
    }
}

/// NSMenuItem의 동작을 클로저로 받는다(메뉴 항목의 target은 NSObject여야 한다)
final class MenuAction: NSObject {
    let run: () -> Void
    init(_ run: @escaping () -> Void) { self.run = run }
    @objc func fire() { run() }
}
