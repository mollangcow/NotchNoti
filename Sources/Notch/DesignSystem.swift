// DesignSystem.swift: 화면 모양에 따른 두 디자인 체계.
//
// - 노치(.notch): 실제 노치가 있는 화면. 화면 윗변에 붙은 검은 모양이 노치에서 양옆과 아래로 넓어진다.
//   위쪽은 화면 윗변에서 오목하게 휘어 들어오고(귀), 대시보드는 묶음 사이 옆선을 파낸 홈(><)으로 나눈다.
// - 아일랜드(.island): 노치가 없는 화면(외장 모니터 등). 메뉴 막대 안에 위아래로 조금 띄운 검은 알약이 넓어진다.
//   네 모서리가 모두 둥글고, 빈 상태에서도 작은 알약으로 남는다. 대시보드는 한 덩어리 판 안에 묶음마다 카드를 두고,
//   노치처럼 묶음 사이 옆선에 홈(><)을 판다.
//   움직임은 노치와 같은 ease-out 곡선이다(튀는 스프링은 쓰지 않는다, 2026-12-07 사용자 결정).
//   음악과 디스코드 통화가 함께면 캡슐을 둘로 나눈다: 가운데 캡슐은 음악(커버, 제목, 파형), 오른쪽 사이드 캡슐은
//   마이크와 헤드셋. 사이드 캡슐은 가운데 캡슐 뒤에서 오른쪽으로 빠져나온다(2026-12-07 사용자 결정).
// (2026-12-06 사용자 결정: 아일랜드는 메뉴 막대 안, 빈 상태는 작은 알약, 대시보드는 한 덩어리 + 안쪽 카드)
//
// 두 체계는 값을 서로 빌려 쓰지 않는다. 모양, 치수, 움직임을 바꿀 때는 해당 체계의 값만 고친다.

import SwiftUI
import CoreText

enum NotchForm { case notch, island }

/// 한 디자인 체계의 모양, 치수, 움직임
struct FormStyle {
    // MARK: 모양
    /// 화면 윗변에서 모양 윗변까지의 거리(노치 0, 아일랜드는 메뉴 막대 안 위쪽 여백)
    var topGap: CGFloat
    /// 보일 것이 없을 때도 모양을 보이는지(노치는 실제 노치와 겹쳐 늘 보이고, 아일랜드는 작은 알약으로 남는다)
    var idleVisible: Bool
    /// 위쪽 오목 곡선(귀)의 반지름: 접힘, 인라인, 대시보드. 0이면 귀가 없다.
    var idleEar: CGFloat, inlineEar: CGFloat, dashboardEar: CGFloat
    /// 아래(아일랜드는 네) 모서리 반지름: 접힘, 대시보드. 인라인은 inlineRadius(높이에 따라 다르다).
    var idleRadius: CGFloat, dashboardRadius: CGFloat
    /// 대시보드 묶음 사이를 옆선 홈으로 나누는지(아니면 카드로 나눈다)
    var pinches: Bool
    /// 대시보드 테두리를 위쪽까지 두르는지(노치는 화면 윗변과 이어져 위쪽을 비운다)
    var borderTop: Bool
    /// 대시보드 그림자(떠 있는 판)
    var dashboardShadow: Bool

    // MARK: 대시보드
    /// 묶음(음악, 통화, 알림) 사이 간격
    var sectionGap: CGFloat
    /// 음악 플레이어를 카드로 감쌀 때 안쪽 여백(0이면 카드 없음)
    var musicCardInset: CGFloat
    /// 대시보드 안 카드(음악, 통화, 알림 묶음)의 모서리 반지름
    var cardRadius: CGFloat
    /// 대시보드 플레이어 앨범 커버 모서리
    var cardArtCorner: CGFloat

    // MARK: 움직임
    /// 빈 모양에서 인라인이 펼쳐지고 접힐 때
    var inlineAnim: Animation
    /// 떠 있는 내용이 다른 내용으로 바뀔 때, HUD가 끼어들 때
    var quickAnim: Animation
    /// 대시보드 펼치기
    var dashAnim: Animation
    /// 대시보드 접기
    var dashCloseAnim: Animation
}

