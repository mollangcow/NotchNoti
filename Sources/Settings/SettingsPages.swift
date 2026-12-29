// SettingsPages.swift: 설정 화면(탭별)

import Cocoa
import SwiftUI
import Combine
import ServiceManagement

// MARK: - 설정 화면(탭별)

/// 디스플레이: 표시 화면(어디에), 아일랜드 모습(무엇을), 알림 센터 여는 방식(어떻게)을 따로 묶고, 알림 센터 위쪽 줄을 둔다
/// (2026-12-22 상우님 요청으로 나눔)
/// (2026-12-07 사용자 요청으로 일반에서 나눔)
struct DisplaySettingsView: View {
    @ObservedObject var settings = AppSettings.shared
    /// 연결된 화면(설정 창을 연 채로 모니터를 꽂거나 뽑으면 바뀐다)
    @State private var screens = ScreenInfo.connected

    private func externalOn(_ id: String) -> Binding<Bool> {
        Binding(get: { settings.displays.isOn(id, builtin: false) }, set: { settings.displays.external[id] = $0 })
    }

    var body: some View {
        let targets = ScreenInfo.targets(settings.displays, screens)
        Form {
            // 어디에: 띄울 디스플레이
            Section {
                DisplaysPreview(screens: screens, targets: targets)
                // 내장 화면은 늘 표시, 외장 모니터는 하나씩 켜고 끈다(2026-12-29 상우님 결정)
                ForEach(screens) { s in
                    if s.builtin {
                        LabeledContent { Text("항상 표시") } label: { Text(verbatim: s.name) }
                    } else {
                        Toggle(isOn: externalOn(s.id)) { Text(verbatim: s.name) }
                    }
                }
                // 켠 화면이 없어 대신 띄운 때(맥북을 덮음, 내장 화면이 없는 맥)
                if !screens.contains(where: { settings.displays.isOn($0.id, builtin: $0.builtin) }) {
                    Text("켠 화면이 없어 주 화면에 표시").font(.caption).foregroundStyle(.secondary)
                }
                featureToggle("새 모니터에도 표시", "처음 연결한 모니터에 적용", $settings.displays.newOn)
            } header: {
                Text("표시 화면")
            }
            Section {
                // 전체 화면 앱 위에서는 기본 표시를 숨긴다(2026-12-07 상우님 요청)
                featureToggle("전체 화면에서 숨기기", "전체 화면 앱 위에서는 빈 노치와 아일랜드, 음악, 통화 표시를 숨기고 알림과 OSD만 표시",
                              $settings.fullscreenHide)
            }
            // 무엇을: 아일랜드 모습
            Section {
                // 노치 없는 화면(외장 모니터)의 아일랜드가 비어 있을 때 보일 것
                Picker(selection: $settings.islandIdle) {
                    ForEach(Island.IdleInfo.allCases) { i in Text(i.label).tag(i) }
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("아일랜드 대기 표시")
                        Text("노치 없는 화면의 기본 상태").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .pickerStyle(.segmented)
                .buttonBorderShape(.capsule)
                if settings.islandIdle == .time {
                    Picker("시계 표기", selection: $settings.islandClock) {
                        ForEach(Island.ClockFormat.allCases) { c in Text(c.label).tag(c) }
                    }
                    .pickerStyle(.segmented)
                    .buttonBorderShape(.capsule)
                }
                IdlePreview(info: settings.islandIdle, clock: settings.islandClock)
            }
            // 어떻게: 알림 센터를 여는 방식
            Section {
                Picker("알림 센터 열기", selection: $settings.dashboardOpen) {
                    Text("마우스 오버").tag("hover")
                    Text("클릭").tag("click")
                }
                .pickerStyle(.segmented)
                .buttonBorderShape(.capsule)
                OpenModePreview(mode: settings.dashboardOpen)
            }
            Section("알림 센터") {
                featureToggle("날짜", "왼쪽 위에 오늘 날짜", $settings.dashDate)
                featureToggle("소리 출력", "오른쪽 위에 지금 출력 기기 기호, 눌러서 바꾸기", $settings.dashOutput)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
            screens = ScreenInfo.connected
        }
        .settingsForm()
    }
}

/// 일반: 로그인할 때 자동 실행, 버전과 업데이트 확인, 권한
struct GeneralSettingsView: View {
    @ObservedObject var settings = AppSettings.shared
    @ObservedObject var updater = UpdateChecker.shared
    @State private var showHistory = LaunchOptions.settingsHistory
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?
    /// 권한 상태를 다시 읽게 하는 신호(창이 열려 있는 동안 2초마다)
    @State private var tick = 0
    private let timer = Timer.publish(every: 2, on: .main, in: .common).autoconnect()

    var body: some View {
        Form {
            Section {
                Toggle("로그인할 때 자동 실행", isOn: Binding(get: { launchAtLogin }, set: { setLaunchAtLogin($0) }))
                if let loginError {
                    Text(loginError).font(.caption).foregroundStyle(.secondary)
                }
                // 언어: 따로 고르지 않고 시스템 설정을 따른다. 앱만 다른 언어로 쓰려면 언어 및 지역의 앱별 설정에서(2026-12-09 시안 B)
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("언어: \(AppLanguage.name)")
                        Text("시스템 설정을 따름").font(.caption).foregroundStyle(.secondary)
                        // 언어를 더하면(Resources/Localization) 이 문구에도 더한다(2026-12-22 상우님 요청)
                        Text("지원 언어: 한국어, 일본어, 영어").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("언어 설정 열기") {
                        log("설정: 언어 설정 열기")
                        NSWorkspace.shared.open(AppLanguage.settingsURL)
                    }
                }
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("버전 \(updater.currentVersion)")
                        if !updater.status.isEmpty {
                            Text(updater.status).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Button("업데이트 내역") { showHistory = true }
                    Button(updater.installing ? "설치 중…" : (updater.checking ? "확인 중…" : "업데이트 확인")) {
                        updater.check(userInitiated: true)
                    }
                    .disabled(updater.checking || updater.installing)
                }
            }
            Section("권한") {
                let _ = tick   // 2초마다 다시 그려 상태를 새로 읽는다
                ForEach(Permission.allCases) { p in PermissionRow(permission: p) }
            }
        }
        .settingsForm()
        .sheet(isPresented: $showHistory) { UpdateHistoryView(current: updater.currentVersion) }
        .onReceive(timer) { _ in
            tick += 1
            launchAtLogin = SMAppService.mainApp.status == .enabled
        }
    }

    private func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch {
            loginError = String(localized: "바꾸지 못했어요: \(error.localizedDescription)")
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
        if SMAppService.mainApp.status == .requiresApproval {
            loginError = String(localized: "시스템 설정 → 일반 → 로그인 항목에서 NotchNoti를 허용해 주세요.")
        }
        log("설정: 로그인할 때 자동 실행 = \(launchAtLogin)")
    }
}

/// 알림: 받을 앱 목록 하나(2026-12-28 상우님 요청으로 카카오톡, 디스코드, 그 밖의 앱과 개인 정보 보호 탭을 합침).
/// 줄마다 네 가지 가운데 고른다: 원래 배너(그 앱에는 NotchNoti를 쓰지 않음) 또는 NotchNoti로 켬, 조용히, 끔.
/// 원래 배너는 따로 떼어 두고, 켜면 나머지가 비활성화된다(2026-12-28 상우님).
/// 첫 줄 "전체 기본값"은 따로 설정하지 않은 앱과 새로 알림이 온 앱에 적용된다. 줄을 누르면 가리기를 고르는 하위 화면이 열린다.
/// (--settings-noti-app <default|번들 ID>: 확인용으로 그 하위 화면부터 연다)
struct NotificationSettingsView: View {
    /// 하위 화면 주소: 앱 번들 ID, 빈 글자는 전체 기본값
    static let defaultID = ""
    @ObservedObject var settings = AppSettings.shared
    /// 열려 있는 하위 화면(없으면 목록). NavigationStack은 뒤로 버튼이 창 제목 막대를 두껍게 만들어 드나들 때 창 내용이
    /// 위아래로 밀리므로 쓰지 않고, 뒤로 버튼을 화면 안에 둔다.
    /// 연결된 화면(알림을 띄울 화면 고르기)
    @State private var screens = ScreenInfo.connected
    @State private var open: String? = LaunchOptions.settingsNotiApp.first.map { $0 == "default" ? defaultID : $0 }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// 들어갈 때는 목록이 왼쪽으로, 하위 화면이 오른쪽에서 밀려 들어오고, 나올 때는 반대다(2026-12-28 상우님 요청).
    /// 목록은 화면 밖에 그대로 두어, 돌아왔을 때 스크롤 위치가 남는다. 동작 줄이기를 켰으면 밀지 않고 서서히 바꾼다.
    var body: some View {
        GeometryReader { g in
            ZStack {
                Form { list }.settingsForm()
                    .offset(x: open != nil && !reduceMotion ? -g.size.width : 0)
                    .opacity(open != nil && reduceMotion ? 0 : 1)
                    .allowsHitTesting(open == nil)
                    .accessibilityHidden(open != nil)
                if let open {
                    detail(open)
                        .transition(reduceMotion ? .opacity : .move(edge: .trailing))
                }
            }
            .frame(width: g.size.width, height: g.size.height)
            .clipped()   // 사이드바 위로 넘어가지 않게
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
            screens = ScreenInfo.connected
        }
        .navigationTitle(open.map { $0 == Self.defaultID ? String(localized: "전체 기본값") : NotiSources.settingsName($0) }
                         ?? SettingsPage.notifications.title)
        .task {
            // 확인용(--settings-noti-nav): 하위 화면을 1.2초마다 드나든다
            guard LaunchOptions.settingsNotiNav else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1.2))
                go(open == nil ? "com.kakao.KakaoTalkMac" : nil)
            }
        }
    }

    private func go(_ id: String?) {
        withAnimation(.timingCurve(0.25, 0.1, 0.25, 1, duration: 0.32 * animScale)) { open = id }
    }

    private func detail(_ id: String) -> some View {
        VStack(spacing: 0) {
            HStack {
                Button { go(nil) } label: {
                    Label("뒤로", systemImage: "chevron.left").padding(.vertical, 2).contentShape(Rectangle())
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .keyboardShortcut("[", modifiers: .command)
                Spacer()
            }
            .padding(.horizontal, 24)
            .padding(.top, 14)
            NotiRuleView(bundle: id)
                .scrollContentBackground(.hidden)   // 바탕이 내용보다 먼저 밀려와 나가는 목록을 가리지 않게
        }
    }

    private var apps: [(bundle: String, name: String)] {
        (["com.kakao.KakaoTalkMac", "com.hnc.Discord"] + settings.seenApps)
            .map { ($0, NotiSources.settingsName($0)) }
            .sorted { $0.1.localizedStandardCompare($1.1) == .orderedAscending }
    }

    /// 알림을 띄울 화면(2026-12-29 상우님 요청). 디스플레이 설정에서 노치를 띄우는 화면만 나오고, 하나뿐이면 고를 것이 없어 숨긴다.
    @ViewBuilder
    private var screenSettings: some View {
        let shown = ScreenInfo.targets(settings.displays, screens)
        if shown.count > 1 {
            let on = DisplayChoice.notiTargets(shown, off: settings.notiOffScreens)
            Section {
                ForEach(screens.filter { shown.contains($0.id) }) { s in
                    Toggle(isOn: Binding(get: { on.contains(s.id) }, set: {
                        settings.notiOffScreens = DisplayChoice.notiOff(shown, off: settings.notiOffScreens, setting: s.id, on: $0)
                    })) { Text(verbatim: s.name) }
                    .disabled(on == [s.id])   // 하나는 늘 켜 둔다(모두 끄려면 위의 "노치에 알림 표시")
                }
            } header: {
                Text("알림을 표시할 화면")
            } footer: {
                Text("디스플레이 설정에서 켠 화면 중에서 선택. 끈 화면에서는 알림 센터에만 표시").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private var list: some View {
        Section {
            featureToggle("노치에 알림 표시", "끄면 모든 앱의 알림이 원래 배너로 뜸", $settings.notiOn)
        }
        Group {
            screenSettings
            appSettings
        }
        .disabled(!settings.notiOn)
        Section {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("macOS 알림 설정")
                    Text("앱마다 알림 허용, 배너 스타일, 미리보기 보기").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button("알림 설정 열기") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")!)
                }
            }
        }
    }

    /// 칸 폭(머리글과 줄이 같은 자리에 오게)
    private static let bannerW: CGFloat = 64, modeW: CGFloat = 168, arrow: CGFloat = 14, gap: CGFloat = 6

    /// 전체 기본값과 앱 목록(전체 스위치를 끄면 흐리게)
    @ViewBuilder
    private var appSettings: some View {
        Section {
            row(Self.defaultID, String(localized: "전체 기본값"))
            ForEach(apps, id: \.bundle) { bundle, name in row(bundle, name) }
        } header: {
            HStack(spacing: Self.gap) {
                Text("앱별 알림")
                Spacer()
                Group {
                    Text("원래 배너").frame(width: Self.bannerW)
                    Text(verbatim: "NotchNoti").frame(width: Self.modeW)
                }
                .font(.caption.weight(.medium)).foregroundStyle(.secondary)
                .lineLimit(2).multilineTextAlignment(.center)
                Color.clear.frame(width: Self.arrow, height: 1)
            }
        } footer: {
            VStack(alignment: .leading, spacing: 2) {
                Text("원래 배너: NotchNoti를 쓰지 않고 macOS 배너로 표시.")
                Text("켬: 노치 미리보기와 알림 센터에 표시. 조용히: 알림 센터에만 표시. 끔: 알림을 받지 않음.")
                Text("캘린더, 미리 알림 같은 시스템 알림은 늘 원래 배너로 뜹니다.")
            }
            .font(.caption).foregroundStyle(.secondary)
        }
    }

    /// 한 줄: 이름(누르면 하위 화면), 원래 배너, NotchNoti로 받는 방식, 화살표
    private func row(_ bundle: String, _ name: String) -> some View {
        let rule = settings.rule(for: bundle), isDefault = bundle == Self.defaultID
        return HStack(spacing: Self.gap) {
            Button { go(bundle) } label: {
                HStack(spacing: 8) {
                    if isDefault {
                        Image(systemName: "square.grid.2x2.fill").font(.system(size: 15)).foregroundStyle(.secondary).frame(width: 24, height: 24)
                    } else {
                        Image(nsImage: appIcon(bundle)).resizable().frame(width: 24, height: 24)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: name).lineLimit(1)
                        Text(verbatim: caption(bundle, rule)).font(.caption).lineLimit(1)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button { settings.changeRule(bundle) { $0.banner.toggle() } } label: {
                Image(systemName: rule.banner ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 17))
                    .foregroundStyle(rule.banner ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.tertiary))
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: Self.bannerW, height: 26).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("원래 배너"))
            .accessibilityAddTraits(rule.banner ? .isSelected : [])
            Picker("NotchNoti", selection: Binding(get: { rule.mode }, set: { v in settings.changeRule(bundle) { $0.mode = v } })) {
                ForEach(NotiMode.allCases) { m in Text(m.label).tag(m) }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .buttonBorderShape(.capsule)
            .frame(width: Self.modeW)
            .disabled(rule.banner)
            .opacity(rule.banner ? 0.45 : 1)
            Button { go(bundle) } label: {
                Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(.tertiary)
                    .frame(width: Self.arrow, height: 26, alignment: .trailing).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHidden(true)
        }
    }

    private func caption(_ bundle: String, _ rule: NotiRule) -> String {
        if bundle == Self.defaultID { return String(localized: "새 앱에도 적용") }
        return settings.appRules[bundle.lowercased()] == nil ? String(localized: "기본값 따름") : rule.maskSummary
    }

}

/// 알림의 하위 화면: 한 앱(또는 전체 기본값)의 가리기. 받는 방식(원래 배너, 켬, 조용히, 끔)은 목록에서만 고른다
/// (여기에도 두었다가 중복이라 뺐다, 2026-12-28 상우님).
struct NotiRuleView: View {
    let bundle: String
    @ObservedObject var settings = AppSettings.shared
    private var isDefault: Bool { bundle == NotificationSettingsView.defaultID }
    private var follows: Bool { !isDefault && settings.appRules[bundle.lowercased()] == nil }
    private var rule: NotiRule { settings.rule(for: bundle) }

    var body: some View {
        Form {
            Section {
                if isDefault { NotiPreview(rule: rule) } else { NotiPreview(bundleID: bundle, rule: rule) }
                if !isDefault {
                    // 끄면 지금 보이는 값(기본값)에서 시작해 이 앱만 따로 바꾼다
                    featureToggle("전체 기본값 따르기", "받는 방식과 가리기를 모두 기본값으로",
                                  Binding(get: { follows }, set: { settings.appRules[bundle.lowercased()] = $0 ? nil : settings.defaultRule }))
                }
            } footer: {
                if isDefault {
                    Text("따로 설정하지 않은 앱과 앞으로 알림이 올 새 앱에 적용됩니다.").font(.caption).foregroundStyle(.secondary)
                }
            }
            Group {
                Section {
                    segmented("보낸 사람", \.sender)
                    segmented("메시지", \.message)
                    // 보낸 사람이나 메시지가 비공개일 때만 의미가 있어, 둘 다 표시면 흐리게 둔다
                    segmented("비공개 적용 범위", \.scope).disabled(!rule.masks).opacity(rule.masks ? 1 : 0.5)
                } header: {
                    Text("가리기")
                } footer: {
                    if let maskNote { Text(verbatim: maskNote).font(.caption).foregroundStyle(.secondary) }
                }
                // 노치에 보이지 않으면 가릴 것도 없다
                .disabled(!rule.inCenter)
            }
            .disabled(follows)
            if AppSettings.appKey(bundle) == "kakao" {
                Section { Toggle("프로필 사진", isOn: $settings.kakaoPhoto) }
            }
        }
        .settingsForm()
    }

    /// 가릴 수 없는 방식이면 그 까닭
    private var maskNote: String? {
        if rule.banner { return String(localized: "원래 배너로 받는 앱은 가릴 수 없습니다.") }
        return rule.blocked ? String(localized: "끔으로 둔 앱은 알림을 받지 않아 가릴 것이 없습니다.") : nil
    }

    private func bind<T>(_ field: WritableKeyPath<NotiRule, T>) -> Binding<T> {
        Binding(get: { rule[keyPath: field] }, set: { v in settings.changeRule(bundle) { $0[keyPath: field] = v } })
    }

    private func segmented<T: CaseIterable & Hashable & Identifiable & LabeledChoice>(_ title: LocalizedStringKey, _ field: WritableKeyPath<NotiRule, T>) -> some View
        where T.AllCases: RandomAccessCollection {
        Picker(title, selection: bind(field)) {
            ForEach(T.allCases) { v in Text(v.label).tag(v) }
        }
        .pickerStyle(.segmented)
        .buttonBorderShape(.capsule)
    }
}

/// 권한 한 줄: 허용됨(초록 체크), 꺼짐(주황 느낌표), 알 수 없음(물음표, 시스템 오디오 녹음만)과 설정 열기 버튼.
/// 일반 → 권한, 음악 → 음악 연동 파형 아래에서 같이 쓴다.
struct PermissionRow: View {
    let permission: Permission
    /// 시스템 오디오 녹음 상태(heardAudio)가 바뀌면 바로 다시 그린다
    @ObservedObject private var settings = AppSettings.shared

    var body: some View {
        let p = permission
        let state = p.granted
        HStack(spacing: 10) {
            // 아직 모를 때(시스템 오디오 녹음, 소리를 받아 보기 전)는 물음표 대신 파형 기호로 보인다.
            // 물음표는 허용하지 않은 것처럼 보였다(2026-12-07 상우님).
            Image(systemName: state == true ? "checkmark.circle.fill" : (state == false ? "exclamationmark.circle.fill" : "waveform.circle"))
                .foregroundStyle(state == true ? Color.green : (state == false ? Color.orange : Color.secondary))
                .font(.system(size: 15))
            VStack(alignment: .leading, spacing: 2) {
                Text(p.title)
                Text(state == nil ? String(localized: "음악을 재생하면 확인됨 (macOS가 상태를 알려 주지 않음)") : p.purpose)
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if state == false {
                Button("설정 열기") { NSWorkspace.shared.open(p.settingsURL) }
            } else if state == nil {
                Button("확인하기") { NSWorkspace.shared.open(p.settingsURL) }
            }
        }
    }
}

/// 음악
/// 지금 재생 중: 위쪽 탭으로 음악(음악 앱)과 웹(브라우저 재생)을 나눈다(2026-12-10 상우님 요청).
/// 음악은 예전 음악 탭 그대로이고, 웹은 따로 켜고 끄며 미리보기에서 이름과 앨범 커버를 가릴 수 있다.
/// 파형과 일시정지 후 표시는 둘 다에 쓰여, 음악이나 웹 중 하나라도 켜져 있으면 바꿀 수 있다.
/// (--settings-playing web: 확인용으로 웹 탭부터 연다)
struct MusicSettingsView: View {
    @ObservedObject var settings = AppSettings.shared
    /// 위쪽 탭: 음악, 웹, 통화(2026-12-21 상우님 요청으로 디스코드 음성 채널을 알림 설정에서 옮겨 옴)
    private enum Tab { case music, web, call }
    @State private var tab: Tab = {
        switch LaunchOptions.settingsPlaying.first {
        case "web": return .web
        case "call": return .call
        default: return .music
        }
    }()

    private var webOn: Binding<Bool> {
        Binding(get: { settings.musicSources[.web] ?? MusicSource.web.isOn }, set: { settings.musicSources[.web] = $0 })
    }
    /// 음악 앱과 웹이 함께 쓰는 설정(파형, 일시정지 후 표시)을 바꿀 수 있는지
    private var sharedOn: Bool { settings.music || webOn.wrappedValue }

    var body: some View {
        VStack(spacing: 0) {
            Picker("지금 재생 중", selection: $tab) {
                Text("음악").tag(Tab.music)
                Text("웹").tag(Tab.web)
                Text("통화").tag(Tab.call)
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .buttonBorderShape(.capsule)
            .fixedSize()
            .padding(.top, 14)
            .padding(.bottom, 2)
            Form {
                switch tab {
                case .music: music
                case .web: web
                case .call: call
                }
            }
            .settingsForm()
            .id(tab)   // 탭을 바꾸면 스크롤을 맨 위부터
        }
    }

    /// 통화: 지금은 디스코드 음성 채널만
    @ViewBuilder
    private var call: some View {
        Section("디스코드") {
            featureToggle("음성 채널 표시와 제어", "보이스 채널 연결 상태, 마이크와 헤드셋 켜고 끄기, 연결 끊기", $settings.discordVoice)
        }
    }

    @ViewBuilder
    private var music: some View {
        Section {
            featureToggle("음악 표시", "재생 정보와 앨범 커버, 파형 표시", $settings.music)
            featureToggle("음악 연동 파형", "실제 소리에 맞춰 파형이 움직임 (시스템 오디오 녹음 권한 필요)", $settings.liveWave)
                .disabled(!sharedOn)
            // 음악 연동 파형을 켜 두면 그 권한 상태를 바로 아래에 보인다(2026-12-07 사용자 요청)
            if sharedOn && settings.liveWave {
                PermissionRow(permission: .audio)
            }
            // 일시정지한 음악을 노치, 아일랜드에 얼마나 남겨 둘지(2026-12-08 상우님 요청)
            Picker(selection: $settings.pauseKeep) {
                ForEach(PauseKeep.allCases) { k in Text(k.label).tag(k) }
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text("일시정지 후 표시")
                    Text("웹 브라우저 재생은 일시정지 후 다른 앱으로 넘어가면 사라짐").font(.caption).foregroundStyle(.secondary)
                }
            }
            .pickerStyle(.segmented)
            .buttonBorderShape(.capsule)
            .disabled(!sharedOn)
        }
        Section("음악 앱") {
            ForEach(MusicSource.allCases.filter { $0 != .web }) { src in
                featureToggle(verbatim: src.title, src.note, Binding(
                    get: { settings.musicSources[src] ?? src.isOn },
                    set: { settings.musicSources[src] = $0 }))
            }
        }
        .disabled(!settings.music)
        .opacity(settings.music ? 1 : 0.5)
        Section {
            WavePreview(style: settings.waveStyle)
            Picker("파형 모양", selection: $settings.waveStyle) {
                Text("물결").tag("siri")
                Text("막대").tag("bars")
            }
            .pickerStyle(.segmented)
            .buttonBorderShape(.capsule)
        }
        .disabled(!sharedOn)
        .opacity(sharedOn ? 1 : 0.5)
    }

    @ViewBuilder
    private var web: some View {
        Section {
            featureToggle("웹 재생 표시", "Safari, Chrome, Arc 같은 브라우저에서 재생 (다른 사이트의 재생도 표시될 수 있음)", webOn)
            Group {
                segmented("이름", $settings.webTitle)
                segmented("앨범 커버", $settings.webArt)
            }
            .disabled(!webOn.wrappedValue)
            .opacity(webOn.wrappedValue ? 1 : 0.5)
        } footer: {
            Text("이름과 앨범 커버는 미리보기에만 적용, 알림 센터에는 그대로 표시\n앨범 커버를 비공개로 하면 브라우저 아이콘 표시\n영상이 바뀌어도 제목을 펼쳐 보이지 않음")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func segmented<T: CaseIterable & Hashable & Identifiable>(_ title: LocalizedStringKey, _ value: Binding<T>) -> some View
        where T.AllCases: RandomAccessCollection, T: LabeledChoice {
        Picker(title, selection: value) {
            ForEach(T.allCases) { v in Text(v.label).tag(v) }
        }
        .pickerStyle(.segmented)
        .buttonBorderShape(.capsule)
    }
}

/// 시스템 OSD
struct OSDSettingsView: View {
    @ObservedObject var settings = AppSettings.shared
    var body: some View {
        Form {
            // 표시마다 켜기와 그 미리보기를 한 묶음으로 둔다(2026-12-07 사용자 요청)
            Section {
                featureToggle("볼륨", "볼륨 키와 음소거 키를 누를 때 표시", $settings.osdVolume)
                OSDPreview(kind: .volume, on: settings.osdVolume)
            }
            Section {
                featureToggle("밝기", "밝기 키를 누를 때 표시", $settings.osdBrightness)
                OSDPreview(kind: .brightness, on: settings.osdBrightness)
            }
            Section {
                featureToggle("입력 소스", "한/영 전환할 때 표시", $settings.osdInput)
                OSDPreview(kind: .input, on: settings.osdInput)
            }
            Section {
                featureToggle("집중 모드", "집중 모드를 켜고 끌 때 표시하고 시스템 표시는 숨김", $settings.osdFocus)
                OSDPreview(kind: .focus, on: settings.osdFocus)
            }
        }
        .settingsForm()
    }
}

/// 이모지: 패널 켜기와 시스템 fn 키 동작(동작 안 함이어야 시스템 이모지 창이 같이 뜨지 않는다)
struct EmojiSettingsView: View {
    @ObservedObject var settings = AppSettings.shared
    @State private var fn = FnKeySetting.current
    private let timer = Timer.publish(every: 2, on: .main, in: .common).autoconnect()

    var body: some View {
        Form {
            Section {
                featureToggle("이모지 패널", "fn 키로 이모지 패널 열기", $settings.emoji)
                EmojiPreview(on: settings.emoji, firstTab: settings.emojiFirstTab)
                // 패널을 열 때 처음 보이는 탭(2026-12-07 상우님 요청. 기본 얼굴, 최근 사용도 고를 수 있다)
                Picker("처음 여는 탭", selection: $settings.emojiFirstTab) {
                    Label("최근 사용", systemImage: "clock").tag("recents")
                    ForEach(EmojiData.categories, id: \.id) { c in Label(c.title, systemImage: c.symbol).tag(c.id) }
                }
                .disabled(!settings.emoji)
            }
            Section("fn 키 시스템 동작") {
                let ok = fn == 0
                HStack(spacing: 10) {
                    Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                        .foregroundStyle(ok ? Color.green : Color.orange)
                        .font(.system(size: 15))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(FnKeySetting.label(fn))
                        Text(ok ? "노치 이모지 패널만 뜸" : "시스템 이모지 창도 같이 뜸")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if !ok {
                        Button("동작 안 함으로 바꾸기") {
                            FnKeySetting.setDoNothing()
                            fn = FnKeySetting.current
                        }
                    }
                }
                HStack {
                    Text("이모지 패널을 끄면 원래 설정으로 되돌림")
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("키보드 설정 열기") { NSWorkspace.shared.open(FnKeySetting.keyboardSettingsURL) }
                        .controlSize(.small)
                }
            }
            .disabled(!settings.emoji)
            .opacity(settings.emoji ? 1 : 0.5)
        }
        .settingsForm()
        .onReceive(timer) { _ in fn = FnKeySetting.current }
    }
}

/// 설정 창 왼쪽 목록
enum SettingsPage: String, CaseIterable, Identifiable {
    case general, display, notifications, music, osd, emoji
    var id: Self { self }
    var title: String {
        switch self {
        case .general: return String(localized: "일반")
        case .display: return String(localized: "디스플레이")
        case .notifications: return String(localized: "알림")
        case .music: return String(localized: "지금 재생 중")
        case .osd: return String(localized: "시스템 OSD")
        case .emoji: return String(localized: "이모지")
        }
    }
    var symbol: String {
        switch self {
        case .general: return "gearshape"
        case .display: return "display"
        case .notifications: return "bell.badge"
        case .music: return "music.note"
        case .osd: return "speaker.wave.2"
        case .emoji: return "face.smiling"
        }
    }
}

final class SettingsNav: ObservableObject {
    static let shared = SettingsNav()
    @Published var page: SettingsPage = .general
}

/// 설정 창: 왼쪽 사이드바(일반, 디스플레이, 알림, 음악, 시스템 OSD, 이모지)와 오른쪽 내용. 창 크기는 고정이고 내용은 스크롤한다.
struct SettingsRootView: View {
    @ObservedObject var nav = SettingsNav.shared

    var body: some View {
        NavigationSplitView {
            List(SettingsPage.allCases, selection: Binding(get: { nav.page }, set: { if let p = $0 { nav.page = p } })) { p in
                Label(p.title, systemImage: p.symbol).tag(p)
            }
            .navigationSplitViewColumnWidth(min: 170, ideal: 170, max: 170)
            .toolbar(removing: .sidebarToggle)
        } detail: {
            Group {
                switch nav.page {
                case .general: GeneralSettingsView()
                case .display: DisplaySettingsView()
                case .notifications: NotificationSettingsView()
                case .music: MusicSettingsView()
                case .osd: OSDSettingsView()
                case .emoji: EmojiSettingsView()
                }
            }
            .navigationTitle(nav.page.title)
        }
        .frame(width: SettingsController.size.width, height: SettingsController.size.height)
    }
}

/// 기능 이름과 한 줄 설명(개조식)이 붙은 스위치. 글자는 번역할 문구로 본다(Text("…")처럼).
func featureToggle(_ title: LocalizedStringKey, _ note: LocalizedStringKey, _ on: Binding<Bool>) -> some View {
    toggleRow(Text(title), Text(note), on)
}

/// 이미 번역한 글(String(localized:)로 만든 이름)을 그대로 쓰는 스위치
func featureToggle(verbatim title: String, _ note: String, _ on: Binding<Bool>) -> some View {
    toggleRow(Text(verbatim: title), Text(verbatim: note), on)
}

private func toggleRow(_ title: Text, _ note: Text, _ on: Binding<Bool>) -> some View {
    Toggle(isOn: on) {
        VStack(alignment: .leading, spacing: 2) {
            title
            note.font(.caption).foregroundStyle(.secondary)
        }
    }
}

extension View {
    /// 설정 항목 공통 모양: 묶음 목록, 좌우 여백 24. 창 크기는 고정이고 넘치면 스크롤한다.
    /// 버튼은 테두리 있는 캡슐(2026-12-07). 처음엔 macOS 27 글래스 버튼(.glass)을 썼는데, 밝은 묶음 목록 위에서는
    /// 바탕이 거의 보이지 않아 글자처럼 보였다(상우님: "설정 열기가 버튼처럼 안 보여").
    func settingsForm() -> some View {
        self.formStyle(.grouped)
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            .contentMargins(.horizontal, 4, for: .scrollContent)   // 기본 여백(20)에 더해 모든 항목에서 좌우 24pt
            .contentMargins(.vertical, 12, for: .scrollContent)
    }
}
