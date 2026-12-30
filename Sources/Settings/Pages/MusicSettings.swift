// MusicSettings.swift: 설정 → 지금 재생 중

import Cocoa
import SwiftUI

/// 음악
/// 지금 재생 중: 위쪽 탭으로 음악(음악 앱)과 웹(브라우저 재생)을 나눈다(2026-12-10 상우님 요청).
/// 음악은 예전 음악 탭 그대로이고, 웹은 따로 켜고 끄며 미리보기에서 이름과 앨범 커버를 가릴 수 있다.
/// 파형, 일시정지 후 표시, 소리 출력은 둘 다에 쓰여, 음악이나 웹 중 하나라도 켜져 있으면 바꿀 수 있다.
/// (--settings-playing web: 확인용으로 웹 탭부터 연다)
struct MusicSettingsView: View {
    @ObservedObject var settings = AppSettings.shared
    /// 위쪽 탭: 음악, 웹, 통화(2026-12-21 상우님 요청으로 디스코드 음성 채널을 알림 설정에서 옮겨 옴)
    private enum Tab { case music, web, call }
    @State private var tab: Tab = {
        switch LaunchOptions.settingsPlaying.first {
        case "web": return .web
        case "call": return .call
        default: return .music
        }
    }()

    private var webOn: Binding<Bool> {
        Binding(get: { settings.musicSources[.web] ?? MusicSource.web.isOn }, set: { settings.musicSources[.web] = $0 })
    }
    /// 음악 앱과 웹이 함께 쓰는 설정(파형, 일시정지 후 표시, 소리 출력)을 바꿀 수 있는지
    private var sharedOn: Bool { settings.music || webOn.wrappedValue }

    var body: some View {
        VStack(spacing: 0) {
            Picker("지금 재생 중", selection: $tab) {
                Text("음악").tag(Tab.music)
                Text("웹").tag(Tab.web)
                Text("통화").tag(Tab.call)
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .buttonBorderShape(.capsule)
            .fixedSize()
            .padding(.top, 14)
            .padding(.bottom, 2)
            Form {
                switch tab {
                case .music: music
                case .web: web
                case .call: call
                }
            }
            .settingsForm()
            .id(tab)   // 탭을 바꾸면 스크롤을 맨 위부터
        }
    }

    /// 통화: 지금은 디스코드 음성 채널만
    @ViewBuilder
    private var call: some View {
        Section("디스코드") {
            featureToggle("음성 채널 표시와 제어", $settings.discordVoice)
            featureToggle("통화 파형", "주황은 나, 초록은 상대. 음악과 함께일 때는 표시 안 함", $settings.voiceWave)
                .disabled(!settings.discordVoice)
            // 통화 파형을 켜 두면 필요한 두 권한의 상태를 바로 아래에 보인다. 소리는 세기만 읽고 저장하지 않는다.
            if settings.discordVoice && settings.voiceWave {
                PermissionRow(permission: .audio)
                PermissionRow(permission: .microphone)
            }
        }
    }

    @ViewBuilder
    private var music: some View {
        Section {
            featureToggle("음악 표시", $settings.music)
            featureToggle("음악 연동 파형", $settings.liveWave)
                .disabled(!sharedOn)
            // 음악 연동 파형을 켜 두면 그 권한 상태를 바로 아래에 보인다(2026-12-07 사용자 요청)
            if sharedOn && settings.liveWave {
                PermissionRow(permission: .audio)
            }
            // 일시정지한 음악을 노치, 아일랜드에 얼마나 남겨 둘지(2026-12-08 상우님 요청)
            Picker(selection: $settings.pauseKeep) {
                ForEach(PauseKeep.allCases) { k in Text(k.label).tag(k) }
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text("일시정지 후 표시")
                    Text("웹 브라우저 재생은 일시정지 후 다른 앱으로 넘어가면 사라짐").font(.caption).foregroundStyle(.secondary)
                }
            }
            .pickerStyle(.segmented)
            .buttonBorderShape(.capsule)
            .disabled(!sharedOn)
            featureToggle("소리 출력", $settings.dashOutput)
                .disabled(!sharedOn)
        }
        Section("음악 앱") {
            ForEach(MusicSource.allCases.filter { $0 != .web }) { src in
                featureToggle(verbatim: src.title, src.note, Binding(
                    get: { settings.musicSources[src] ?? src.isOn },
                    set: { settings.musicSources[src] = $0 }))
            }
        }
        .disabled(!settings.music)
        .opacity(settings.music ? 1 : 0.5)
        Section {
            WavePreview(style: settings.waveStyle)
            Picker("파형 모양", selection: $settings.waveStyle) {
                Text("물결").tag("siri")
                Text("막대").tag("bars")
            }
            .pickerStyle(.segmented)
            .buttonBorderShape(.capsule)
        }
        .disabled(!sharedOn)
        .opacity(sharedOn ? 1 : 0.5)
    }

    @ViewBuilder
    private var web: some View {
        Section {
            featureToggle("웹 재생 표시", "다른 사이트의 재생도 표시될 수 있음", webOn)
            Group {
                segmented("이름", $settings.webTitle)
                segmented("앨범 커버", $settings.webArt)
            }
            .disabled(!webOn.wrappedValue)
            .opacity(webOn.wrappedValue ? 1 : 0.5)
        } footer: {
            Text("미리보기에만 적용, 알림 센터에는 그대로 표시")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func segmented<T: CaseIterable & Hashable & Identifiable>(_ title: LocalizedStringKey, _ value: Binding<T>) -> some View
        where T.AllCases: RandomAccessCollection, T: LabeledChoice {
        Picker(title, selection: value) {
            ForEach(T.allCases) { v in Text(v.label).tag(v) }
        }
        .pickerStyle(.segmented)
        .buttonBorderShape(.capsule)
    }
}
