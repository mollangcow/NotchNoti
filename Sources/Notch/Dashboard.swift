// Dashboard.swift: 마우스를 올리면 펼쳐지는 대시보드: 음악 카드, 디스코드 보이스 카드, 알림 목록과 버튼.

import Cocoa
import SwiftUI
import Combine
import CoreAudio

// MARK: - 대시보드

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

/// 대시보드의 디스코드 보이스 카드: 연결 상태와 노치 표시 숨기기, 마이크, 헤드셋, 연결 끊기 버튼
struct VoiceCard: View {
    let state: VoiceState
    /// 노치와 아일랜드의 통화 표시를 숨겼는지
    var hidden = false
    var onAction: (VoiceAction) -> Void
    var onHide: () -> Void = {}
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
            // 노치와 아일랜드의 통화 표시 숨기기(2026-12-08 시안 B3): 배경 없이, 보일 때 흰색 눈, 숨기면 끊기 버튼과 같은 빨간 사선 눈
            Button(action: onHide) {
                Image(systemName: hidden ? "eye.slash" : "eye")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(hidden ? VoiceIcon.red : Color.white)
                    .frame(width: 26, height: 26)
                    .contentShape(Circle())
            }
            .buttonStyle(VoiceButtonStyle(hoverFill: Color.white.opacity(0.12)))
            .help(hidden ? "노치에 통화 표시 다시 보이기" : "노치에서 통화 표시 숨기기")
            button(state.muted ? "mic.slash.fill" : "mic.fill", on: state.muted, help: String(localized: "마이크")) { onAction(.toggleMute) }
            button("headphones", on: state.deafened, slash: state.deafened, help: String(localized: "헤드셋")) { onAction(.toggleDeafen) }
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
        let mic = state.muted ? String(localized: "마이크 꺼짐") : String(localized: "마이크 켜짐")
        let head = state.deafened ? String(localized: "헤드셋 꺼짐") : String(localized: "헤드셋 켜짐")
        return String(localized: "\(mic), \(head)")   // 두 상태를 잇는 문장 부호도 언어마다(일본어는 "、")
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
    /// 대시보드에서 생긴 동작을 컨트롤러로 보낸다(NotchActions.swift)
    var send: (NotchViewAction) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if model.controlDrawerShown {
                ControlCenterDrawer(model: model, send: send)
                    .padding(.bottom, NotchModel.controlDrawerGap)
                    .transition(.asymmetric(
                        insertion: .opacity.combined(with: .move(edge: .top)),
                        removal: .opacity.animation(easeOutAnim(0.14))))
            }
            VStack(alignment: .leading, spacing: model.dashSectionGap) {   // 음악 플레이어와 알림 목록 사이(옆선 홈 위치와 같아야 한다)
                if model.music.hasTrack {
                    // 아일랜드는 플레이어도 카드로 감싼다(노치는 옆선 홈으로 나누어 카드 없이 둔다)
                    MusicCard(music: model.music, modes: model.modes, artSize: model.cardArtSize, tint: model.musicTint,
                              output: model.showsMusicOutput ? model.currentOutput : nil,
                              onAction: { send(.music($0)) }, onOutput: { send(.outputMenu) })
                        .padding(model.musicCardInset)
                        .background {
                            if model.musicCardInset > 0 {
                                RoundedRectangle(cornerRadius: model.style.cardRadius, style: .continuous).fill(Color(white: 0.08))
                            }
                        }
                        .opacity(model.cardLeaving ? 0 : 1)
                        .transition(.opacity)
                }
                if model.voice.connected {
                    VoiceCard(state: model.voice, hidden: model.voiceHidden, onAction: { send(.voice($0)) }, onHide: { send(.toggleVoiceHidden) })
                }
                if model.timerCardShown {
                    TimerCard(state: model.timer) { send(.timer($0)) }
                }
                notificationList
            }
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
                    ClearAllButton(action: { send(.clearAll) })
                }
            }
            if model.notifications.isEmpty {
                Text("알림 없음")
                    .font(.system(size: 12))
                    .foregroundStyle(Color.white.opacity(0.5))
                    // 아일랜드는 아래 모서리가 크고(36pt) 묶음 사이 간격이 좁아(10pt), 알림이 없으면 위 묶음(음악, 통화)과의
                    // 사이 홈이 아래 모서리 곡선과 겹쳐 그려지지 않았다(2026-12-08). 홈 아래로 모서리 곡선 + 홈 절반만큼
                    // 자리가 남게 위아래를 더 띄운다. 노치는 간격(24pt)이 넓어 예전 그대로.
                    .padding(.vertical, model.form == .island ? 12 : 6)
                    .frame(maxWidth: .infinity)   // 가운데 정렬
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 10) {
                        ForEach(groups(), id: \.bundle) { g in
                            NotificationGroupCard(items: g.items, expanded: model.expandedGroups.contains(g.bundle),
                                                  quiet: NotiSources.rule(g.bundle).isQuiet,
                                                  onToggle: { send(.toggleGroup(g.bundle)) }, onOpen: { send(.openItem($0)) },
                                                  onDismiss: { send(.dismissItem($0)) }, onClear: { send(.clearGroup(g.bundle)) })
                                // 지울 때는 제자리에서 빠르게 사라진다(위로 밀면 윗 카드와 겹쳐 보인다)
                                .transition(.asymmetric(insertion: .opacity.combined(with: .move(edge: .top)),
                                                        removal: .opacity.animation(.easeIn(duration: 0.14 * animScale))))
                        }
                    }
                    .background(GeometryReader { geo in
                        Color.clear.preference(key: ListHeightKey.self, value: geo.size.height)
                    })
                }
                .scrollContentBackground(.hidden)
                .modifier(ScrollEdgeFade())
                .frame(height: min(model.dashListHeight, model.listMaxHeight(hasMusic: model.music.hasTrack)))
                // 내용 높이를 잰 뒤에 바뀌는 목록 영역 높이도 같은 곡선으로 움직여 덜컥거리지 않게 한다
                .onPreferenceChange(ListHeightKey.self) { h in
                    guard abs(h - model.dashListHeight) > 0.5 else { return }
                    withAnimation(groupAnim) { model.dashListHeight = h }
                }
            }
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
        // 조용한 앱은 알림이 새로 와도 위로 올라오지 않고 늘 맨 아래에 둔다
        let isQuiet = { NotiSources.rule($0).isQuiet }
        let loud = order.filter { !isQuiet($0) }, quiet = order.filter(isQuiet)
        return (loud + quiet).map { ($0, byApp[$0]!) }
    }
}

