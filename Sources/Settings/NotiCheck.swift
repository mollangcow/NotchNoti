// NotiCheck.swift: 알림 점검(시스템 알림 설정, 앱 자체 설정 안내)

import Cocoa
import SwiftUI
import Combine
import ServiceManagement

// MARK: - 알림 점검(시스템 알림 설정, 앱 자체 설정 안내)

/// macOS가 앱별로 기억하는 알림 설정(시스템 설정 → 알림)을 읽는다(2026-12-07 사용자 요청).
/// macOS 27은 알림 시스템 폴더 안의 설정 파일(group.com.apple.usernoted.plist)의 "apps" 목록에 앱마다 flags(비트 묶음)와
/// content_visibility(미리보기 보기)를 둔다. (~/Library/Preferences/com.apple.ncprefs.plist는 예전 위치로,
/// 이 Mac에서는 2026년 3월 이후 갱신되지 않은 옛 값이었다.)
/// flags 비트 뜻은 Kolide의 분석(kolide.com/blog/are-your-employees-slack-messages-leaking-while-their-screen-is-locked)을 따랐고
/// 카카오톡, 디스코드의 실제 동작과 맞는 것을 확인했다: 25 알림 허용, 3 배너, 4 알림(사라지지 않음).
/// 미리보기 보기는 기본 설정, 항상, 잠금 해제 시면 되고 안 함만 아니면 된다(상우님). 0은 기본 설정으로 확인했지만
/// 다른 값(항상, 잠금 해제 시, 안 함)이 각각 어떤 숫자인지는 확인하지 못해, 0이 아니면 직접 확인하게 한다.
/// 전체 디스크 접근 권한이 있어야 읽힌다.
struct SystemNotiStatus: Equatable {
    enum Style { case banner, alert, none }
    var allowed: Bool
    var style: Style
    /// 미리보기 보기가 기본 설정(0)인지. 아니면 항상, 잠금 해제 시, 안 함 중 하나인데 어느 것인지는 모른다.
    var previewDefault = true

    static func decode(_ flags: Int, contentVisibility: Int = 0) -> SystemNotiStatus {
        SystemNotiStatus(allowed: (flags >> 25) & 1 == 1,
                         style: (flags >> 3) & 1 == 1 ? .banner : ((flags >> 4) & 1 == 1 ? .alert : .none),
                         previewDefault: contentVisibility == 0)
    }

    enum Reading: Equatable { case ok(SystemNotiStatus), notListed, unreadable }

    static func read(_ bundleID: String) -> Reading {
        let path = usernotedDir + "/Library/Preferences/group.com.apple.usernoted.plist"
        guard let data = FileManager.default.contents(atPath: path),
              let root = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let apps = root["apps"] as? [[String: Any]] else { return .unreadable }
        guard let app = apps.first(where: { ($0["bundle-id"] as? String)?.lowercased() == bundleID.lowercased() }),
              let flags = (app["flags"] as? NSNumber)?.intValue else { return .notListed }
        return .ok(decode(flags, contentVisibility: (app["content_visibility"] as? NSNumber)?.intValue ?? 0))
    }

    /// 시스템 설정에서 그 앱의 알림 화면을 바로 여는 주소(macOS 27에서 카카오톡, 디스코드 화면이 열리는 것을 확인)
    static func settingsURL(_ bundleID: String) -> URL {
        URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=\(bundleID)")!
    }
}

/// 알림 점검 묶음(알림 탭 아래, 카카오톡과 디스코드 중 고른 앱). 무엇부터 할지 보이게 번호 붙은 단계로 나눈다(2026-12-07 상우님 요청).
/// 1단계 macOS 알림 설정은 NotchNoti가 읽어 상태를 보이고(2초마다 다시 읽음), 그다음 단계(앱 자체 설정)는
/// 그 앱의 보호된 폴더에 있어 읽지 않고 어디서 무엇으로 맞출지 안내한다. 단계마다 그 화면을 여는 버튼을 둔다.
struct NotiCheckSection: View {
    let app: PreviewApp
    /// 점검할 앱 고르기(카카오톡, 디스코드). 주면 묶음 맨 위에 보인다.
    var appPicker: Binding<PreviewApp>? = nil
    @State private var reading: SystemNotiStatus.Reading?
    private let timer = Timer.publish(every: 2, on: .main, in: .common).autoconnect()

