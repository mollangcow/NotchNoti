// DisplayPreviews.swift: 설정 → 디스플레이의 미리보기(표시 화면, 대기 표시, 알림 센터 열기)

import SwiftUI

/// 미리보기 비율(PreviewStage.swift)
private let k = NP.k

// MARK: - 디스플레이: 알림 센터 열기

/// 알림 센터 여는 방법 미리보기: 마우스 커서가 노치로 올라간다.
/// 마우스 오버면 올리자마자 알림 센터가 펼쳐지고, 클릭이면 올려도 그대로 있다가 눌러야 펼쳐진다. 커서가 벗어나면 닫힌다.
struct OpenModePreview: View {
    /// "hover" 또는 "click"
    let mode: String
    @State private var open = false
    @State private var cursor = CGPoint.zero
    @State private var pressed = false
    @State private var ripple = false
    @State private var restart = 0

    private var click: Bool { mode == "click" }
    /// 펼친 알림 센터 높이: 위쪽 줄(노치 높이) + 8 + 카드 + 아래 여백 18
    private var dashH: CGFloat { NP.notchH + (8 + 86 + 18) * k }
    private var start: CGPoint { CGPoint(x: NP.screenW * 0.72, y: dashH + 34 * k) }
    private var target: CGPoint { CGPoint(x: NP.screenW / 2 + 30 * k, y: NP.notchH * 0.55) }

    var body: some View {
        Stage(caption: click ? String(localized: "올려도 그대로, 눌러야 열림") : String(localized: "마우스를 올리면 바로 열림")) {
            Bezel(height: dashH + 56 * k) {
                ZStack(alignment: .top) {
                    Notch(width: open ? NP.dashW : NP.notchW, height: open ? dashH : NP.notchH,
                          radius: open ? NP.dashRadius : NP.idleRadius, ear: open ? NP.dashEar : NP.idleEar) {
                        panel.frame(width: NP.dashW, height: dashH, alignment: .top)
                            .opacity(open ? 1 : 0)
                            .animation(open ? .easeOut(duration: 0.25).delay(0.1) : .easeOut(duration: 0.1), value: open)
                    }
                    // 누를 때 퍼지는 원
                    Circle().stroke(Color.white.opacity(ripple ? 0 : 0.9), lineWidth: 2)
                        .frame(width: ripple ? 34 : 6, height: ripple ? 34 : 6)
                        .position(cursor)
                        .opacity(click ? 1 : 0)
                    Image(systemName: "cursorarrow")
                        .font(.system(size: 17))
                        .foregroundStyle(Color.black)
                        .shadow(color: .white, radius: 0.6)
                        .shadow(color: .white, radius: 0.6)
                        .scaleEffect(pressed ? 0.82 : 1, anchor: .topLeading)
                        // 화살표 끝이 cursor 자리에 오게
                        .position(x: cursor.x + 5, y: cursor.y + 8)
                }
                .frame(width: NP.screenW, height: dashH + 56 * k, alignment: .top)
            }
        }
        .task(id: "\(restart)-\(mode)") { await play() }
    }

    private func play() async {
        func wait(_ s: Double) async -> Bool {
            try? await Task.sleep(for: .seconds(s))
            return !Task.isCancelled
        }
        var t = Transaction(); t.disablesAnimations = true
        withTransaction(t) { open = false; cursor = start; pressed = false; ripple = false }
        while !Task.isCancelled {
            guard await wait(0.6) else { return }
            withAnimation(.easeInOut(duration: 0.7)) { cursor = target }
            guard await wait(0.8) else { return }
            if click {
                // 올려 둔 채로는 열리지 않는다
                guard await wait(0.7) else { return }
                withAnimation(.easeOut(duration: 0.08)) { pressed = true }
                withTransaction(t) { ripple = false }
                withAnimation(.easeOut(duration: 0.45)) { ripple = true }
                guard await wait(0.12) else { return }
                withAnimation(.easeOut(duration: 0.12)) { pressed = false }
            } else {
                guard await wait(0.15) else { return }
            }
            withAnimation(dashAnim) { open = true }
            guard await wait(1.9) else { return }
            withAnimation(.easeInOut(duration: 0.6)) { cursor = start }
            guard await wait(0.35) else { return }
            withAnimation(dashAnim) { open = false }
            guard await wait(1.0) else { return }
            withTransaction(t) { ripple = false }
        }
    }