/// 스크롤 목록의 위아래 끝을 서서히 흐려 사라지게 한다(2026-12-30 상우님 요청: 카드가 끝에서 뚝 잘려 보임).
/// 그쪽에 가려진 내용이 있을 때만 흐리고, 끝까지 스크롤하면 흐림도 함께 없어져 마지막 알림이 또렷하게 보인다.
struct ScrollEdgeFade: ViewModifier {
    static let topHeight: CGFloat = 24, bottomHeight: CGFloat = 48
    /// 흐린 정도(0 없음, 1 끝에서 완전히 사라짐)
    struct Amount: Equatable { var top: CGFloat = 0, bottom: CGFloat = 0 }
    @State private var amount = Amount()

    /// 이만큼까지는 가려져 있어도 흐리지 않는다(알림 센터가 열리면서 목록이 2pt쯤 밀린 채 멈출 때가 있어 첫 카드가 어두워졌다)
    static let slack: CGFloat = 4
    /// 위와 아래에 가려진 길이 → 흐린 정도. 흐림 높이만큼 더 가려져 있으면 가장 진하다.
    static func amount(hiddenAbove: CGFloat, hiddenBelow: CGFloat) -> Amount {
        Amount(top: min(1, max(0, (hiddenAbove - slack) / topHeight)), bottom: min(1, max(0, (hiddenBelow - slack) / bottomHeight)))
    }

    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: Amount.self) { g in
                Self.amount(hiddenAbove: g.contentOffset.y, hiddenBelow: g.contentSize.height - g.contentOffset.y - g.containerSize.height)
            } action: { _, new in amount = new }
            .mask {
                VStack(spacing: 0) {
                    fade(amount.top, to: .top).frame(height: Self.topHeight)
                    Color.black
                    fade(amount.bottom, to: .bottom).frame(height: Self.bottomHeight)
                }
            }
    }

    /// 가운데 색을 하나 더 두어 직선보다 부드럽게 사라지게 한다
    private func fade(_ a: CGFloat, to edge: UnitPoint) -> LinearGradient {
        LinearGradient(colors: [.black, .black.opacity(1 - a * 0.4), .black.opacity(1 - a)],
                       startPoint: edge == .top ? .bottom : .top, endPoint: edge)
    }
}

