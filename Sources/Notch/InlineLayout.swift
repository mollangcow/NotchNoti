// InlineLayout.swift: 인라인 표시와 빈 모양의 폭, 자리 계산. 여기서만 계산하고, 제어(NotchController)와 화면(NotchView)은 이 값을 쓴다.
//
// 표시마다 정하는 것: 양쪽 칸 폭(wing), 메뉴 막대에 자리가 모자랄 때 줄일 수 있는 폭(inlineMinimum), 그 안의 글자 자리.
// 새 표시를 더하거나 폭 규칙을 바꿀 때는 이 파일만 고친다. 크기와 여백 값 자체는 DesignSystem.swift(InlineMetrics, Island)에 있다.

import Cocoa
import SwiftUI

extension NotchModel {
    // MARK: 글자 폭

    /// 인라인의 굵은 글자(음악 제목, 보낸 사람)와 보통 글자(가수, 알림 본문)의 폭
    func titleWidth(_ s: String) -> CGFloat { textWidth(s, .systemFont(ofSize: inlineTextSize, weight: metrics.textNSWeight)) }
    func bodyWidth(_ s: String) -> CGFloat { textWidth(s, .systemFont(ofSize: inlineTextSize)) }

    // MARK: 양쪽 칸 폭

    /// 볼륨·밝기 표시의 양쪽 칸 폭: 전체 폭이 대시보드(확장 패널)와 같아지게 한다
    var hudWing: CGFloat { max((dashboardWidth - notch.width) / 2, musicWing) }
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

    /// 노치가 없는 화면에서 가운데 정보(음악 제목)가 들어갈 만큼 양쪽 칸에 더할 폭
    func centerExtra(_ k: InlineKind) -> CGFloat {
        guard showsCenterInfo, k == .music || k == .voice || k == .musicVoice else { return 0 }
        let title = centerTitleWidth(k)
        guard title > 0 else { return 0 }
        // 양쪽 칸에는 이미 노치 쪽 간격(musicInnerGap)이 들어 있으므로 내용 폭만 맞추고, 양끝에 2pt씩만 더 띄운다
        return max(0, (title + 4 - notch.width) / 2)
    }

    /// 가운데에 보일 음악 제목의 폭(최대 centerTitleMax). 제목이 없거나 보이스만 있으면 0.
    func centerTitleWidth(_ k: InlineKind) -> CGFloat {
        guard k != .voice, !music.title.isEmpty, !inlineTitleHidden else { return 0 }
        return min(titleWidth(music.title), InlineMetrics.centerTitleMax)
    }

    // MARK: 타이머

    /// 노치 안에 넣는 남은 시간 글자 크기와, 노치 끝에서 글자까지의 여백
    static let timerTextSize: CGFloat = 13
    var timerTextEdge: CGFloat { inlineArtMargin + 2 }
    private func timerWidth(_ s: String, _ size: CGFloat) -> CGFloat { textWidth(s, .monospacedDigitSystemFont(ofSize: size, weight: .semibold)) }
    /// 타이머 알약: 남은 시간 글자와 양 끝 같은 여백. 노치 옆에서도 메뉴 막대 아이콘에 맞춘 시스템 알약 크기로 둔다.
    var timerPillHeight: CGFloat { form == .island ? notch.height : Island.height(menuBar: notch.height) }
    var timerPillTop: CGFloat { form == .island ? 0 : Island.topGap(menuBar: notch.height) }
    func timerPill(_ s: String) -> CGFloat {
        let h = timerPillHeight
        return timerWidth(s, Island.textSize(height: h)) + Island.textEdge(height: h) * 2
    }
    var timerPillWidth: CGFloat { timerPill(timer.widestText) }
    /// 노치 옆에 알약을 두어도 첫 메뉴 막대 아이콘에 닿지 않는지(자리를 모르면 닿지 않는 것으로 본다)
    func timerFits(beside k: InlineKind) -> Bool {
        guard let barRoom else { return true }
        return notch.width / 2 + baseWing(for: k) + sideTimerGap + timerPillWidth <= barRoom.right
    }
    /// 노치 안에 남은 시간을 넣을 때의 칸 폭. 음악과 통화가 함께면 커버 옆(파형 자리), 아니면 한쪽 끝.
    private func timerInsideWing(_ k: InlineKind) -> CGFloat {
        let t = timerWidth(timer.widestText, Self.timerTextSize)
        return k == .musicVoice ? trackTextLeading + t + musicInnerGap : musicInnerGap + max(inlineArtSize, t) + timerTextEdge
    }
    func wing(for k: InlineKind) -> CGFloat {
        let base = baseWing(for: k)
        guard hasNotch, timer.active, joinsTimer(k), !timerFits(beside: k) else { return base }
        return max(base, timerInsideWing(k))
    }

