// ScreenList.swift: 지금 연결된 화면 목록. 모니터를 꽂거나 뽑거나 해상도가 바뀌는 것은 앱 전체에서 여기서만 지켜본다.
//
// 노치 관리(NotchHub)는 onChange로 노치를 다시 놓고, 설정 화면(디스플레이, 알림)은 list를 지켜보며 목록을 바꾼다.

import Cocoa
import Combine

final class ScreenList: ObservableObject {
    static let shared = ScreenList()
    /// 연결된 화면(내장 화면 먼저)
    @Published private(set) var list = ScreenInfo.connected
    /// 화면 구성이 바뀔 때마다 부른다(목록이 그대로여도: 해상도, 배치만 바뀐 때)
    var onChange: () -> Void = {}
    private var observer: NSObjectProtocol?

    private init() {
        observer = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                                          object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            let now = ScreenInfo.connected
            if now != self.list { self.list = now }
            self.onChange()
        }
    }
}