    /// 펼친 알림 센터: 왼쪽 위 날짜, 알림 카드 하나(실제 카드를 k배로 줄인 모양)
    private var panel: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(NotchView.dateFormatter.string(from: Date()))
                .font(.system(size: 13 * k, weight: .semibold).monospacedDigit())
                .foregroundStyle(Color.white.opacity(0.75))
                .frame(height: NP.art)
                .padding(.leading, NP.dashPad)
                .frame(height: NP.notchH, alignment: .top)
            HStack(alignment: .top, spacing: 12 * k) {
                appArt(appIcon("com.kakao.KakaoTalkMac"))
                VStack(alignment: .leading, spacing: 3 * k) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("홍길동").font(.system(size: 14 * k, weight: .semibold))
                        Spacer()
                        Text("지금").font(.system(size: 11 * k)).foregroundStyle(Color.white.opacity(0.45))
                    }
                    Text("내일 봐요").font(.system(size: 13 * k)).foregroundStyle(Color.white.opacity(0.8))
                }
            }
            .foregroundStyle(Color.white)
            .padding(12 * k)
            .frame(height: 86 * k, alignment: .center)
            .background(RoundedRectangle(cornerRadius: 14 * k, style: .continuous).fill(Color(white: 0.12)))
            .padding(.top, 8 * k)
            .padding(.horizontal, NP.dashPad)
        }
    }
}

// MARK: - 디스플레이: 표시 화면

/// 표시 화면 미리보기: 연결된 화면을 모두 나란히 그리고, NotchNoti가 뜨는 화면에만
/// 노치 또는 아일랜드(노치 없는 화면)가 음악을 띄운 모습으로 보인다. 화면이 많으면 줄여 그린다.
struct DisplaysPreview: View {
    let screens: [ScreenInfo.Connected]
    /// 노치를 띄우는 화면 ID
    let targets: [String]
    private static let size = CGSize(width: 214, height: 148), room: CGFloat = 440

    var body: some View {
        let n = CGFloat(max(1, screens.count)), gap: CGFloat = n > 2 ? 12 : 26
        let k = min(1, (Self.room - gap * (n - 1)) / (n * Self.size.width))
        HStack(alignment: .bottom, spacing: gap) {
            ForEach(screens) { s in device(s, on: targets.contains(s.id), scale: k) }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .animation(inlineAnim, value: targets)
    }

    private func device(_ s: ScreenInfo.Connected, on: Bool, scale: CGFloat) -> some View {
        VStack(spacing: 8) {
            VStack(spacing: 0) {
                screen(laptop: s.builtin, notch: s.hasNotch, on: on)
                if s.builtin {
                    // 맥북 아랫면
                    UnevenRoundedRectangle(bottomLeadingRadius: 4, bottomTrailingRadius: 4, style: .continuous)
                        .fill(Color(white: 0.72))
                        .frame(width: 214, height: 6)
                } else {
                    // 모니터 받침대
                    Rectangle().fill(Color(white: 0.72)).frame(width: 26, height: 14)
                    Capsule().fill(Color(white: 0.66)).frame(width: 74, height: 4)
                }
            }
            .frame(width: Self.size.width, height: Self.size.height, alignment: .bottom)
            .scaleEffect(scale)
            .frame(width: Self.size.width * scale, height: Self.size.height * scale)
            VStack(spacing: 2) {
                Text(verbatim: s.name).lineLimit(1).truncationMode(.middle)
                HStack(spacing: 4) {
                    Image(systemName: on ? "checkmark.circle.fill" : "minus.circle")
                        .foregroundStyle(on ? Color.green : Color.secondary)
                    Text(on ? (s.hasNotch ? "노치" : "아일랜드") : "표시 안 함").foregroundStyle(.secondary)
                }
            }
            .font(.caption)
            .frame(width: Self.size.width * scale)
        }
    }

    /// 화면 하나: 검은 베젤, 바탕화면, 메뉴 막대, (노치 있는 화면) 실제 노치. 켜져 있으면 음악(커버와 파형)이 뜬 노치나 아일랜드.
    private func screen(laptop: Bool, notch: Bool, on: Bool) -> some View {
        let w: CGFloat = laptop ? 190 : 200, h: CGFloat = laptop ? 118 : 120, bar: CGFloat = 9
        return ZStack(alignment: .top) {
            LinearGradient(colors: [Color(red: 0.30, green: 0.36, blue: 0.74), Color(red: 0.58, green: 0.42, blue: 0.74),
                                    Color(red: 0.93, green: 0.58, blue: 0.55)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            Color.white.opacity(0.14).frame(height: bar)
            if notch {
                // 실제 노치(늘 있음). NotchNoti가 뜨면 양옆으로 늘어나 음악을 보인다.
                miniInline(width: on ? 78 : 30, height: bar + 1, on: on, island: false)
            } else if on {
                miniInline(width: 58, height: bar - 2, on: true, island: true).padding(.top, 1)
            }
        }
        .frame(width: w, height: h)
        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        .padding(5)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color(white: 0.07)))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Color(white: 0.62), lineWidth: 1))
        .opacity(on ? 1 : 0.55)
    }

    /// 작은 노치(아래만 둥근) 또는 아일랜드(알약). 켜져 있으면 왼쪽 커버, 오른쪽 파형 막대.
    private func miniInline(width: CGFloat, height: CGFloat, on: Bool, island: Bool) -> some View {
        HStack(spacing: 0) {
            RoundedRectangle(cornerRadius: 1.5).fill(Color(red: 0.93, green: 0.27, blue: 0.36))
                .frame(width: height - 3, height: height - 3)
            Spacer(minLength: 0)
            HStack(spacing: 1) {
                ForEach([0.5, 0.9, 0.6, 0.8], id: \.self) { v in
                    Capsule().fill(Color(red: 0.93, green: 0.27, blue: 0.36)).frame(width: 1.2, height: (height - 3) * v)
                }
            }
        }
        .padding(.horizontal, island ? 3 : 4)
        .opacity(on ? 1 : 0)
        .frame(width: width, height: height)
        .background(island
                    ? AnyShape(Capsule()).fill(Color.black)
                    : AnyShape(UnevenRoundedRectangle(bottomLeadingRadius: 3, bottomTrailingRadius: 3, style: .continuous)).fill(Color.black))
    }
}