extension FormStyle {
    /// 노치: 실제 노치(위 6, 아래 10)와 이어지는 모양. 예전부터 쓰던 값 그대로다.
    static var notch: FormStyle {
        FormStyle(topGap: 0, idleVisible: true,
                  idleEar: 6, inlineEar: 8, dashboardEar: 10,
                  // 대시보드 아래 모서리 32 = 카드 14 + 여백 18(동심원, 2026-12-07 사용자 결정 안 2)
                  idleRadius: 10, dashboardRadius: 32,
                  pinches: true, borderTop: false, dashboardShadow: false,
                  sectionGap: 24, musicCardInset: 0, cardRadius: 14, cardArtCorner: 14,
                  inlineAnim: notchAnims.inline, quickAnim: notchAnims.quick, dashAnim: notchAnims.dash, dashCloseAnim: notchAnims.dash)
    }

    /// 아일랜드: 메뉴 막대 안에 떠 있는 알약. height는 알약 높이, topGap은 메뉴 막대 안 위 여백(Island.topGap).
    static func island(height h: CGFloat, topGap: CGFloat) -> FormStyle {
        FormStyle(topGap: topGap, idleVisible: true,
                  idleEar: 0, inlineEar: 0, dashboardEar: 0,
                  // 대시보드 모서리 36 = 카드 18 + 여백 18(동심원, 2026-12-07 사용자 결정 안 2)
                  idleRadius: h / 2, dashboardRadius: 36,
                  // 홈: 2026-12-07 사용자 요청으로 노치처럼 판다. 그림자는 홈 안을 회색으로 메워 홈이 혹처럼 보여서 뺐다.
                  pinches: true, borderTop: true, dashboardShadow: false,
                  sectionGap: 10, musicCardInset: 10, cardRadius: 18, cardArtCorner: 10,
                  // 2026-12-07 사용자 요청: 스프링 없이 노치와 같은 ease-out만 쓴다
                  inlineAnim: notchAnims.inline, quickAnim: notchAnims.quick, dashAnim: notchAnims.dash,
                  dashCloseAnim: notchAnims.dash)
    }
}

/// 인라인(노치 높이 한 줄) 치수. 노치와 아일랜드의 값을 여기서 나란히 정하고, NotchModel이 화면 모양과 높이가
/// 바뀔 때마다 하나 만들어 둔다(NotchModel.restyle). 폭 계산(NotchController)과 배치(NotchView)가 모두 이 값을 읽는다.
/// 칸(slot): 인라인 양 끝의 정사각 칸. 음악 커버, 파형, 알림 앱 아이콘, 디스코드 아이콘, 마이크·헤드셋이 같은 칸 크기와
/// 자리(끝에서 slotInset, 인라인 줄에서 slotTop 아래)를 쓴다.
struct InlineMetrics {
    /// 칸 높이 기준 크기(OSD 아이콘, 한/A 칸, 글자 줄 높이)
    var artSize: CGFloat
    /// 인라인 내용의 위쪽 여백(노치는 베젤에 가려지는 위쪽에 붙여 0, 아일랜드는 위아래 가운데)
    var top: CGFloat
    /// OSD 아이콘의 바깥쪽 여백(노치는 남는 높이만큼, 아일랜드는 위아래 여백과 같게)
    var artMargin: CGFloat
    var textSize: CGFloat
    /// 인라인 굵은 글자(제목, 보낸 사람, 날짜)의 굵기: 노치는 세미볼드, 아일랜드는 시스템 알약처럼 중간 굵기
    var textWeight: Font.Weight = .semibold
    var textNSWeight: NSFont.Weight = .semibold
    /// OSD 아이콘(볼륨, 밝기, 지구본) 글자 크기
    var iconSize: CGFloat
    /// 인라인 아래(아일랜드는 네) 모서리 반지름
    var radius: CGFloat
    /// 칸과 글자 사이(노치 쪽) 간격
    var innerGap: CGFloat
    /// 커버와 파형 사이 간격(아일랜드 음악 캡슐이 가장 좁아졌을 때)
    var coverWaveGap: CGFloat
    /// 칸 크기, 모양 끝에서 칸까지 여백, 인라인 줄에서 칸을 더 내리는 양
    var slotSize: CGFloat, slotInset: CGFloat, slotTop: CGFloat
    /// 인라인 앨범 커버 모서리(노치는 노치 아래 모서리와 동심원, 아일랜드는 알약 끝과 같은 곡선)
    var artCorner: CGFloat
    /// 디스코드 통화 표시의 오른쪽 묶음(마이크, 헤드셋) 폭: 모양 끝부터 마이크 왼쪽 끝까지
    var voiceRightBlock: CGFloat
    /// 볼륨·밝기 막대 오른쪽 끝 여백
    var levelBarTrailing: CGFloat
    /// 볼륨·밝기 아이콘을 바깥 여백(artMargin)보다 더 들이는 양. 아일랜드는 스피커가 왼쪽 끝에 붙어 보여
    /// 오른쪽 막대 끝 여백과 비슷하게 맞춘다(2027-01-02 상우님: 왼쪽 여백이 부족해 보임).
    var levelIconExtra: CGFloat = 0
    /// 인라인 알림 글자가 시작하는 자리(모양 왼쪽 끝에서: 칸 + 간격)와 본문이 끝나는 자리(오른쪽 끝에서)
    var notiTextLeading: CGFloat, notiTextTrailing: CGFloat
    /// 곡 정보에서 칸(커버, 파형)과 글자 사이 간격
    static let trackTextGap: CGFloat = 8
    /// 가운데 음악 제목이 쓸 수 있는 최대 폭(넘치면 줄인다)
    var centerTitleLimit: CGFloat
    /// 노치의 가운데 음악 제목 최대 폭
    static let centerTitleMax: CGFloat = 150
    /// 입력 소스 이름(칸으로 보이지 못할 때 지금 글자 옆에 쓰는 이름)의 최대 폭(넘치면 줄인다)
    static let inputNameMax: CGFloat = 140