    private var bundleID: String { app == .kakao ? "com.kakao.KakaoTalkMac" : "com.hnc.Discord" }
    /// 시스템 설정의 알림 목록에 보이는 이름
    private var systemName: String { app == .kakao ? "KakaoTalk" : "Discord" }
    private var name: String { app == .kakao ? String(localized: "카카오톡") : String(localized: "디스코드") }

    /// 앱 자체 설정 단계: 제목, 가는 길, 맞출 항목(이름, 맞출 값)
    private var appSteps: [(title: String, path: String, items: [(String, String)])] {
        if app == .kakao {
            return [(String(localized: "카카오톡 알림 설정"), String(localized: "카카오톡 → 설정 → 알림"),
                     [(String(localized: "알림창"), String(localized: "켬")), (String(localized: "알림 내용"), String(localized: "보낸 사람 + 메시지"))])]
        }
        return [(String(localized: "디스코드 알림 설정"), String(localized: "디스코드 → 사용자 설정(톱니바퀴) → 알림"),
                 [(String(localized: "데스크톱 알림 활성화"), String(localized: "켬"))]),
                (String(localized: "서버마다 알림 설정"), String(localized: "알림을 받을 서버 이름 → 알림 설정"),
                 [(String(localized: "서버 알림 설정"), String(localized: "모든 메시지")), (String(localized: "모바일 푸시 알림"), String(localized: "켬"))])]
    }

    /// 앱 자체 설정 단계를 줄 목록으로: 단계 머리(item nil), 그 단계의 항목들
    private var appRows: [(id: String, step: Int, item: (String, String)?)] {
        appSteps.enumerated().flatMap { i, step in
            [("s\(i)", i, nil)] + step.items.enumerated().map { j, item in ("s\(i)-\(j)", i, item) }
        }
    }