/// 소리 출력 기기 버튼: 음악 카드의 가수 아래에 지금 기기의 기호와 이름(2026-12-30 상우님 시안 B, 예전에는 알림 센터 오른쪽 위에 기호만).
/// 누르면 기기를 바꾸는 메뉴가 뜬다. 이름이 길면 끝을 "…"로 줄이고, 전체 이름은 도움말로 보인다.
struct OutputButton: View {
    let device: AudioOutputDevice
    let action: () -> Void
    @State private var hovering = LaunchOptions.demoHoverControls
    /// 마우스를 올렸을 때 배경이 글자 밖으로 나가는 폭. 기호의 왼쪽 끝은 제목, 가수와 같은 선에 둔다.
    private static let outset: CGFloat = 7

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: device.symbol)
                    .font(.system(size: 12, weight: .semibold))
                    .symbolRenderingMode(.monochrome)
                    .contentTransition(.symbolEffect(.replace))
                Text(verbatim: device.name)
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(Color.white)
            .opacity(hovering ? 0.9 : 0.45)   // 색이 아니라 전체 투명도로: 노트북 기호는 색 투명도를 따르지 않고 글자보다 밝았다
            .padding(.horizontal, Self.outset)
            .frame(height: 22)
            .contentShape(Capsule())
        }
        .buttonStyle(CapsuleHoverStyle(hovering: hovering))
        .padding(.horizontal, -Self.outset)
        .help("소리 출력: \(device.name)")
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

/// 묶음 지우기 버튼: 묶음에 마우스를 올리면 위쪽 줄 오른쪽에 나타난다. 줄 높이에 영향을 주지 않게 16pt 자리만 차지한다.
struct ClearGroupButton: View {
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Text("지우기")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Color.white.opacity(hovering ? 0.95 : 0.75))
                .fixedSize()
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Capsule().fill(Color.white.opacity(hovering ? 0.24 : 0.12)))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .frame(height: 16)
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hovering = h } }
    }
}

/// 한 앱의 알림 묶음 카드.
/// 접힌 상태: 헤더(작은 앱 아이콘·앱 이름)와 가장 최근 알림 한 개. 알림이 더 있으면 카드 아래로 겹쳐 쌓인 얇은 층이 보인다.
/// 펼친 상태: 그 앱의 알림이 최신순으로 전부 나온다. 헤더를 누르면 다시 접힌다.
/// 위쪽 줄(앱 이름)을 누르면 펼치고 접는다. 알림을 누르면 알림 센터가 닫히며 그 앱의 묶음이 지워지고 그 앱이 열린다.
/// 조용한 앱(quiet)은 접혔을 때 헤더 한 줄만 흐리게 보인다(마지막 알림 한 줄, 시각). 접힌 줄과 펼친 카드를 서로 다른 뷰로
/// 바꿔 끼우면 둘이 겹쳐 보이며 튀고, 알림이 하나뿐이면 접기 화살표가 없어 접을 수 없었다(2026-12-28 상우님 제보). 그래서 한 카드로 그린다.
struct NotificationGroupCard: View {
    let items: [NotiItem]
    let expanded: Bool
    var quiet = false
    var onToggle: () -> Void
    var onOpen: (NotiItem) -> Void
    var onDismiss: (NotiItem) -> Void
    var onClear: () -> Void

    @Environment(\.cardRadius) private var cardRadius
    @State private var hovering = LaunchOptions.demoHoverRows

