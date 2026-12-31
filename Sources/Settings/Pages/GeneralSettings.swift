// GeneralSettings.swift: 설정 → 일반, 권한 한 줄(PermissionRow)

import Cocoa
import SwiftUI
import Combine
import ServiceManagement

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
                LabeledContent("피드백") { Button("피드백 보내기") { Feedback.open() } }
            }
            Section("권한") {
                let _ = tick   // 2초마다 다시 그려 상태를 새로 읽는다
                ForEach(Permission.used) { p in PermissionRow(permission: p) }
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
                Text(state == nil ? p.unknownNote : p.purpose)
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if state == false {
                Button("설정 열기") { NSWorkspace.shared.open(p.settingsURL) }
            } else if state == nil, p == .microphone {
                // 마이크는 물어볼 수 있다(시스템 설정에는 물어본 뒤에야 앱이 나온다)
                Button("허용하기") { MicPermission.request { _ in } }
            } else if state == nil {
                Button("확인하기") { NSWorkspace.shared.open(p.settingsURL) }
            }
        }
    }
}
