// ControlCenterSettings.swift: 설정 → 제어 센터

import SwiftUI
import Combine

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
}