// MARK: - 디스플레이: 아일랜드 대기 표시

/// 아일랜드 대기 표시 미리보기: 노치 없는 외장 모니터의 메뉴 막대(30pt)에 보일 것이 없을 때의 알약.
/// 숨김이면 알약이 없고, 빈 알약, 날짜, 시간이면 실제 아일랜드 치수(알약 26pt, 폭은 가장 긴 글자 기준)를 k배로 줄여 그린다.
struct IdlePreview: View {
    let info: Island.IdleInfo
    var clock: Island.ClockFormat = .h24

    var body: some View {
        let h = Island.height(menuBar: 30)
        let size = Island.textSize(height: h)
        // 실제 알약과 같게: 빈 알약은 고정 폭, 날짜와 시간은 지금 글자 + 양 끝 같은 여백
        let shown = info.text(at: Date(), clock: clock)
        let ink = Island.ink(shown, .monospacedDigitSystemFont(ofSize: size, weight: Island.textNSWeight))
        let w = shown.isEmpty ? Island.idleWidth(height: h) : ceil(ink.width) + Island.idleTextMargin(height: h) * 2
        let text = info == .date ? NotchView.dateFormatter.string(from: Date())
            : (info == .time ? NotchView.timeString(Date(), clock) : "")
        VStack(spacing: 6) {
            Bezel(height: 30 * k + 26 * k, barHeight: 30 * k) {
                ZStack {
                    if info != .hidden {
                        Text(text)
                            .font(.system(size: size * k, weight: Island.textWeight).monospacedDigit())
                            .foregroundStyle(Color.white)
                            .lineLimit(1)
                            .contentTransition(.identity)
                            .offset(x: (ink.advance / 2 - (ink.minX + ink.width / 2)) * k)   // 글자 모양을 가운데로(실제 알약과 같게)
                            .frame(width: w * k, height: h * k)
                            .background(NotchShape(top: 0, bottom: h * k / 2, island: true).fill(Color.black.opacity(Island.fillOpacity)))
                            .transition(.opacity.combined(with: .scale(scale: 0.8)))
                    }
                }
                .padding(.top, Island.topGap(menuBar: 30) * k)
            }
            Text(caption).font(.caption2).foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity)   // 줄 가운데에(다른 미리보기와 같게)
        .padding(.vertical, 4)
        .animation(inlineAnim, value: info)
        .animation(inlineAnim, value: clock)
    }

    private var caption: String {
        switch info {
        case .hidden: return String(localized: "보일 것이 없으면 알약도 숨김")
        case .empty: return String(localized: "작은 빈 알약")
        case .date: return String(localized: "오늘 날짜")
        case .time: return String(localized: "지금 시각, 매분 바뀜")
        }
    }
}
