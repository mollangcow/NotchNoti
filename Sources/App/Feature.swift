// Feature.swift: 앱 기능 하나(음악, 알림, 통화, OSD)의 공통 모양. AppDelegate가 목록으로 갖고 시작, 설정 반영, 노치가 알린 일을 맡긴다.
//
// 기능을 더할 때: 새 기능 파일에 Feature를 따르는 클래스를 만들고 AppDelegate.features에 한 줄을 넣는다.
// 감시자와 그 상태는 기능 안에 두고, 노치에는 NotchHub로만 보낸다.

import Foundation

protocol Feature: AnyObject {
    /// 감시를 시작한다(데모와 진단 실행에서는 부르지 않는다)
    func start()
    /// 설정이 바뀌면 바로 반영할 것(나머지는 쓸 때마다 설정을 읽는다)
    func applySettings()
    /// 노치가 알린 일 중 이 기능이 맡는 것을 처리한다. 맡았으면 true.
    func handle(_ event: NotchEvent) -> Bool
    /// 앱이 끝날 때 되돌려 놓을 것
    func stop()
}

extension Feature {
    func applySettings() {}
    func handle(_ event: NotchEvent) -> Bool { false }
    func stop() {}
}
