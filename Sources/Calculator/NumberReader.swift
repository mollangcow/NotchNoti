// NumberReader.swift: 화면 그림에서 숫자와 자리를 읽는다(macOS 글자 인식 Vision). 읽은 그림과 글은 저장하지 않고 로그에도 남기지 않는다.
//
// 2026-12-30 인식 시험(숫자 764개): 그림을 통째로 읽으면 촘촘한 표에서 많이 놓쳐 90.8%, 네 칸으로 나눠 읽으면 98.8%였다.

import Cocoa
import Vision

/// 화면에서 찾은 숫자 하나. 자리는 화면 왼쪽 위가 원점인 0~1 비율
struct ScreenNumber: Equatable {
    var number: CalcNumber
    var box: CGRect
}

enum NumberReader {
    /// 그림을 네 칸으로 나눠 동시에 읽는다(뒤 스레드에서 부른다)
    static func read(_ image: CGImage) -> [ScreenNumber] {
        let W = CGFloat(image.width), H = CGFloat(image.height), n = 2
        let lock = NSLock()
        var found: [(NumberText.Found, CGRect)] = []
        DispatchQueue.concurrentPerform(iterations: n * n) { k in
            // 칸마다 이웃과 조금 겹쳐 읽고, 가운데가 그 칸에 든 숫자만 쓴다(두 칸에 걸친 숫자가 잘리거나 두 번 나오지 않게)
            let cell = CGRect(x: W / CGFloat(n) * CGFloat(k % n), y: H / CGFloat(n) * CGFloat(k / n), width: W / CGFloat(n), height: H / CGFloat(n))
            let area = cell.insetBy(dx: -W * 0.06, dy: -H * 0.03).intersection(CGRect(x: 0, y: 0, width: W, height: H)).integral
            guard let part = copy(image, area) else { return }
            for (f, b) in lines(part) {
                let q = CGRect(x: area.minX + b.minX * area.width, y: area.minY + b.minY * area.height,
                               width: b.width * area.width, height: b.height * area.height)
                guard cell.contains(CGPoint(x: q.midX, y: q.midY)) else { continue }
                lock.withLock { found.append((f, CGRect(x: q.minX / W, y: q.minY / H, width: q.width / W, height: q.height / H))) }
            }
        }
        return zip(NumberText.settle(found.map(\.0)), found).map { ScreenNumber(number: $0, box: $1.1) }
    }

    /// 인식 기능을 이 Mac에 맞게 준비한다. macOS가 앱마다 처음 한 번 30초 넘게 준비하고 결과를 저장해 두므로,
    /// 작은 그림을 미리 읽혀 둔다(그 뒤로는 앱을 다시 켜거나 업데이트해도 1초 안에 끝난다).
    static func prepare() {
        let s = NSAttributedString(string: "12,345", attributes: [.font: NSFont.systemFont(ofSize: 24), .foregroundColor: NSColor.black])
        guard let c = context(200, 60) else { return }
        c.setFillColor(.white)
        c.fill(CGRect(x: 0, y: 0, width: 200, height: 60))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
        s.draw(at: NSPoint(x: 20, y: 15))
        NSGraphicsContext.restoreGraphicsState()
        if let i = c.makeImage() { _ = lines(i) }
    }

    private static func lines(_ image: CGImage) -> [(NumberText.Found, CGRect)] {
        let r = VNRecognizeTextRequest()
        r.recognitionLevel = .accurate
        r.recognitionLanguages = ["ko-KR", "en-US"]
        r.usesLanguageCorrection = false
        do { try VNImageRequestHandler(cgImage: image).perform([r]) } catch { log("계산기: 글자 인식 실패(\((error as NSError).code))"); return [] }
        return (r.results ?? []).flatMap { o -> [(NumberText.Found, CGRect)] in
            guard let c = o.topCandidates(1).first else { return [] }
            return NumberText.find(in: c.string).compactMap { f in
                guard let b = (try? c.boundingBox(for: f.range))?.boundingBox else { return nil }
                return (f, CGRect(x: b.minX, y: 1 - b.maxY, width: b.width, height: b.height))
            }
        }
    }

    private static func context(_ w: Int, _ h: Int) -> CGContext? {
        CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    }

    /// 한 칸을 새 메모리에 그린다. 큰 그림을 잘라 만든 CGImage를 여러 스레드에서 바로 읽히면 죽었다(2026-12-30 시험, 4K).
    private static func copy(_ i: CGImage, _ r: CGRect) -> CGImage? {
        guard let c = context(Int(r.width), Int(r.height)) else { return nil }
        c.draw(i, in: CGRect(x: -r.minX, y: r.maxY - CGFloat(i.height), width: CGFloat(i.width), height: CGFloat(i.height)))
        return c.makeImage()
    }
}