    /// 실제 노치: 칸 28pt, 위쪽에 붙이고 남는 높이(38pt 노치면 10pt)를 바깥과 아래 여백으로
    static func notch(height h: CGFloat) -> InlineMetrics {
        let art: CGFloat = 28, margin = max(0, h - art), radius: CGFloat = 14, gap: CGFloat = 8
        return InlineMetrics(artSize: art, top: 0, artMargin: margin, textSize: 12, iconSize: 13, radius: radius,
                             innerGap: gap, coverWaveGap: 6,
                             slotSize: art, slotInset: margin, slotTop: 0,
                             artCorner: max(radius - margin, 2),
                             voiceRightBlock: margin + art, levelBarTrailing: 20,
                             notiTextLeading: margin + art + gap, notiTextTrailing: margin,
                             centerTitleLimit: centerTitleMax)
    }

    /// 아일랜드: 칸은 알약 끝 반원과 동심원인 작은 원(Island.iconSize), 글자와 OSD 아이콘은 알약 높이에 맞춘다
    static func island(height h: CGFloat) -> InlineMetrics {
        let art = max(12, h - Island.pad * 2), top = (h - art) / 2, gap: CGFloat = 6
        let icon = Island.iconSize(height: h), iconInset = (h - icon) / 2
        let side = iconInset + Island.sideExtra   // 알약 양 끝 여백: 위아래 여백보다 조금 더 띄운다
        return InlineMetrics(artSize: art, top: top, artMargin: top, textSize: Island.textSize(height: h),
                             textWeight: Island.textWeight, textNSWeight: Island.textNSWeight,
                             iconSize: max(9, (art * 0.62).rounded()), radius: h / 2,
                             innerGap: gap, coverWaveGap: 4,
                             slotSize: icon, slotInset: side, slotTop: iconInset - top,
                             artCorner: icon / 2,
                             voiceRightBlock: side + icon * 2 + Island.iconGap, levelBarTrailing: top + 8, levelIconExtra: 6,
                             notiTextLeading: side + icon + gap, notiTextTrailing: Island.textEdge(height: h),
                             // 음악 캡슐은 폭이 고정이라 양쪽(커버, 파형)을 뺀 나머지
                             centerTitleLimit: max(0, Island.musicWidth(height: h) - (side + icon + gap) * 2 - 4))
    }
}

/// 노치 체계의 움직임(NotchModel.swift의 곡선). 타입 안에서는 같은 이름의 속성에 가려져 여기서 꺼내 둔다.
private var notchAnims: (inline: Animation, quick: Animation, dash: Animation) { (inlineAnim, quickAnim, dashAnim) }

