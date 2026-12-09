// AppMover.swift: 응용 프로그램 폴더로 옮기기

import Cocoa
import SwiftUI
import Combine
import ServiceManagement

// MARK: - 응용 프로그램 폴더로 옮기기

/// 처음 켰을 때 앱이 응용 프로그램 폴더 밖(다운로드 폴더 등)에 있으면 옮길지 묻는다.
/// 다운로드 폴더에서 바로 연 앱은 macOS가 읽기 전용 임시 위치에서 실행해(격리 실행) 앱 안 업데이트가 앱을 바꿔 끼울 수 없고,
/// 권한 목록에도 임시 위치의 앱으로 올라가 헷갈린다. 옮기면 원래 자리의 앱은 휴지통으로 보내고 응용 프로그램 폴더의 앱을 다시 켠다.
/// 개발용: --no-move(묻지 않음), --move-to <폴더>(응용 프로그램 폴더 대신), --move-yes(묻지 않고 옮김)
enum AppMover {
    private static let dontAskKey = "move.dontAsk"

    /// 옮기기로 해서 이 앱을 끝낼 참이면 true(앱 시작을 더 진행하지 않는다)
    static func offerMoveIfNeeded() -> Bool {
        let source = UpdateChecker.installLocation()   // 격리 실행 중이면 원래 자리
        let destDir = LaunchOptions.moveTo.first ?? "/Applications"
        let inApps = source.path.hasPrefix(destDir + "/") || source.path.hasPrefix(NSHomeDirectory() + "/Applications/")
        if inApps || LaunchOptions.noMove || UserDefaults.standard.bool(forKey: dontAskKey) { return false }
        // 개발 빌드(저장소의 build 폴더 안, 위쪽 폴더에 build.sh가 있음)는 묻지 않는다
        var dir = source.deletingLastPathComponent()
        for _ in 0..<3 {
            if FileManager.default.fileExists(atPath: dir.appendingPathComponent("build.sh").path) { return false }
            dir = dir.deletingLastPathComponent()
        }
        if !LaunchOptions.moveYes {
            NSApp.activate(ignoringOtherApps: true)
            let a = NSAlert()
            a.messageText = String(localized: "NotchNoti를 응용 프로그램 폴더로 옮길까요?")
            a.informativeText = String(localized: "응용 프로그램 폴더에 있어야 업데이트를 자동으로 설치할 수 있어요.")
            a.addButton(withTitle: String(localized: "옮기기"))
            a.addButton(withTitle: String(localized: "나중에"))
            a.showsSuppressionButton = true
            a.suppressionButton?.title = String(localized: "다시 묻지 않기")
            let answer = a.runModal()
            if a.suppressionButton?.state == .on { UserDefaults.standard.set(true, forKey: dontAskKey) }
            guard answer == .alertFirstButtonReturn else { return false }
        }
        let dest = URL(fileURLWithPath: destDir).appendingPathComponent("NotchNoti.app")
        log("앱 옮기기: \(UpdateChecker.locationKind(source)) → \(destDir == "/Applications" ? "응용 프로그램 폴더" : "지정 폴더")")
        let fm = FileManager.default
        if fm.isWritableFile(atPath: destDir), !fm.fileExists(atPath: dest.path) || fm.isWritableFile(atPath: dest.path) {
            do {
                if fm.fileExists(atPath: dest.path) { try fm.trashItem(at: dest, resultingItemURL: nil) }   // 이전 버전은 휴지통으로
                try fm.copyItem(at: source, to: dest)
            } catch {
                log("앱 옮기기 실패: \(error.localizedDescription)")
                failAlert(String(localized: "응용 프로그램 폴더로 옮기지 못했어요.")); return false
            }
        } else {
            // 응용 프로그램 폴더에 쓸 수 없는 계정이면 macOS 관리자 암호 창으로 옮긴다
            if case .failure(let why) = UpdateChecker.adminReplace(source, at: dest) {
                log("앱 옮기기 실패(관리자 권한): \(why.text)")
                failAlert(why.text); return false
            }
        }
        // 이미 이 앱을 열기로 허락했으므로 인터넷에서 받은 표시를 지워, 옮긴 앱이 다시 격리 실행되지 않게 한다
        let x = Process()
        x.executableURL = URL(fileURLWithPath: "/usr/bin/xattr")
        x.arguments = ["-dr", "com.apple.quarantine", dest.path]
        try? x.run(); x.waitUntilExit()
        // 원래 자리의 앱은 휴지통으로(못 보내도 옮긴 앱은 그대로 쓴다)
        try? fm.trashItem(at: source, resultingItemURL: nil)
        log("앱 옮기기 완료, 옮긴 앱을 켬")
        return UpdateChecker.relaunch(dest)
    }

    private static func failAlert(_ text: String) {
        if LaunchOptions.moveYes { return }
        let a = NSAlert()
        a.messageText = text
        a.informativeText = String(localized: "Finder에서 NotchNoti를 응용 프로그램 폴더로 끌어다 놓아 주세요.")
        a.addButton(withTitle: String(localized: "확인"))
        a.runModal()
    }
}
