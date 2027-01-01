// ControlCenterSettings.swift: 설정 → 제어 센터

import Cocoa
import SwiftUI
import Combine
import UniformTypeIdentifiers

/// 제어 센터: 알림 센터 오른쪽 위에 둘 버튼을 하나씩 켜고 끈다(2026-12-30 상우님 요청으로 디스플레이에서 나눔)
struct ControlCenterSettingsView: View {
    @ObservedObject var settings = AppSettings.shared
    @State private var tick = 0
    private let timer = Timer.publish(every: 2, on: .main, in: .common).autoconnect()

    var body: some View {
        Form {
            Section {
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
                featureToggle("스크롤 캡처", $settings.dashCapture)
                if settings.dashCapture {
                    ShortcutRow(shortcut: $settings.captureShortcut, standard: .captureDefault,
                                others: [settings.dashboardShortcut, settings.dashClipboard ? settings.clipboardShortcut : nil])
                    let _ = tick
                    PermissionRow(permission: .screen)
                }
            }
            Section {
                featureToggle("계산기", $settings.dashCalculator)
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