/// 아일랜드 치수
enum Island {
    /// 알약 높이와 색, 글자는 macOS 27.3 시스템 알약(메뉴 막대의 아이콘과 숫자 알약)을 원본 해상도로 재어 맞췄다
    /// (2026-12-17 상우님 요청. 외장 30pt 막대 세 배율, 내장 39pt 막대, 배경 화면 세 가지로 잼).
    /// 높이: 메뉴 막대 높이와 상관없이 24pt. 메뉴 막대가 낮으면 위아래 3pt 여백은 남긴다.
    static let standardHeight: CGFloat = 24
    static let minGap: CGFloat = 3
    /// 바탕: 검정 70% 불투명(바탕 230 → 69, 171 → 51, 0 → 0). 펼친 대시보드와 이모지 패널은 불투명한 검정.
    static let fillOpacity: Double = 0.7
    /// 메뉴 막대가 비활성인 화면에서 알약 전체(바탕과 내용)의 불투명도: 35%(바탕 230에서 몸통 174, 흰 글자 239)
    static let inactiveOpacity: Double = 0.35
    /// 글자: 12pt(알약 24pt의 절반), 중간 굵기, 흰색 100%
    static let textWeight: Font.Weight = .medium
    static let textNSWeight: NSFont.Weight = .medium
    /// 알약 양 끝(좌우)의 내용 여백에 더하는 양. 알약은 끝이 반원인 캡슐이라 같은 여백이면 아이콘과 글자가 끝에 붙어 보인다.
    /// (끝이 조금 각진 모양을 고르는 설정은 2026-12-28 상우님 요청으로 없앴다)
    /// 위아래 여백은 그대로다. 2pt(알약 26pt에서 좌우 7pt)는 2026-12-07 시안(+0, +2, +4)에서 상우님이 고른 값.
    /// (시안 확인용 --island-capsule-pad <pt>)
    static var sideExtra: CGFloat { LaunchOptions.islandCapsulePad.first.flatMap(Double.init).map { CGFloat($0) } ?? 2 }
    /// 알약 안 내용(커버, 아이콘)의 위아래·바깥 여백
    static let pad: CGFloat = 3
    /// 빈 알약의 폭: 높이의 3.2배의 2/3(알약 24pt에서 51pt). 2026-12-17 상우님 요청으로 77pt에서 2/3로 줄임.
    static func idleWidth(height h: CGFloat) -> CGFloat { (h * 3.2 * 2 / 3).rounded() }
    /// 메뉴 막대 높이에서 알약 높이(24pt, 막대가 낮으면 위아래 3pt를 남기고 줄임)
    static func height(menuBar: CGFloat) -> CGFloat { max(16, min(standardHeight, menuBar - minGap * 2)) }
    /// 메뉴 막대 윗변에서 알약 윗변까지(위아래 가운데). scale(화면의 1pt당 픽셀)에 맞춰 반올림해 가장자리가 흐려지지 않게 한다.
    static func topGap(menuBar: CGFloat, scale: CGFloat = 2) -> CGFloat {
        let g = max(0, (menuBar - height(menuBar: menuBar)) / 2)
        return (g * scale).rounded() / max(scale, 1)
    }
    /// 인라인 아이콘(앱 아이콘, 마이크, 헤드셋) 크기: 알약 높이의 62%. 알약 끝 곡선의 중심에 두고, 앱 아이콘은 알약 끝과 같은 곡선으로 잘라 동심원이 되게 한다.
    /// 아이콘 둘레 여백((높이 − 크기) / 2)이 0.5pt로 떨어지지 않게, 높이와 짝·홀이 같은 정수로 맞춘다
    /// (2026-12-06: 메뉴 막대 높이에 따라 여백이 0.5pt가 되어 1배 해상도 화면에서 아이콘이 흐려질 수 있었다).
    static func iconSize(height h: CGFloat) -> CGFloat {
        let target = h * 0.62, base = target.rounded(.down)
        let a = base, b = base + 1
        let even: (CGFloat) -> Bool = { Int(h - $0) % 2 == 0 }
        if even(a) && even(b) { return abs(a - target) <= abs(b - target) ? a : b }
        return even(a) ? a : (even(b) ? b : base)
    }
    /// 인라인 글자 크기: 알약 높이의 절반(10~13pt). 알약 24pt에서 12pt(시스템 알약과 같음).
    static func textSize(height h: CGFloat) -> CGFloat { min(13, max(10, (h * 0.5).rounded())) }
    /// 원형 아이콘 안 기호(마이크, 헤드셋) 글자 크기
    static func symbolSize(height h: CGFloat) -> CGFloat { max(8, (h * 0.38).rounded()) }
    /// 오른쪽 아이콘(마이크, 헤드셋) 사이 간격
    static let iconGap: CGFloat = 2
    /// 빈 알약의 날짜, 시간 글자와 알약 끝 사이 여백(글자 모양 기준, 좌우 같게): 24pt 알약에서 14pt
    static func idleTextMargin(height h: CGFloat) -> CGFloat { textEdge(height: h) + 2 }
    /// 글자의 실제 모양(글리프 윤곽) 범위: 글자 원점에서 모양 왼쪽 끝까지(minX), 모양 폭, 글자 진행 폭.
    /// 진행 폭에는 ")", "日" 같은 글자 양옆 빈 자리가 들어가 좌우 여백이 1~2pt씩 달라 보여서, 빈 알약은 모양 기준으로 맞춘다.
    static func ink(_ s: String, _ font: NSFont) -> (minX: CGFloat, width: CGFloat, advance: CGFloat) {
        guard !s.isEmpty else { return (0, 0, 0) }
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [.font: font]))
        let b = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        return (b.minX, b.width, CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)))
    }
    /// 글자가 알약 끝(반원)에 닿지 않게 두는 여백: 높이의 40%
    static func textEdge(height h: CGFloat) -> CGFloat { (h * 0.4).rounded() + sideExtra }
    /// 왼쪽 글자(보낸 사람, 제목)와 오른쪽 글자(본문, 가수) 사이 간격
    static let textGap: CGFloat = 14
    /// 알림 미리보기의 × 크기와 오른쪽 끝 여백(알약 끝 반원과 동심원)
    static let closeSize: CGFloat = 16
    static func closeInset(height h: CGFloat) -> CGFloat { (h - closeSize) / 2 }
    /// 가운데 캡슐과 사이드 캡슐(디스코드 통화) 사이 간격
    static let splitGap: CGFloat = 6
    /// 사이드 캡슐 폭: 양 끝 여백 + 마이크 + 간격 + 헤드셋(아이콘은 캡슐 끝 곡선과 동심원)
    static func sideWidth(height h: CGFloat) -> CGFloat {
        let icon = iconSize(height: h)
        return (h - icon) + sideExtra * 2 + icon * 2 + iconGap
    }
    /// 음악 캡슐 폭(고정): 알약 높이의 5.2배(알약 24pt에서 125pt, 2026-12-17 상우님: 185pt가 너무 길어 줄임).
    /// 제목 길이에 따라 캡슐이 늘었다 줄었다 하지 않게 고정하고, 넘치는 제목은 끝을 흐리게 자른다. 곡이 바뀔 때의 곡 정보에서만
    /// 제목 전체를 보인다(2026-12-07 사용자 요청).
    static func musicWidth(height h: CGFloat) -> CGFloat { (h * 5.2).rounded() }
    /// 곡 정보에서 제목과 가수 사이 간격(둘을 구분해 보이게 알림의 보낸 사람·본문 간격보다 넓게)
    static let trackGap: CGFloat = 28
    /// 빈 알약에 보일 것(설정 → 디스플레이 → 화면): 비어 있음, 날짜, 시간(2026-12-07 사용자 요청)
    enum IdleInfo: String, CaseIterable, Identifiable {
        /// hidden: 보일 것이 없으면 알약 자체를 숨긴다(2026-12-07 사용자 요청). empty: 빈 알약만 남긴다.
        case hidden, empty, date, time
        var id: Self { self }
        var label: String {
            switch self {
            case .hidden: return String(localized: "숨김")
            case .empty: return String(localized: "빈 알약")
            case .date: return String(localized: "날짜")
            case .time: return String(localized: "시간")
            }
        }
        /// 개발용 --island-idle <hidden|empty|date|time>이 있으면 설정보다 우선한다
        static var current: IdleInfo {
            // 기본은 날짜(2026-12-07 사용자 요청). 설정에서 고른 적이 있으면 그 값을 쓴다.
            IdleInfo(rawValue: LaunchOptions.islandIdle.first ?? AppSettings.string(.islandIdle, "date")) ?? .date
        }
        /// 알약에 보일 글자(date 시각의). 알약 폭은 이 글자에 양 끝 여백(Island.textEdge)을 같게 더한 폭이다
        /// (2026-12-17 상우님: 가장 긴 날짜에 맞춘 고정 폭 대신 글자에 맞춰 좌우 여백을 일정하게).
        func text(at date: Date, clock: ClockFormat = Island.clock) -> String {
            switch self {
            case .hidden, .empty: return ""
            case .date: return NotchView.dateFormatter.string(from: date)
            case .time: return NotchView.timeString(date, clock)
            }
        }
    }
    /// 빈 알약 시계 표기(2026-12-07 상우님): 24시간("22:10", 기본) 또는 12시간("오후 10:10").
    /// 설정 → 디스플레이 → 화면에서 고른다(대기 표시가 시간일 때).
    enum ClockFormat: String, CaseIterable, Identifiable {
        case h24, h12
        var id: Self { self }
        var label: String { self == .h24 ? String(localized: "24시간") : String(localized: "12시간") }
        /// 시간 형식 틀(AppLanguage.formatter): 24시간 "22:10", 12시간은 언어에 따라 "오후 10:10", "10:10 PM"
        var template: String { self == .h24 ? "HHmm" : "hmm" }
    }
    static var clock: ClockFormat { ClockFormat(rawValue: LaunchOptions.islandClock.first ?? AppSettings.string(.islandClock, "h24")) ?? .h24 }
    /// OSD(한/A, 집중 모드) 알약에서 왼쪽 아이콘과 오른쪽 내용 사이 간격
    static let hudGap: CGFloat = 16
    /// 볼륨, 밝기 표시의 알약 폭
    static let levelWidth: CGFloat = 200
    /// 인라인이 넓어질 수 있는 최대 폭(대시보드 폭)
    static let maxWidth: CGFloat = 480
    /// 대시보드 위쪽 줄(날짜, OSD)을 알약보다 이만큼 높여, 큰 모서리(dashboardRadius)에 글자가 걸리지 않게 한다
    static let dashHeaderExtra: CGFloat = 18
    /// 위쪽 줄을 그 높이의 가운데보다 이만큼 내린다(2026-12-30 상우님 시안 C: 위쪽 모서리와 사이가 좁아 보임)
    static let dashHeaderDrop: CGFloat = 5
    /// 알림 센터 위쪽 줄(날짜, 소리 출력, 볼륨 등 표시)의 좌우 여백. 모서리(36pt)가 커서 카드 선(18pt)보다 안쪽에 둔다(2026-12-07 26pt → 2026-12-30 시안 C 32pt)
    static let dashHeaderInset: CGFloat = 32
}