    private func baseWing(for k: InlineKind) -> CGFloat {
        if k == .timerDone { return (peek.width - notch.width) / 2 }
        // 타이머 알약은 날짜 알약보다 좁아도 내용에 맞춘다(알림과 같이)
        if k == .timer, form == .island { return max(0, timerPillWidth - notch.width) / 2 }
        if form == .island, let total = islandTotal(k) { return islandWing(total) }
        let extra = centerExtra(k)
        switch k {
        case .none, .timerDone: return 0
        case .timer: return max(musicWing, timerInsideWing(k))
        case .music: return musicWing + extra
        case .musicVoice: return musicVoiceWing + extra
        case .trackInfo: return trackWing
        // 입력 소스는 지구본과 입력 소스 칸(28pt 칸 수만큼, 또는 지금 글자와 이름)만 들어가는 폭으로 좁힌다
        case .hud:
            switch hud.kind {
            case .input: return inputHUDWing
            case .focus: return musicWing   // 아이콘 칸 + 켬/끔 한 칸
            default: return hudWing
            }
        case .notification: return notiWing
        case .voice: return inputWing + extra   // 왼쪽 디스코드 아이콘, 오른쪽 마이크와 헤드셋 두 칸
        }
    }

    /// 아일랜드 인라인의 전체 폭. 노치처럼 가운데(카메라) 자리를 비우지 않고 내용만큼만 넓힌다.
    /// 왼쪽 묶음, 가운데 글자(음악 제목), 오른쪽 묶음 순서이고, 가운데 글자가 알약 가운데에 오도록
    /// 양쪽 묶음은 더 긴 쪽에 맞춘다. nil이면 따로 재는 종류(곡 정보, 알림: measureTrack, measureNoti).
    func islandTotal(_ k: InlineKind) -> CGFloat? {
        let mg = inlineArtMargin, art = inlineArtSize, gap = musicInnerGap
        let icon = inlineSlotInset + inlineSlotSize   // 왼쪽 칸(디스코드 아이콘)
        func sides(_ l: CGFloat, _ r: CGFloat, _ c: CGFloat) -> CGFloat { max(l, r) * 2 + c }
        switch k {
        case .none: return notch.width
        // 음악 캡슐은 제목 길이와 상관없이 고정 폭(넘치는 제목은 자른다). 통화가 함께여도 가운데 캡슐은 음악만(통화는 사이드 캡슐).
        case .music, .musicVoice: return Island.musicWidth(height: notch.height)
        case .voice: return sides(icon + gap, gap + voiceRightBlock, centerTitleWidth(k))
        case .hud:
            switch hud.kind {
            case .input: return mg + art + Island.hudGap + inputBlock + mg    // 지구본, 간격, 입력 소스 칸
            case .focus: return mg + art + Island.hudGap + art + mg                        // 아이콘, 간격, 켬/끔
            default: return Island.levelWidth
            }
        case .trackInfo, .notification, .timer, .timerDone: return nil
        }
    }

    /// 아일랜드 인라인 전체 폭을 양쪽 칸 폭으로 바꾼다(빈 알약보다 좁아지지 않고, 대시보드 폭을 넘지 않는다)
    func islandWing(_ total: CGFloat) -> CGFloat {
        // 빈 알약에 날짜·시간을 보이면 그 폭보다도 좁아지지 않게 한다(한/A 표시 등이 떴을 때 줄어들지 않게)
        (min(max(total, idleWidth), Island.maxWidth) - notch.width) / 2
    }

