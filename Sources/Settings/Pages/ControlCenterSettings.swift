// ControlCenterSettings.swift: 설정 → 제어 센터

import SwiftUI

/// 제어 센터: 알림 센터 오른쪽 위에 둘 버튼을 하나씩 켜고 끈다(2026-12-30 상우님 요청으로 디스플레이에서 나눔)
struct ControlCenterSettingsView: View {
    @ObservedObject var settings = AppSettings.shared

    var body: some View {
        Form {
            Section {
                featureToggle("타이머", "눌러서 시간을 고르면 바로 시작", $settings.dashTimer)
                featureToggle("스톱워치", "누르면 바로 시작", $settings.dashStopwatch)
            } footer: {
                Text("켠 버튼은 알림 센터 오른쪽 위에 표시\n타이머와 스톱워치는 한 번에 하나만 사용 가능")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .settingsForm()
    }
}