/// 통화 파형(Voice/VoiceWave.swift)의 색과 치수. 2026-12-30 상우님과 시안으로 정함: 한 파형 안에서 왼쪽은 주황(나),
/// 오른쪽은 초록(상대)이 중심이고 가운데에서 교차한다. 아이폰 다이내믹 아일랜드의 통화 파형과 같은 색 뜻이다.
enum VoiceWaveLook {
    /// 내 목소리(마이크). 시스템의 마이크 사용 표시와 같은 주황.
    static let mic = Color(red: 1, green: 0.62, blue: 0.04)
    /// 상대 목소리(디스코드 소리)
    static let speaker = Color(red: 0.19, green: 0.82, blue: 0.35)
    /// 막대 수. 통화만 뜬 표시의 왼쪽 두 칸 폭에 놓는다(한 칸 5개로는 가운데 교차가 읽히지 않았다).
    static let bars = 9
    /// 노치에서는 한 칸을 꽉 채우는 7개(2027-01-02 상우님과 시안으로 정함: 좌우 칸 폭을 같게)
    static let notchBars = 7
    /// 소리가 없는 자리의 점 불투명도
    static let idleOpacity: Double = 0.45
    /// 막대 폭(칸의 7%), 막대 사이 간격(막대 폭의 1.4배), 최대 높이(칸의 60%): 음악 파형(MusicBars)과 같은 비율
    static let barRatio: CGFloat = 0.07
    static let gapRatio: CGFloat = 1.4
    static let heightRatio: CGFloat = 0.6
    /// 주황에서 초록으로 자리 따라 섞은 색(t: 0 주황 ~ 1 초록). 소리가 없는 자리의 점에 쓴다.
    static func blend(_ t: Double) -> Color {
        Color(red: 1 + (0.19 - 1) * t, green: 0.62 + (0.82 - 0.62) * t, blue: 0.04 + (0.35 - 0.04) * t)
    }
}

