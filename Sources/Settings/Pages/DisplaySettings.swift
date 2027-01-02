// DisplaySettings.swift: 설정 → 디스플레이

import Cocoa
import SwiftUI

/// 디스플레이: 화면마다 무엇을 띄울지(NotchNoti 표시, 알림이 뜨는 방식, 지금 재생 중)를 한곳에서 고르고,
/// 모든 화면에 함께 적용하는 것과 아일랜드 모습을 그 아래에 둔다
/// (2027-01-02 상우님 요청: 알림 탭의 화면별 설정을 옮겨 오고 지금 재생 중을 더함, 알림 센터를 여는 방식은 알림 센터 탭으로)
struct DisplaySettingsView: View {
    @ObservedObject var settings = AppSettings.shared
    /// 연결된 화면(설정 창을 연 채로 모니터를 꽂거나 뽑으면 바뀐다)
    @ObservedObject private var connected = ScreenList.shared

    var body: some View {
        let screens = connected.list
        let shown = ScreenInfo.targets(settings.displays, screens)
        Form {
            Section {
                DisplaysPreview(screens: screens, targets: shown, playing: Set(shown).subtracting(settings.playingOffScreens))
            }
            ForEach(screens) { s in
                Section {
                    // 내장 화면은 늘 표시, 외장 모니터는 하나씩 켜고 끈다(2026-12-29 상우님 결정)
                    if !s.builtin { Toggle("NotchNoti 표시", isOn: externalOn(s.id)) }
                    if shown.contains(s.id) { content(s.id, shown: shown) }
                } header: {
                    Text(verbatim: s.name)
                } footer: {
                    // 켠 화면이 없어 대신 띄운 때(맥북을 덮음, 내장 화면이 없는 맥)
                    if shown.contains(s.id), !settings.displays.isOn(s.id, builtin: s.builtin) {
                        Text("켠 화면이 없어 주 화면에 표시").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            Section("모든 화면") {
                featureToggle("새 모니터에도 표시", $settings.displays.newOn)
                // 전체 화면 앱 위에서는 기본 표시를 숨긴다(2026-12-07 상우님 요청)
                featureToggle("전체 화면에서 숨기기", "알림과 OSD는 계속 표시", $settings.fullscreenHide)
            }
            Section("아일랜드") {
                // 노치 없는 화면(외장 모니터)의 아일랜드가 비어 있을 때 보일 것
                Picker("대기 표시", selection: $settings.islandIdle) {
                    ForEach(Island.IdleInfo.allCases) { i in Text(i.label).tag(i) }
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
        }
        .settingsForm()
    }

    /// 화면 하나에 띄울 것. 기능 자체를 껐으면 흐리게 둔다.
    @ViewBuilder
    private func content(_ id: String, shown: [String]) -> some View {
        let on = DisplayChoice.notiTargets(shown, off: settings.notiOffScreens)
        Picker("알림", selection: notiStyle(id, shown: shown, on: on)) {
            // 하나 남은 화면에는 끔을 두지 않는다(모두 끄려면 알림 탭의 "노치에 알림 표시")
            ForEach(NotiStyle.allCases.filter { $0 != .off || on != [id] }) { Text($0.label).tag($0) }
        }
        .pickerStyle(.segmented)
        .buttonBorderShape(.capsule)
        .disabled(!settings.notiOn)
        // 음악, 웹, 통화를 함께 켜고 끈다(2027-01-02 상우님 결정)
        Toggle("지금 재생 중", isOn: playingOn(id))
            .disabled(!settings.music && !(settings.musicSources[.web] ?? MusicSource.web.isOn) && !settings.discordVoice)
    }

    private func externalOn(_ id: String) -> Binding<Bool> {
        Binding(get: { settings.displays.isOn(id, builtin: false) }, set: { settings.displays.external[id] = $0 })
    }

    private func playingOn(_ id: String) -> Binding<Bool> {
        Binding(get: { !settings.playingOffScreens.contains(id) }, set: { on in
            if on { settings.playingOffScreens.remove(id) } else { settings.playingOffScreens.insert(id) }
        })
    }

    /// 화면마다 알림이 뜨는 방식(2026-12-29 상우님 요청)
    private func notiStyle(_ id: String, shown: [String], on: [String]) -> Binding<NotiStyle> {
        Binding(get: { !on.contains(id) ? .off : (settings.notiPeekScreens.contains(id) ? .peek : .inline) }, set: { new in
            settings.notiOffScreens = DisplayChoice.notiOff(shown, off: settings.notiOffScreens, setting: id, on: new != .off)
            guard new != .off else { return }
            if new == .peek { settings.notiPeekScreens.insert(id) } else { settings.notiPeekScreens.remove(id) }
        })
    }
}
