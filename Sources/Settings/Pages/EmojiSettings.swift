// EmojiSettings.swift: 설정 → 이모지

import Cocoa
import SwiftUI
import Combine

/// 이모지: 패널 켜기와 시스템 fn 키 동작(동작 안 함이어야 시스템 이모지 창이 같이 뜨지 않는다)
struct EmojiSettingsView: View {
    @ObservedObject var settings = AppSettings.shared
    @State private var fn = FnKeySetting.current
    private let timer = Timer.publish(every: 2, on: .main, in: .common).autoconnect()

    var body: some View {
        Form {
            Section {
                featureToggle("이모지 패널", "fn 키로 이모지 패널 열기", $settings.emoji)
                EmojiPreview(on: settings.emoji, firstTab: settings.emojiFirstTab)
                // 패널을 열 때 처음 보이는 탭(2026-12-07 상우님 요청. 기본 얼굴, 최근 사용도 고를 수 있다)
                Picker("처음 여는 탭", selection: $settings.emojiFirstTab) {
                    Label("최근 사용", systemImage: "clock").tag("recents")
                    ForEach(EmojiData.categories, id: \.id) { c in Label(c.title, systemImage: c.symbol).tag(c.id) }
                }
                .disabled(!settings.emoji)
            }
            Section("fn 키 시스템 동작") {
                let ok = fn == 0
                HStack(spacing: 10) {
                    Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                        .foregroundStyle(ok ? Color.green : Color.orange)
                        .font(.system(size: 15))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(FnKeySetting.label(fn))
                        Text(ok ? "노치 이모지 패널만 뜸" : "시스템 이모지 창도 같이 뜸")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if !ok {
                        Button("동작 안 함으로 바꾸기") {
                            FnKeySetting.setDoNothing()
                            fn = FnKeySetting.current
                        }
                    }
                }
                HStack {
                    Text("이모지 패널을 끄면 원래 설정으로 되돌림")
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("키보드 설정 열기") { NSWorkspace.shared.open(FnKeySetting.keyboardSettingsURL) }
                        .controlSize(.small)
                }
            }
            .disabled(!settings.emoji)
            .opacity(settings.emoji ? 1 : 0.5)
        }
        .settingsForm()
        .onReceive(timer) { _ in fn = FnKeySetting.current }
    }
}