/// 마이크와 헤드셋을 나란히 둘 때의 맞춤(2027-01-02 상우님과 시안으로 정함). 위아래 끝이 같아도 마이크는 굵은 몸통이 위에,
/// 헤드셋은 굵은 귀마개가 아래에 있어 마이크가 올라가 보인다. 마이크를 조금 작게 하고 아래 끝을 헤드셋에 맞춘다.
enum VoicePairLook {
    static let micScale: CGFloat = 12.5 / 13.5
    /// 작아진 마이크를 내리는 양(기호 크기의 비율)
    static let micDrop: CGFloat = 0.015
    /// 노치 한 칸에 둘을 넣을 때 기호가 차지하는 폭(기호 크기의 비율). 마이크는 칸 왼쪽 끝, 헤드셋은 오른쪽 끝에 붙인다.
    static let micWidth: CGFloat = 0.8, headsetWidth: CGFloat = 1.02
}

/// 타이머의 색(macOS 시계 앱과 같은 주황)
enum TimerLook {
    static let tint = Color(red: 1, green: 0.62, blue: 0.04)
    /// 노치와 그 오른쪽 타이머 알약 사이 간격(노치 위쪽 오목 곡선에 닿지 않게 아일랜드보다 넓게)
    static let notchGap: CGFloat = 10
}