    var body: some View {
        Section {
            if let appPicker {
                Picker("점검할 앱", selection: appPicker) {
                    Text("카카오톡").tag(PreviewApp.kakao)
                    Text("디스코드").tag(PreviewApp.discord)
                }
                .pickerStyle(.segmented)
                .buttonBorderShape(.capsule)
            }
            stepHeader(1, String(localized: "macOS 알림 설정"), String(localized: "시스템 설정 → 알림 → \(systemName)"), button: String(localized: "알림 설정 열기")) {
                NSWorkspace.shared.open(SystemNotiStatus.settingsURL(bundleID))
            }
            systemRows
            // 단계 머리와 항목을 한 줄 목록으로 펴서 줄마다 다른 이름(id)을 준다. 단계마다 ForEach를 겹치면 항목 번호(0, 1)가
            // 단계끼리 겹쳐 다른 단계의 항목이 대신 보였다(디스코드 2단계에 3단계 항목이 보임).
            ForEach(appRows, id: \.id) { row in
                if let item = row.item {
                    itemRow(.manual, item.0, item.1)
                } else {
                    stepHeader(row.step + 2, appSteps[row.step].title, appSteps[row.step].path,
                               button: row.step == 0 ? String(localized: "\(name) 열기") : nil) { openApp() }
                }
            }
        } header: {
            Text("알림 점검")
        } footer: {
            HStack(spacing: 14) {
                legend(.good, String(localized: "확인됨")); legend(.bad, String(localized: "바꿔야 함")); legend(.manual, String(localized: "직접 확인"))
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .onAppear { check(log: true) }
        .onReceive(timer) { _ in check(log: false) }
    }

    private func openApp() {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    private func check(log shouldLog: Bool) {
        let r = SystemNotiStatus.read(bundleID)
        if shouldLog || r != reading { log("알림 점검(\(name)): \(String(describing: r))") }
        reading = r
    }

    @ViewBuilder
    private var systemRows: some View {
        switch reading {
        case .ok(let st):
            itemRow(st.allowed ? .good : .bad, String(localized: "알림 허용"), st.allowed ? String(localized: "켬") : String(localized: "꺼짐, 켜기"))
            switch st.style {
            case .banner: itemRow(.good, String(localized: "알림 스타일"), String(localized: "배너"))
            case .alert: itemRow(.bad, String(localized: "알림 스타일"), String(localized: "알림, 배너로 바꾸기"))
            case .none: itemRow(.bad, String(localized: "알림 스타일"), String(localized: "없음, 배너로 바꾸기"))
            }
            if st.previewDefault {
                itemRow(.good, String(localized: "미리보기 보기"), String(localized: "기본 설정"))
            } else {
                itemRow(.manual, String(localized: "미리보기 보기"), String(localized: "안 함만 아니면 됨"))
            }
        case .notListed:
            // 조사(이/가, 을/를)가 앱마다 달라 문장을 통째로 둔다(언어마다 따로 번역)
            if app == .kakao {
                itemRow(.bad, String(localized: "알림 목록에 KakaoTalk이 없음"), String(localized: "카카오톡을 켜고 알림을 한 번 받기"))
            } else {
                itemRow(.bad, String(localized: "알림 목록에 Discord가 없음"), String(localized: "디스코드를 켜고 알림을 한 번 받기"))
            }
        case .unreadable:
            itemRow(.unknown, String(localized: "macOS 알림 설정을 읽지 못함"), String(localized: "전체 디스크 접근 권한 필요"))
        case nil:
            EmptyView()
        }
    }

    private enum Mark { case good, bad, unknown, manual }

    private func icon(_ mark: Mark) -> some View {
        let symbol: String, color: Color
        switch mark {
        case .good: symbol = "checkmark.circle.fill"; color = .green
        case .bad: symbol = "exclamationmark.circle.fill"; color = .orange
        case .unknown: symbol = "questionmark.circle"; color = .secondary
        case .manual: symbol = "circle.dashed"; color = .secondary
        }
        return Image(systemName: symbol).foregroundStyle(color)
    }

    private func legend(_ mark: Mark, _ text: String) -> some View {
        HStack(spacing: 4) { icon(mark); Text(text) }
    }

    /// 단계 머리: 번호, 제목, 가는 길, 그 화면을 여는 버튼
    private func stepHeader(_ n: Int, _ title: String, _ path: String, button: String?, action: @escaping () -> Void) -> some View {
        HStack(spacing: 10) {
            Text("\(n)")
                .font(.system(size: 12, weight: .bold).monospacedDigit())
                .foregroundStyle(Color.white)
                .frame(width: 22, height: 22)
                .background(Circle().fill(Color.accentColor))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(path).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if let button { Button(button, action: action) }
        }
        .padding(.top, n == 1 ? 0 : 6)
    }

    /// 단계 안 항목: 상태 기호, 이름, 오른쪽에 지금 값(자동) 또는 맞출 값(직접 확인)
    private func itemRow(_ mark: Mark, _ title: String, _ value: String) -> some View {
        HStack(spacing: 10) {
            icon(mark).font(.system(size: 14)).frame(width: 22)
            Text(title)
            Spacer()
            Text(value)
                .foregroundStyle(mark == .bad ? Color.orange : (mark == .manual ? Color.primary : Color.secondary))
                .fontWeight(mark == .manual ? .semibold : .regular)
        }
    }
}

// 알림, 음악, 시스템 OSD 미리보기(움직이는 알약)는 SettingsPreviews.swift에 있다.

extension View {
    /// 설정 항목 공통 모양: 묶음 목록, 좌우 여백 24. 창 크기는 고정이고 넘치면 스크롤한다.
    /// 버튼은 테두리 있는 캡슐(2026-12-07). 처음엔 macOS 27 글래스 버튼(.glass)을 썼는데, 밝은 묶음 목록 위에서는
    /// 바탕이 거의 보이지 않아 글자처럼 보였다(상우님: "설정 열기가 버튼처럼 안 보여").
    func settingsForm() -> some View {
        self.formStyle(.grouped)
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            .contentMargins(.horizontal, 4, for: .scrollContent)   // 기본 여백(20)에 더해 모든 항목에서 좌우 24pt
            .contentMargins(.vertical, 12, for: .scrollContent)
    }
}
