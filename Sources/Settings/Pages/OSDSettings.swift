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
