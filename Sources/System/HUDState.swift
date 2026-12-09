// HUDState.swift: 볼륨, 밝기, 입력 소스, 집중 모드 표시 상태

import Cocoa
import CoreAudio
import AudioToolbox
import Accelerate
import Carbon
import ScriptingBridge

// MARK: - 볼륨·밝기

enum HUDKind: Equatable { case volume, brightness, input, focus }

struct HUDState: Equatable {
    var kind: HUDKind
    var level: Float
    var muted = false
    /// 입력 소스(input): 지금 입력 소스의 글자("한", "A", "あ")
    var glyph = ""
    /// 입력 소스(input): 칸으로 보일 글자들(켜 둔 입력 소스 순서). 비어 있으면 칸 대신 지금 글자와 이름(name)을 보인다.
    var options = ["한", "A"]   // 번역 안 함: 입력 소스 글자
    /// 입력 소스(input): 칸으로 보이지 못할 때(다섯 개 이상, 같은 글자가 겹침) 지금 글자 옆에 쓸 입력 소스 이름
    var name = ""
    /// 집중 모드(focus): 켜졌는지와 그 모드의 SF Symbol 이름
    var focusOn = false
    var symbol = ""
}
