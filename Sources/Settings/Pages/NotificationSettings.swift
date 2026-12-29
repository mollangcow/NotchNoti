// NotificationSettings.swift: 설정 → 알림과 앱별 가리기

import Cocoa
import SwiftUI

/// 알림: 받을 앱 목록 하나(2026-12-28 상우님 요청으로 카카오톡, 디스코드, 그 밖의 앱과 개인 정보 보호 탭을 합침).
/// 줄마다 네 가지 가운데 고른다: 원래 배너(그 앱에는 NotchNoti를 쓰지 않음) 또는 NotchNoti로 켬, 조용히, 끔.
/// 원래 배너는 따로 떼어 두고, 켜면 나머지가 비활성화된다(2026-12-28 상우님).
/// 첫 줄 "전체 기본값"은 따로 설정하지 않은 앱과 새로 알림이 온 앱에 적용된다. 줄을 누르면 가리기를 고르는 하위 화면이 열린다.
/// (--settings-noti-app <default|번들 ID>: 확인용으로 그 하위 화면부터 연다)
struct NotificationSettingsView: View {
    /// 하위 화면 주소: 앱 번들 ID, 빈 글자는 전체 기본값
    static let defaultID = ""
    @ObservedObject var settings = AppSettings.shared
    /// 연결된 화면(알림을 띄울 화면 고르기)
    @ObservedObject private var connected = ScreenList.shared
    /// 열려 있는 하위 화면(없으면 목록). NavigationStack은 뒤로 버튼이 창 제목 막대를 두껍게 만들어 드나들 때 창 내용이
    /// 위아래로 밀리므로 쓰지 않고, 뒤로 버튼을 화면 안에 둔다.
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

    /// 화면마다 알림이 뜨는 방식(2026-12-29 상우님 요청). 디스플레이 설정에서 노치를 띄우는 화면만 나온다.
    @ViewBuilder
    private var screenSettings: some View {
        let screens = connected.list
        let shown = ScreenInfo.targets(settings.displays, screens)
        let on = DisplayChoice.notiTargets(shown, off: settings.notiOffScreens)
        Section {
            ForEach(screens.filter { shown.contains($0.id) }) { s in
                Picker(selection: style(s.id, shown: shown, on: on)) {
                    // 하나 남은 화면에는 끔을 두지 않는다(모두 끄려면 위의 "노치에 알림 표시")
                    ForEach(NotiStyle.allCases.filter { $0 != .off || on != [s.id] }) { Text($0.label).tag($0) }
                } label: { Text(verbatim: s.name) }
                .pickerStyle(.segmented)
                .buttonBorderShape(.capsule)
            }
        } header: {
            Text("화면별 알림 표시")
        } footer: {
            Text("살짝 펼침은 아래로 내려와 본문을 두 줄까지 표시. 끈 화면에서는 알림 센터에만 표시").font(.caption).foregroundStyle(.secondary)
        }
    }

    private func style(_ id: String, shown: [String], on: [String]) -> Binding<NotiStyle> {
        Binding(get: { !on.contains(id) ? .off : (settings.notiPeekScreens.contains(id) ? .peek : .inline) }, set: { new in
            settings.notiOffScreens = DisplayChoice.notiOff(shown, off: settings.notiOffScreens, setting: id, on: new != .off)
            guard new != .off else { return }
            if new == .peek { settings.notiPeekScreens.insert(id) } else { settings.notiPeekScreens.remove(id) }
        })
    }

    @ViewBuilder
    private var list: some View {
        Section {
            featureToggle("노치에 알림 표시", "끄면 모든 앱의 알림이 원래 배너로 뜸", $settings.notiOn)
        }
        Group {
            screenSettings
            Section {
                Picker(selection: $settings.notiStay) {
                    ForEach(NotiStay.allCases) { Text($0.label).tag($0) }
                } label: {
                    Text("미리보기 표시 시간")
                    Text("자동은 글 길이에 따라 6초나 7초").font(.caption).foregroundStyle(.secondary)
                }
                .pickerStyle(.segmented)
                .buttonBorderShape(.capsule)
            }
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