    /// 알림(displayTitle, displayBody)의 크기 규격과 칸 폭을 잰다.
    /// 노치의 폭은 두 가지 규격(NotiSize) 중 내용이 들어가는 작은 것으로 고정한다(글자 폭에 따라 제각각이지 않게, 넘치면 "…").
    /// 아일랜드는 폭을 내용에 맞추고(가운데가 비어 보여서, 2026-12-29 상우님 요청) 규격은 떠 있는 시간에만 쓴다.
    func measureNoti() {
        if notiPeek {
            notiWing = (peek.width - notch.width) / 2
            notiSize = peekLines(width: peek.width) > 1 ? .medium : .small   // 떠 있는 시간만 규격을 따른다
            return
        }
        let lead = metrics.notiTextLeading, trail = metrics.notiTextTrailing
        let title = titleWidth(displayTitle), body = bodyWidth(displayBody)
        if form == .island {
            // 아이콘 + 보낸 사람 + 간격 + 본문 + 끝 여백. 가장 넓은 규격(보통)까지만 넓히고, 짧으면 날짜 알약보다 좁아져도 된다.
            let need = lead + (displayTitle.isEmpty ? 0 : title) + islandNotiGap + (displayBody.isEmpty ? 0 : body) + trail
            notiSize = NotiSize.fit(need, by: { $0.islandWidth })
            notiWing = (min(max(need, notch.width), NotiSize.medium.islandWidth) - notch.width) / 2
        } else {
            // 왼쪽 칸: 바깥 여백 + 아이콘 + 간격 8 + 보낸 사람 + 노치 쪽 간격. 오른쪽 칸: 노치 쪽 간격 + 본문 + 바깥 여백.
            // 좌우 칸은 더 긴 쪽에 맞춘 같은 폭이다.
            notiSize = NotiSize.fit(max(lead + title + musicInnerGap, musicInnerGap + body + trail), by: { $0.notchWing })
            notiWing = notiSize.notchWing
        }
    }

    /// 곡 정보의 칸 폭을 잰다. 노치는 대시보드(확장 패널) 폭과 같게 두고, 제목·가수가 그 폭에 안 들어가면 끝을 "…"로 줄인다.
    func measureTrack(_ m: MusicState) {
        guard form == .island else { trackWing = max((dashboardWidth - notch.width) / 2, musicWing); return }
        // 아일랜드: 대시보드 폭까지 늘 넓히지 않고 커버 + 제목 + 간격 + 가수 + 파형만큼만(통화 중이어도 마이크·헤드셋은 사이드 캡슐에 있다).
        // 제목과 가수가 짧아도 음악 캡슐(고정 폭)보다 좁아지지 않게 한다(곡 정보 → 음악으로 돌아갈 때 줄었다 늘지 않게)
        let total = trackTextLeading + titleWidth(m.title) + Island.trackGap + bodyWidth(m.artist) + trackTextTrailing
        trackWing = islandWing(max(total, Island.musicWidth(height: notch.height)))
    }

    // MARK: 전체 폭과 자리

    /// 폭이 w인 모양 안에서 인라인 내용이 시작하는 자리(왼쪽 끝에서). 모양이 넓어지고 좁아지는 동안에도 가장자리에 붙어 움직인다.
    func inlineEdge(in w: CGFloat) -> CGFloat { (w - inlineWidth) / 2 }
    /// 폭이 w인 모양 안에서 대시보드 내용이 시작하는 자리
    func dashEdge(in w: CGFloat) -> CGFloat { (w - activeDashboardWidth) / 2 }
    /// 볼륨, 밝기, 입력 소스, 집중 모드가 쓰는 폭. 대시보드가 열려 있으면 대시보드 폭 양 끝에 둔다.
    var hudSpan: CGFloat { dashboard ? activeDashboardWidth : inlineWidth }
    /// 그 표시의 바깥 여백: 노치는 인라인과 같은 여백, 아일랜드 대시보드는 큰 모서리를 피해 대시보드 안쪽 여백
    func hudEdge(in w: CGFloat) -> CGFloat {
        (w - hudSpan) / 2 + (dashboard && form == .island ? dashHeaderInset : inlineArtMargin)
    }