/// 살짝 펼침 알림(화면별 설정, 2026-12-29 상우님과 시안으로 정함)의 치수. 본문은 두 줄까지 보이고, 높이는 줄 수에 맞춘다.
struct PeekMetrics {
    var width: CGFloat
    /// 위쪽 끝에서 보낸 사람 줄까지, 본문에서 아래쪽 끝까지
    var top: CGFloat, bottom: CGFloat
    var icon: CGFloat
    /// 왼쪽 끝에서 아이콘까지, 아이콘에서 글자까지, 글자에서 오른쪽 끝까지
    var leading: CGFloat, gap: CGFloat, trailing: CGFloat
    var titleSize: CGFloat, bodySize: CGFloat
    var radius: CGFloat
    /// 원래 자리에서 아래로 내려오는 거리
    var drop: CGFloat
    /// 메뉴 막대에 자리가 모자랄 때 줄일 수 있는 가장 좁은 폭
    var minWidth: CGFloat

    /// 노치: 화면 윗변에 붙은 채 옆으로 조금만 넓어지고 아래로 내려온다(내용은 노치 아래에)
    static func notch(_ n: CGSize) -> PeekMetrics {
        PeekMetrics(width: n.width + 60, top: n.height + 1, bottom: 14, icon: 28, leading: 14, gap: 10, trailing: 16,
                    titleSize: 12, bodySize: 12, radius: 22, drop: 0, minWidth: n.width + 60)
    }
    /// 아일랜드: 알약이 통째로 조금(11pt) 내려오면서 카드로 커진다
    static let island = PeekMetrics(width: 360, top: 11, bottom: 14, icon: 40, leading: 18, gap: 14, trailing: 20,
                                    titleSize: 13, bodySize: 13, radius: 28, drop: 11, minWidth: 260)
}

/// 인라인 알림(카카오톡, 디스코드)의 크기 규격(2026-12-07 사용자 요청). 보낸 사람과 본문 길이에 따라 폭이 제각각이던 것을
/// 두 가지로 묶는다. 내용이 들어가는 작은 규격을 고르고, 보통에도 안 들어가면 보통에서 글자를 줄인다("…").
/// (처음엔 큼(노치 칸 200, 아일랜드 480)까지 세 가지였는데, 길게 늘어나는 것보다 줄이는 게 낫다고 해서 2026-12-07 뺐다)
/// 긴 알림일수록 읽는 데 오래 걸려 떠 있는 시간도 규격마다 다르다(예전엔 모두 5초라 빨리 닫히는 느낌이었다).
enum NotiSize: Int, CaseIterable {
    case small, medium
    var label: String { [String(localized: "작음"), String(localized: "보통")][rawValue] }
    /// 노치: 노치 양옆 칸 하나의 폭(전체 폭 = 노치 + 칸 × 2)
    var notchWing: CGFloat { [110, 160][rawValue] }
    /// 아일랜드: 이 규격으로 볼 가장 넓은 폭. 실제 폭은 내용에 맞추고 보통(360)을 넘지 않는다(measureNoti).
    var islandWidth: CGFloat { [240, 360][rawValue] }
    /// 필요한 폭(need)이 들어가는 가장 작은 규격(안 들어가면 보통)
    static func fit(_ need: CGFloat, by width: (NotiSize) -> CGFloat) -> NotiSize {
        allCases.first { width($0) >= need } ?? .medium
    }
}

