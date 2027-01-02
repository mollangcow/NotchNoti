// NotificationCenterSettings.swift: 설정 → 알림 센터

import Cocoa
import SwiftUI
import Combine
import UniformTypeIdentifiers

/// 알림 센터: 여는 방식과 단축키, 날짜, 그리고 오른쪽 위 제어 센터의 버튼을 하나씩 켜고 끈다
/// (2027-01-02 상우님 요청으로 제어 센터 탭과 디스플레이 탭의 알림 센터 설정을 합침)
struct NotificationCenterSettingsView: View {
    @ObservedObject var settings = AppSettings.shared
    @ObservedObject private var nav = SettingsNav.shared
    @State private var tick = 0
    private let timer = Timer.publish(every: 2, on: .main, in: .common).autoconnect()

    var body: some View {
        ScrollViewReader { proxy in
            form
                .onAppear { show(nav.row, proxy) }
                .onChange(of: nav.row) { _, row in show(row, proxy) }
        }
    }

    /// 그 줄이 보이게 스크롤한다(탭이 막 바뀐 때는 목록이 자리 잡은 다음에)
    private func show(_ row: SettingsNav.Row?, _ proxy: ScrollViewProxy) {
        guard let row else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            proxy.scrollTo(row, anchor: .center)
            nav.row = nil
        }
    }

    private var form: some View {
        Form {
            Section("열기") {
                Picker("여는 방식", selection: $settings.dashboardOpen) {
                    Text("마우스 오버").tag("hover")
                    Text("클릭").tag("click")
                }
                .pickerStyle(.segmented)
                .buttonBorderShape(.capsule)
                OpenModePreview(mode: settings.dashboardOpen)
                ShortcutRow(shortcut: $settings.dashboardShortcut, standard: .dashboardDefault, others: [AppSettings.clipboardOn ? settings.clipboardShortcut : nil, AppSettings.captureOn ? settings.captureShortcut : nil])
            }
            Section {
                featureToggle("날짜", $settings.dashDate)
            }
            Section("제어 센터") {
                featureToggle("타이머", $settings.dashTimer)
                featureToggle("스톱워치", $settings.dashStopwatch)
            }
            Section {
                featureToggle("클립보드", $settings.dashClipboard)
                if settings.dashClipboard {
                    ShortcutRow(shortcut: $settings.clipboardShortcut, standard: .clipboardDefault, others: [settings.dashboardShortcut, settings.dashCapture ? settings.captureShortcut : nil])
                    Picker("보관 개수", selection: $settings.clipboardLimit) {
                        Text("50개").tag(50)
                        Text("100개").tag(100)
                        Text("200개").tag(200)
                    }
                    featureToggle("스크린샷을 클립보드에만 저장",
                                  "켜면 macOS 스크린샷이 데스크탑에 파일로 쌓이지 않고 클립보드에만 저장됩니다",
                                  $settings.clipboardScreenshotOnly)
                    LabeledContent("저장 위치") {
                        HStack(spacing: 8) {
                            Text(verbatim: FileManager.default.displayName(atPath: ScreenshotTargetSetting.saveDirectoryURL().path))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Button("변경…") { pickSaveFolder() }
                            if !settings.clipboardSaveFolder.isEmpty {
                                Button("기본값") { settings.clipboardSaveFolder = "" }
                            }
                        }
                    }
                    LabeledContent("기록 제외 앱") {
                        Button("앱 추가…") { pickExcludedApps() }
                    }
                    ForEach(settings.clipboardExcludedApps, id: \.self) { bundleID in
                        HStack(spacing: 8) {
                            Image(nsImage: appIcon(bundleID))
                                .resizable()
                                .frame(width: 18, height: 18)
                            Text(verbatim: NotiSources.settingsName(bundleID))
                                .lineLimit(1)
                            Spacer()
                            Button("제거") {
                                settings.removeClipboardExcludedApp(bundleID)
                            }
                        }
                    }
                }
            } footer: {
                if settings.dashClipboard {
                    Text("지정한 앱에서 복사한 텍스트와 링크는 클립보드에 저장하지 않습니다(이미지와 파일은 그대로 저장). 비밀번호 관리자의 숨김 복사는 자동으로 제외됩니다.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Section {
                featureToggle("스크롤 캡처", $settings.dashCapture).id(SettingsNav.Row.capture)
                if settings.dashCapture {
                    ShortcutRow(shortcut: $settings.captureShortcut, standard: .captureDefault,
                                others: [settings.dashboardShortcut, settings.dashClipboard ? settings.clipboardShortcut : nil])
                    let _ = tick
                    PermissionRow(permission: .screen)
                }
            }
            Section {
                featureToggle("계산기", $settings.dashCalculator).id(SettingsNav.Row.calculator)
                if settings.dashCalculator {
                    let _ = tick   // 2초마다 다시 그려 권한 상태를 새로 읽는다
                    PermissionRow(permission: .screen)
                }
            }
        }
        .settingsForm()
        .onReceive(timer) { _ in tick += 1 }
    }

    private func pickSaveFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = ScreenshotTargetSetting.saveDirectoryURL()
        panel.prompt = String(localized: "선택")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        settings.clipboardSaveFolder = url.path
    }

    private func pickExcludedApps() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.prompt = String(localized: "추가")
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            if let bid = Bundle(url: url)?.bundleIdentifier {
                settings.addClipboardExcludedApp(bid)
            }
        }
    }
}