    /// 검은 모양의 폭. 대시보드가 열려 있으면 늘 대시보드 폭이다(그동안 인라인 줄은 숨기므로, 넓은 알림 인라인이 와도
    /// 대시보드가 따라 넓어지지 않게 한다). 인라인이면 노치 + 양쪽 칸, 비어 있으면 빈 모양 폭.
    var shapeWidth: CGFloat {
        if dashboard { return activeDashboardWidth }
        return inline != .none ? inlineWidth : idleWidth
    }

    // MARK: 메뉴 막대 아이콘을 피하는 자리(MenuBarRoom.swift)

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
        return barRoom.place(w, side: sideTotal, minimum: inlineMinimum(w))
    }
    var idlePlace: (width: CGFloat, shift: CGFloat, fits: Bool) {
        let w = idleWidth
        guard let barRoom, form == .island else { return (w, 0, true) }
        return barRoom.place(w, minimum: w)   // 날짜와 시간은 줄이지 않고, 안 들어가면 숨긴다(shapeVisible)
    }
    /// 줄일 수 있는 가장 좁은 폭: 음악은 커버와 파형, 볼륨과 밝기는 짧은 막대, 글자 표시는 몇 글자. 나머지는 줄일 것이 없다.
    private func inlineMinimum(_ full: CGFloat) -> CGFloat {
        switch inline {
        case .music, .musicVoice: return (inlineSlotInset + inlineSlotSize) * 2 + coverWaveGap
        case .notification: return notiPeek ? peek.minWidth : 120
        case .trackInfo: return 120
        case .hud: return hud.kind == .volume || hud.kind == .brightness ? 100 : full
        case .timerDone: return peek.minWidth
        case .voice, .timer, .none: return full
        }
    }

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

    // MARK: 살짝 펼침 알림(치수는 DesignSystem.swift의 PeekMetrics)

    var peek: PeekMetrics { form == .notch ? .notch(notch) : .island }
    /// 지금 살짝 펼친 알림을 보이는 중인지(알림 센터가 열리면 그쪽 목록에 보이므로 아님)
    var peekShown: Bool { ((inline == .notification && notiPeek) || inline == .timerDone) && !dashboard }
    /// 화면 윗변에서 모양 윗변까지: 살짝 펼친 아일랜드는 조금 내려온다
    var shapeTopGap: CGFloat { style.topGap + (peekShown ? peek.drop : 0) }
    /// 글자 폭(지금 폭에서 아이콘과 여백을 뺀 나머지)
    var peekTextWidth: CGFloat { peekTextWidth(inlineWidth) }
    private func peekTextWidth(_ w: CGFloat) -> CGFloat { w - peek.leading - peek.icon - peek.gap - peek.trailing }
    private func peekLines(width w: CGFloat) -> Int {
        if inline == .timerDone { return 1 }
        let font = NSFont.systemFont(ofSize: peek.bodySize)
        return textHeight(displayBody, font, width: peekTextWidth(w)) > textHeight("가A", font, width: 1000) * 1.5 ? 2 : 1   // 번역 안 함: 줄 높이 재기
    }
    /// 모양 높이: 본문 한 줄이나 두 줄에 맞춘다. 아이콘 위아래에 10pt는 남긴다.
    var peekHeight: CGFloat {
        let title = textHeight("가A", .systemFont(ofSize: peek.titleSize, weight: metrics.textNSWeight), width: 1000)   // 번역 안 함: 줄 높이 재기
        let line = textHeight("가A", .systemFont(ofSize: peek.bodySize), width: 1000)   // 번역 안 함: 줄 높이 재기
        let text = peek.top + title + 1 + line * CGFloat(peekLines(width: inlineWidth)) + peek.bottom
        return max(text, (form == .notch ? notch.height : 10) + peek.icon + 10)
    }

    // MARK: 글자와 막대 자리

    /// 대시보드 맨 위 줄에서 아일랜드가 위쪽 줄을 높인 만큼 내용을 내리는 양(가운데로)
    var dashHeaderShift: CGFloat { dashboard ? dashHeaderExtra / 2 + (hasNotch ? 0 : Island.dashHeaderDrop) : 0 }
    /// 곡 정보 글자 자리: 왼쪽 끝에서 제목까지(커버 다음), 오른쪽 끝에서 가수까지(파형, 통화 중 노치는 마이크·헤드셋 다음).
    /// 폭(measureTrack)과 자리(trackRooms)가 같이 쓴다.
    var trackTextLeading: CGFloat { inlineSlotInset + inlineSlotSize + InlineMetrics.trackTextGap }
    var trackTextTrailing: CGFloat {
        (voiceLayout ? voiceRightBlock : inlineSlotInset + inlineSlotSize) + InlineMetrics.trackTextGap
    }

    /// 곡 정보의 제목 폭과 가수 폭(자리는 trackTextLeading, trackTextTrailing)
    var trackRooms: (title: CGFloat, artist: CGFloat) {
        if form == .notch {
            // 노치: 가운데 노치(카메라) 자리를 피해 제목은 왼쪽 칸, 가수는 오른쪽 칸에만 둔다
            let half = (inlineWidth - notch.width) / 2
            return (max(0, half - trackTextLeading), max(0, half - trackTextTrailing))
        }
        // 아일랜드: 가운데에 피할 자리가 없어 제목과 가수가 한 줄을 나눠 쓴다(제목 먼저, 가수는 남는 폭)
        let avail = max(0, inlineWidth - trackTextLeading - trackTextTrailing - Island.trackGap)
        let tw = titleWidth(music.title), aw = bodyWidth(music.artist)
        let l = min(tw, max(avail - aw, avail * 0.6))
        // 메뉴 막대에 자리가 모자라 가수가 "…"만 남으면 가수를 빼고 제목에 다 준다
        if avail - l < min(aw, 28) { return (min(tw, avail + Island.trackGap), 0) }
        return (l, max(0, avail - l))
    }

    /// 아일랜드 음악 제목의 폭과 자리: 곡 정보에서는 커버 다음, 음악 캡슐에서는 가운데.
    /// 메뉴 막대에 자리가 모자라 캡슐이 좁아지면 제목도 그만큼 줄고, 한 글자도 안 들어가면 뺀다.
    func islandTitlePlace(in w: CGFloat) -> (x: CGFloat, width: CGFloat, cut: Bool) {
        let tw = titleWidth(music.title)
        if inline == .trackInfo {
            let rooms = trackRooms
            let width = max(0, rooms.title)
            return (inlineEdge(in: w) + trackTextLeading, width, tw > width + 0.5)
        }
        let room = min(centerTitleLimit, inlineWidth - (inlineSlotInset + inlineSlotSize + musicInnerGap) * 2 - 4)
        let width = max(0, room < 16 ? 0 : min(tw, room))
        return ((w - width) / 2, width, tw > width + 0.5)
    }

    /// 아일랜드 알림의 보낸 사람과 본문 사이 간격. 둘 중 하나가 없으면(보낸 사람 비공개) 띄우지 않는다.
    var islandNotiGap: CGFloat { displayTitle.isEmpty || displayBody.isEmpty ? 0 : Island.textGap }
    /// 아일랜드 알림에 본문이 들어갈지. 메뉴 막대에 자리가 모자라 본문이 조각만 남으면 빼고 보낸 사람만 보인다.
    var islandBodyFits: Bool {
        if displayBody.isEmpty { return false }
        if displayTitle.isEmpty || inlineWidth >= NotiSize.small.islandWidth { return true }
        let left = inlineWidth - metrics.notiTextLeading - metrics.notiTextTrailing - islandNotiGap - titleWidth(displayTitle)
        return left >= min(bodyWidth(displayBody), 28) - 0.5
    }

    /// 볼륨, 밝기 막대의 폭과 오른쪽 여백(표시 폭 hudSpan의 끝에서, 아이콘 쪽 바깥 여백보다 넉넉하게)
    var levelBar: (width: CGFloat, trailing: CGFloat) {
        let islandDash = form == .island && dashboard
        let trailing = islandDash ? dashHeaderInset : levelBarTrailing
        if form == .notch { return (max((hudSpan - notch.width) / 2 - musicInnerGap - trailing, 0), trailing) }
        // 아일랜드 대시보드: 노치처럼 오른쪽 절반. 인라인: 가운데에 피할 자리가 없어 아이콘 오른쪽부터 끝까지.
        if islandDash { return (max(hudSpan / 2 - trailing, 0), trailing) }
        return (max(hudSpan - inlineArtMargin - inlineArtSize - musicInnerGap - trailing, 0), trailing)
    }
}