/// 대시보드 카드와 내부 패널(알림, 이모지, 클립보드, 제어 센터)의 공통 시각 규칙.
/// 기존 화면(Dashboard.swift, EmojiPanel.swift, TimerInline.swift, NotchParts.swift)에서 쓰는 값들을 한곳에 모아 둔다.
///
/// 규칙:
///   - 표면: 목록 묶음 카드는 Color(white: 0.12), 기능 카드는 Color.white.opacity(0.08).
///     카드 안에 또 어두운 박스를 중첩하거나 카드 외곽 테두리(stroke)를 두르지 않는다. 같은 묶음 안 항목 구분은 1pt 얇은 선(divider)만 쓴다.
///   - 도형: 아이콘 버튼은 원(Circle), 글자 버튼과 탭 선택은 캡슐(Capsule). 사각 버튼은 쓰지 않는다.
///     그림 썸네일은 SmoothRect와 0.5pt 윤곽(artworkStroke)으로 어두운 배경에 묻히지 않게만 잡는다.
///   - 탭 바: 바깥 캡슐 없이 검은 바탕 위에 두고, 선택된 탭 하나에만 캡슐 배경(tabFill)을 깐다.
///   - 타이포그래피: 정수 pt만 쓴다(제목 14, 본문 13, 헤더·캡슐 12, 보조·시각 11, 미세 수치 10).
///   - 색: 무채색(흰색 불투명도 단계)이 기본. 강조색은 주황(TimerLook.tint)과 빨강(VoiceIcon.red)만 쓴다.
enum DashboardLook {
    // MARK: 표면과 구분선
    /// 목록·묶음 카드 바탕(NotificationGroupCard와 동일)
    static let listCard = Color(white: 0.12)
    /// 기능 카드 바탕(VoiceCard, TimerCard와 동일)
    static let featureCard = Color.white.opacity(0.08)
    /// 묶음 안 항목 구분선(1pt)
    static let divider = Color.white.opacity(0.07)
    /// 선택된 항목의 옅은 강조(테두리 대신 면 밝기로)
    static let selectedRow = Color.white.opacity(0.07)
    /// 검색창 캡슐 바탕(EmojiPanel과 동일)
    static let searchFill = Color.white.opacity(0.1)
    /// 선택된 탭 캡슐 바탕(EmojiPanel과 동일)
    static let tabFill = Color.white.opacity(0.16)
    /// 새 항목의 파란 점(systemBlue 어두운 모드 #0A84FF)과 지름
    static let newDot = Color(red: 0.04, green: 0.52, blue: 1)
    static let newDotSize: CGFloat = 6
    /// 그림(앨범 커버, 썸네일)의 0.5pt 윤곽(Artwork와 동일)
    static let artworkStroke = Color.white.opacity(0.26)

    // MARK: 버튼(원형과 캡슐)
    /// 원형 버튼 바탕(평소, 호버, 눌림)
    static let buttonFill = Color.white.opacity(0.12)
    static let buttonHover = Color.white.opacity(0.22)
    static let buttonPressed = Color.white.opacity(0.24)
    /// 기본 원형 버튼 크기(TimerCard와 동일)
    static let roundButton: CGFloat = 32
    /// 보조 작은 원형 버튼 크기(DismissButton과 동일)
    static let smallButton: CGFloat = 20

    // MARK: 타이포그래피(정수 pt)
    static let titleSize: CGFloat = 14
    static let bodySize: CGFloat = 13
    static let headerSize: CGFloat = 12
    static let captionSize: CGFloat = 11
    static let microSize: CGFloat = 10

    // MARK: 여백과 간격
    static let cardPad: CGFloat = 12
    /// 썸네일·내부 칸을 품는 카드의 안쪽 여백(동심원: 안쪽 반지름 = cardRadius − cardInset)
    static let cardInset: CGFloat = 8
    static let cardGap: CGFloat = 10
    static let itemGap: CGFloat = 12

    static func innerRadius(_ cardRadius: CGFloat, inset: CGFloat = cardInset) -> CGFloat {
        max(cardRadius - inset, 4)
    }
}

/// 대시보드 카드 모서리 반지름(체계마다 다르다). 통화 카드와 알림 묶음 카드가 읽는다.
private struct CardRadiusKey: EnvironmentKey { static let defaultValue: CGFloat = 14 }
extension EnvironmentValues {
    var cardRadius: CGFloat {
        get { self[CardRadiusKey.self] }
        set { self[CardRadiusKey.self] = newValue }
    }
}
