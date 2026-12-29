// DisplaySettings.swift: 설정 → 디스플레이

import Cocoa
import SwiftUI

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
