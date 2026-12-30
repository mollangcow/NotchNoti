// SettingsPages.swift: 설정 창의 왼쪽 목록과 화면 전환, 설정 화면들이 함께 쓰는 줄 모양
// 화면 하나하나는 Pages/에, 움직이는 미리보기는 Previews/에 있다.

import Cocoa
import SwiftUI
import Combine

/// 설정 창 왼쪽 목록
enum SettingsPage: String, CaseIterable, Identifiable {
    case general, display, controlCenter, notifications, music, osd, emoji
    var id: Self { self }
    var title: String {
        switch self {
        case .general: return String(localized: "일반")
        case .display: return String(localized: "디스플레이")
        case .controlCenter: return String(localized: "제어 센터")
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
        case .controlCenter: return "switch.2"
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

/// 설정 창: 왼쪽 사이드바(일반, 디스플레이, 제어 센터, 알림, 지금 재생 중, 시스템 OSD, 이모지)와 오른쪽 내용. 창 크기는 고정이고 내용은 스크롤한다.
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
                case .controlCenter: ControlCenterSettingsView()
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

/// 기능 스위치. 글자는 번역할 문구로 본다(Text("…")처럼).
/// 설명은 이름, 버튼, 미리보기로 알 수 없는 것(권한, 끄면 생기는 일, 예외)이 있을 때만 붙인다. "누르면 시작"처럼 보면 아는 말은
/// 쓰지 않는다(2026-12-30 상우님).
func featureToggle(_ title: LocalizedStringKey, _ note: LocalizedStringKey, _ on: Binding<Bool>) -> some View {
    toggleRow(Text(title), Text(note), on)
}
func featureToggle(_ title: LocalizedStringKey, _ on: Binding<Bool>) -> some View {
    toggleRow(Text(title), nil, on)
}

/// 이미 번역한 글(String(localized:)로 만든 이름)을 그대로 쓰는 스위치
func featureToggle(verbatim title: String, _ note: String?, _ on: Binding<Bool>) -> some View {
    toggleRow(Text(verbatim: title), note.map { Text(verbatim: $0) }, on)
}

private func toggleRow(_ title: Text, _ note: Text?, _ on: Binding<Bool>) -> some View {
    Toggle(isOn: on) {
        VStack(alignment: .leading, spacing: 2) {
            title
            if let note { note.font(.caption).foregroundStyle(.secondary) }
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
