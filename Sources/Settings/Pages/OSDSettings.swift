// OSDSettings.swift: 설정 → 시스템 OSD

import Cocoa
import SwiftUI

/// 시스템 OSD
struct OSDSettingsView: View {
    @ObservedObject var settings = AppSettings.shared
    var body: some View {
        Form {
            // 표시마다 켜기와 그 미리보기를 한 묶음으로 둔다(2026-12-07 사용자 요청)
            Section {
                featureToggle("볼륨", $settings.osdVolume)
                OSDPreview(kind: .volume, on: settings.osdVolume)
            }
            Section {
                featureToggle("밝기", $settings.osdBrightness)
                OSDPreview(kind: .brightness, on: settings.osdBrightness)
            }
            Section {
                featureToggle("입력 소스", $settings.osdInput)
                OSDPreview(kind: .input, on: settings.osdInput)
            }
            Section {
                featureToggle("집중 모드", $settings.osdFocus)
                OSDPreview(kind: .focus, on: settings.osdFocus)
            }
        }
        .settingsForm()
    }
}