    /// 접혔을 때 보이는 알림 수
    static func collapsedCount(quiet: Bool) -> Int { quiet ? 0 : 1 }
    /// 펼치고 접을 수 있는지(접으면 가려지는 알림이 있는지). 조용한 묶음은 알림이 하나여도 접을 수 있다.
    /// 묶음 지우기 버튼도 이때만 둔다(보통 묶음에서 알림이 하나면 그 알림의 ×와 같은 일이다).
    static func collapsible(count: Int, quiet: Bool) -> Bool { count > collapsedCount(quiet: quiet) }

    private var stackable: Bool { Self.collapsible(count: items.count, quiet: quiet) }
    private var collapsed: Bool { stackable && !expanded }

    private func header(_ first: NotiItem) -> some View {
        HStack(spacing: 6) {
            Image(nsImage: first.icon)
                .resizable()
                .frame(width: quiet ? 14 : 16, height: quiet ? 14 : 16)
            Text(first.appName)
                .font(.system(size: quiet ? 11 : 12, weight: .semibold))
                .foregroundStyle(Color.white.opacity(quiet && collapsed ? 0.55 : 0.7))
                .lineLimit(1)
                .layoutPriority(1)
            if quiet && collapsed {
                // 목록의 알림과 같은 가리기 규칙을 따른다
                let shown = NotiPrivacy.apply(first, inline: false)
                Text(shown.body.isEmpty ? shown.title : shown.body)
                    .font(.system(size: 11))
                    .foregroundStyle(Color.white.opacity(0.4))
                    .lineLimit(1)
                    .transition(.opacity)
            }
            Spacer(minLength: 6)
            if hovering && stackable {
                ClearGroupButton(action: onClear).transition(.opacity)
            } else if quiet && collapsed {
                Text(agoText(first.date))
                    .font(.system(size: 11))
                    .foregroundStyle(Color.white.opacity(0.35))
                    .fixedSize()
                    .transition(.opacity)
            }
            if stackable {
                Image(systemName: "chevron.down")
                    .font(.system(size: quiet ? 10 : 11, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(quiet && collapsed ? 0.35 : 0.5))
                    .rotationEffect(.degrees(expanded ? 180 : 0))
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, quiet ? 0 : 10)
        .padding(.bottom, quiet ? 0 : 2)
        .frame(height: quiet ? 30 : nil)   // 조용한 묶음은 펼쳐도 위쪽 줄이 그대로 있고 아래로만 늘어난다
        .contentShape(Rectangle())
        .onTapGesture { if stackable { onToggle() } }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let first = items.first { header(first) }
            ForEach(Array(items.prefix(expanded ? items.count : Self.collapsedCount(quiet: quiet)).enumerated()), id: \.element.id) { i, item in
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
                    insertion: .opacity.combined(with: .offset(y: -8)).animation(.easeOut(duration: 0.28 * animScale).delay(0.06 * animScale)),
                    removal: .opacity.animation(.easeIn(duration: 0.14 * animScale))))
            }
        }
        // 알림 카드 배경(2026-12-07 사용자 요청으로 0.08에서 조금 밝게)
        .background(RoundedRectangle(cornerRadius: cardRadius, style: .continuous).fill(Color(white: quiet && collapsed ? 0.07 : 0.12)))
        // 접힌 그룹에 알림이 더 있으면, 카드 아래로 겹쳐 쌓인 얇은 층 두 개를 보인다
        .background(alignment: .bottom) {
            if collapsed && !quiet {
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
        .padding(.bottom, collapsed && !quiet ? 10 : 0)
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hovering = h } }
    }
}

/// 알림 한 개: 보낸 사람 아이콘(34pt), 보낸 사람(14pt), 본문(13pt, 두 줄까지), 받은 시각
struct NotificationRow: View {
    let item: NotiItem
    var onDismiss: () -> Void = {}
    /// (--demo-hover-rows: 데모 확인용으로 모든 줄을 마우스를 올린 상태로 시작)
    @State private var hovering = LaunchOptions.demoHoverRows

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
    var size: CGFloat = 18
    /// 누를 수 있는 자리를 바깥으로 넓히는 양
    var hit: CGFloat = 0
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.system(size: size / 2, weight: .bold))
                .foregroundStyle(Color.white.opacity(0.85))
                .frame(width: size, height: size)
                .background(Circle().fill(Color.white.opacity(hovering ? 0.28 : 0.16)))
                .padding(hit)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hovering = h } }
        .padding(-hit)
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
    case shuffle             // 셔플 켜고 끄기
    case cycleRepeat         // 반복: 끔 → 전체(→ 한 곡, 음악 앱만) → 끔
    case close               // 음악 표시 닫기(×): 그 앱을 끄거나 다른 앱이 재생할 때까지 숨김(MusicHide)
}

struct MusicCard: View {
    let music: MusicState
    var modes = PlaybackModes()
    let artSize: CGFloat
    let tint: Color
    /// 가수 아래에 보일 지금 소리 출력 기기(설정에서 껐으면 nil)
    var output: AudioOutputDevice?
    var onAction: (MusicAction) -> Void
    var onOutput: () -> Void = {}

    /// 구조: HStack { 앨범 커버, VStack { HStack { VStack { 제목, 가수, 소리 출력 }, 제어 버튼 }, 재생 막대 } }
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
                        if let output { OutputButton(device: output, action: onOutput) }
                    }
                    Spacer(minLength: 0)
                    // 제어 버튼 아래 오른쪽에 셔플과 반복(2026-12-08 시안 C, 배경 없음). 상태를 알 때만 보인다.
                    VStack(alignment: .trailing, spacing: 2) {
                        // 누를 때와 마우스를 올렸을 때 원 배경을 44pt로 키운다(2026-12-08 상우님 요청, 예전 34pt).
                        // 아이콘 사이 거리(44pt)와 자리는 예전과 같게 두고, 커진 원은 바깥 여백으로 5pt씩 나간다.
                        HStack(spacing: 0) {
                            controlButton("backward.fill", 5)
                            controlButton(music.playing ? "pause.fill" : "play.fill", 2, size: 24)
                            controlButton("forward.fill", 4)
                        }
                        .padding(-5)
                        // 셔플, 반복(상태를 알 때만)과 그 끝의 닫기(×, 늘 보임). 닫기는 셔플·반복과 같은 크기, 같은 흐린 흰색
                        // (2026-12-17 상우님 시안 A).
                        HStack(spacing: 4) {
                            if modes.known && modes.bundle == music.bundle {
                                if let on = modes.shuffle { modeButton("shuffle", on: on, .shuffle) }
                                if let r = modes.repeatMode { modeButton(r == .one ? "repeat.1" : "repeat", on: r != .off, .cycleRepeat) }
                            }
                            ControlButton(symbol: "xmark", size: 12, box: 26) { onAction(.close) }
                                .foregroundStyle(Color.white.opacity(0.45))
                                .help("음악 표시 닫기")
                        }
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
        ControlButton(symbol: symbol, size: size, box: 44) { onAction(.command(command)) }
    }

    /// 셔플, 반복 버튼: 켜져 있으면 커버 색, 꺼져 있으면 흐린 흰색. 재생 버튼보다 작다.
    private func modeButton(_ symbol: String, on: Bool, _ action: MusicAction) -> some View {
        ControlButton(symbol: symbol, size: 13, box: 26) { onAction(action) }
            .foregroundStyle(on ? tint : Color.white.opacity(0.45))
    }
}

/// 음악 제어 버튼. 아이콘에는 SF Symbols 교체 효과만 걸고, 누름·호버 효과는 아이콘 뒤의 동그란 배경에만 건다.
/// (아이콘을 직접 줄이면 교체 효과와 겹쳐 아이콘이 두 개로 보이는 문제가 있었다.)
struct ControlButton: View {
    let symbol: String
    let size: CGFloat
    /// 누르는 동그란 자리 크기
    var box: CGFloat = 34
    let action: () -> Void
    /// 확인용(--demo-hover-controls): 마우스를 올린 모습(원 배경)으로 그린다
    @State private var hovering = LaunchOptions.demoHoverControls

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .contentTransition(.symbolEffect(.replace))
                .animation(.easeInOut(duration: 0.25), value: symbol)
                .frame(width: box, height: box)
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

/// 재생 막대의 한쪽(지난 부분 또는 남은 부분). 위아래 가운데에 barH 두께로 그린다.
struct ScrubPart: Shape {
    let played: Bool
    var frac: Double
    var barH: CGFloat
    var animatableData: AnimatablePair<Double, CGFloat> {
        get { AnimatablePair(frac, barH) }
        set { frac = newValue.first; barH = newValue.second }
    }

    func path(in rect: CGRect) -> Path {
        let e = ScrubBar.edges(frac: frac, width: rect.width)
        let y = rect.midY - barH / 2
        func capsule(_ x0: CGFloat, _ x1: CGFloat) -> Path {
            Path(roundedRect: CGRect(x: rect.minX + x0, y: y, width: x1 - x0, height: barH), cornerRadius: barH / 2)
        }
        if played {
            guard e.played > 0 else { return Path() }
            if e.played >= barH { return capsule(0, e.played) }
            return capsule(e.played - barH, e.played).intersection(capsule(0, rect.width))
        }
        guard e.rest < rect.width else { return Path() }
        if rect.width - e.rest >= barH { return capsule(e.rest, rect.width) }
        return capsule(e.rest, e.rest + barH).intersection(capsule(0, rect.width))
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
    private static let gap: CGFloat = 4

    /// 마우스 위치 → 재생 비율(0~1)
    static func fraction(x: CGFloat, width: CGFloat) -> Double { width > 0 ? Double(max(0, min(1, x / width))) : 0 }
    /// 재생 비율 → 지난 부분의 오른쪽 끝과 남은 부분의 왼쪽 끝. 그 가운데가 재생 위치다.
    static func edges(frac: Double, width: CGFloat) -> (played: CGFloat, rest: CGFloat) {
        let x = CGFloat(frac) * width
        return (x - gap / 2, x + gap / 2)
    }

    @State private var hovering = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.25)) { ctx in
            let pos = dragPos ?? music.position(at: ctx.date)
            let barH: CGFloat = (hovering || dragPos != nil) ? 12 : 8
            VStack(spacing: 4) {
                GeometryReader { g in
                    let frac = music.duration > 0 ? max(0, min(1, pos / music.duration)) : 0
                    // 지난 부분(색조)과 남은 부분(회색)을 틈(gap)을 두고 따로 떨어진 캡슐 두 개로 그린다: <---> <----->
                    // 틈의 가운데가 늘 재생 위치(= 끄는 동안의 마우스 위치)에 온다. 양 끝에서 막대 높이보다 좁아지는 쪽은
                    // 막대 모양 밖으로 나가는 만큼 깎는다(예전에는 끝에서도 동그라미를 남기느라 마우스와 최대 14pt 어긋났다, 2026-12-22).
                    // 두께와 위치는 뷰 크기나 clipShape가 아니라 ScrubPart의 그림으로만 바꾼다. clipShape로 자르면 두께가 바뀌는
                    // 순간 막대가 통째로 사라졌다(2026-12-28 상우님 제보).
                    let w = g.size.width
                    ZStack {
                        ScrubPart(played: true, frac: frac, barH: barH).fill(tint)
                        ScrubPart(played: false, frac: frac, barH: barH).fill(Color.white.opacity(hovering ? 0.28 : 0.2))
                    }
                    // 끄는 중에는 손을 바로 따라가고, 그 밖에는 위치 변화를 부드럽게 잇는다
                    .animation(dragPos == nil ? .linear(duration: 0.25) : nil, value: frac)
                    .animation(.easeOut(duration: 0.15 * animScale), value: barH)
                    .contentShape(Rectangle().inset(by: -6))   // 위아래로 6pt씩 더 잡히게
                    .onHover { hovering = $0 }
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { v in
                                if dragPos == nil { onAction(.scrubbing(true)) }
                                dragPos = Self.fraction(x: v.location.x, width: w) * music.duration
                            }
                            .onEnded { v in
                                let p = Self.fraction(x: v.location.x, width: w) * music.duration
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
        .task {
            // 데모 확인용(--demo-hover-bar): 마우스를 올렸다 뺀 것처럼
            guard LaunchOptions.demoHoverBar else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                hovering.toggle()
            }
        }
    }
}
