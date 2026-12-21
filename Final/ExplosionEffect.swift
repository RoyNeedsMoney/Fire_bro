import AVFoundation
import CoreGraphics
import CoreImage
import CoreImage.CIFilterBuiltins
import CoreText
import Foundation
import ImageIO
import UIKit

// MARK: - 爆炸時間軸

/// 爆炸版的所有時間點只由「影片長度」與「影片時間」決定，預覽、匯出與混音共用：
/// 1. 引信：dun-dun-dun 三下重音，每一下畫面往臉「戲劇性推近」一階，紅色暗角越來越強；
/// 2. 影片中段 BOOM：閃白、狂震、explode_video 火球煙霧、衝擊波、火花與 KABOOM! 字卡；
/// 3. 殘局：焦黑調色＋臉上煤灰，墨鏡（Sunglasses.gif）從天而降戴到眼睛上；
///    minecraft-explosion 檔內後兩聲爆炸會再帶出兩次餘震。
nonisolated struct ExplosionTimeline {
    /// dun-dun-dun 檔內三下重音的位置（實測振幅：0.1s / 0.5s / 1.0s）。
    static let dunHitsInSound = [0.1, 0.5, 1.0]
    /// dun-dun-dun 在 BOOM 前多久開始：最後一下重音後 0.5 秒爆炸。
    static let dunLeadIn = 1.5
    /// minecraft-explosion 檔內第二、三聲爆炸（實測 4.0s / 7.2s）。
    static let aftershocksInSound = [3.95, 7.2]
    /// 衝擊波、火花、字卡持續的秒數。
    static let blastLength = 1.5
    static let sunglassesDelay = 1.3
    static let sunglassesDropLength = 0.45

    let duration: Double
    let boomTime: Double

    init(duration: Double) {
        let duration = duration.isFinite && duration > 0 ? duration : 0
        self.duration = duration
        // 影片中段爆炸；至少留 1.5 秒倒數、爆炸後至少 1.2 秒殘局。太短的影片就直接放在一半。
        boomTime = duration >= 2.7 ? min(max(duration * 0.5, 1.5), duration - 1.2) : duration * 0.5
    }

    var dunStart: Double { max(0, boomTime - Self.dunLeadIn) }
    var dunHits: [Double] { Self.dunHitsInSound.map { dunStart + $0 }.filter { $0 < boomTime } }
    var sunglassesTime: Double { boomTime + Self.sunglassesDelay }
    var aftershocks: [Double] { Self.aftershocksInSound.map { boomTime + $0 } }

    /// 引信期間的推近倍率：緩慢推進＋每下重音快速推近一階；BOOM 瞬間彈回 1。
    func fuseZoom(at time: Double) -> CGFloat {
        guard time >= 0, time < boomTime else { return 1 }
        var zoom = 1 + 0.04 * CGFloat(min(time / max(boomTime, 0.1), 1))
        for hit in dunHits where time >= hit {
            let k = CGFloat(min((time - hit) / 0.08, 1))
            zoom += 0.14 * (1 - pow(1 - k, 3))
        }
        return zoom
    }

    /// 引信期間紅色暗角的強度（越接近爆炸越強，每下重音閃一下）。
    func fuseRedAlpha(at time: Double) -> CGFloat {
        guard time >= 0, time < boomTime, boomTime > 0 else { return 0 }
        let progress = CGFloat(time / boomTime)
        var alpha = 0.3 * progress * progress
        for hit in dunHits where time >= hit {
            alpha = max(alpha, 0.2 + 0.35 * CGFloat(exp(-(time - hit) * 6)))
        }
        return min(alpha, 0.6)
    }

    /// 閃白：BOOM 瞬間全白後快速衰減。
    func flashAlpha(at time: Double) -> CGFloat {
        guard time >= boomTime else { return 0 }
        return CGFloat(exp(-(time - boomTime) * 6))
    }

    /// 晃動量（0...約 1.2）：BOOM 強烈衰減＋兩次餘震＋殘局的輕微餘波。
    func shakeAmount(at time: Double) -> CGFloat {
        guard time >= boomTime else {
            // 引信最後一下重音後畫面開始顫抖。
            guard let last = dunHits.last, time >= last else { return 0 }
            return 0.12 * CGFloat(min((time - last) / max(boomTime - last, 0.1), 1))
        }
        var amount = 1.2 * exp(-(time - boomTime) * 3.2)
        for shock in aftershocks where time >= shock {
            amount = max(amount, 0.55 * exp(-(time - shock) * 5))
        }
        return CGFloat(max(amount, 0.05))
    }

    /// 0...1：BOOM 後焦黑調色與煤灰的程度。
    func scorch(at time: Double) -> CGFloat {
        let t = CGFloat(min(max((time - boomTime - 0.1) / 0.8, 0), 1))
        return t * t * (3 - 2 * t)
    }

    /// 墨鏡掉落進度（0 = 畫面上方外、1 = 戴在眼睛上，帶回彈）；尚未出現時為 nil。
    func sunglassesDrop(at time: Double) -> CGFloat? {
        guard time >= sunglassesTime else { return nil }
        let p = min((time - sunglassesTime) / Self.sunglassesDropLength, 1)
        return CGFloat(1 + 2.4 * pow(p - 1, 3) + 1.4 * pow(p - 1, 2))
    }
}

// MARK: - 晃動

nonisolated enum ExplosionShake {
    private static let maxTranslation: CGFloat = 0.06
    private static let maxRotation: CGFloat = 5 * .pi / 180

    /// 回傳 Core Image（y 向上）用的晃動轉換，並自動放大避免露出黑邊。
    static func transform(amount: CGFloat, time: Double, extent: CGRect) -> CGAffineTransform {
        guard amount > 0.001 else { return .identity }
        let dx = jitter(time, 53, 31, 0.0) * maxTranslation * amount
        let dy = jitter(time, 47, 27, 1.9) * maxTranslation * amount
        let rotation = jitter(time, 41, 23, 3.3) * maxRotation * amount
        let aspect = max(extent.width, extent.height) / max(min(extent.width, extent.height), 1)
        let angle = abs(rotation)
        let scale = max(cos(angle) + aspect * sin(angle) + 2 * max(abs(dx), abs(dy)), 1)
        let center = CGPoint(x: extent.midX, y: extent.midY)
        return CGAffineTransform(translationX: -center.x, y: -center.y)
            .concatenating(CGAffineTransform(scaleX: scale, y: scale))
            .concatenating(CGAffineTransform(rotationAngle: rotation))
            .concatenating(CGAffineTransform(translationX: center.x + dx * extent.width, y: center.y + dy * extent.height))
    }

    private static func jitter(_ time: Double, _ fast: Double, _ slow: Double, _ phase: Double) -> CGFloat {
        CGFloat(sin(time * fast + phase) * 0.6 + sin(time * slow + phase * 2.3) * 0.4)
    }
}

// MARK: - 爆炸素材

/// explode_video.mp4（黑底煙霧，3840×2160、6.3 秒）預先解成 12fps、長邊 512px 的影格（約 45MB），
/// 預覽與匯出共用同一份，第一次使用時才載入。
nonisolated final class ExplosionFootage: @unchecked Sendable {
    static let framesPerSecond = 12.0
    private static let maxDimension: CGFloat = 512

    private let frames: [CGImage]
    let duration: Double

    private init(frames: [CGImage]) {
        self.frames = frames
        self.duration = Double(frames.count) / Self.framesPerSecond
    }

    /// 爆炸後經過 local 秒的影格；播完回傳 nil。
    func frame(at local: Double) -> CGImage? {
        guard local >= 0, local.isFinite else { return nil }
        let index = Int(local * Self.framesPerSecond)
        return index < frames.count ? frames[index] : nil
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var task: Task<ExplosionFootage?, Never>?

    static func shared() async -> ExplosionFootage? {
        let task = lock.withLock { () -> Task<ExplosionFootage?, Never> in
            if let task { return task }
            let created = Task<ExplosionFootage?, Never>(priority: .userInitiated) { await load() }
            self.task = created
            return created
        }
        return await task.value
    }

    @concurrent
    private static func load() async -> ExplosionFootage? {
        guard let url = Bundle.main.url(forResource: "explode_video", withExtension: "mp4") else { return nil }
        let asset = AVURLAsset(url: url)
        guard let duration = try? await asset.load(.duration).seconds, duration.isFinite, duration > 0 else { return nil }
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: maxDimension, height: maxDimension)
        let tolerance = CMTime(seconds: 0.5 / framesPerSecond, preferredTimescale: 600)
        generator.requestedTimeToleranceBefore = tolerance
        generator.requestedTimeToleranceAfter = tolerance

        let count = Int(duration * framesPerSecond)
        let times = (0..<count).map { CMTime(seconds: Double($0) / framesPerSecond, preferredTimescale: 600) }
        var frames = [CGImage?](repeating: nil, count: count)
        for await result in generator.images(for: times) {
            let index = min(max(Int((result.requestedTime.seconds * framesPerSecond).rounded()), 0), count - 1)
            frames[index] = try? result.image
        }
        // 少數解不出來的影格沿用前一格。
        var filled: [CGImage] = []
        for frame in frames {
            if let frame { filled.append(frame) } else if let last = filled.last { filled.append(last) }
        }
        return filled.isEmpty ? nil : ExplosionFootage(frames: filled)
    }
}

/// Sunglasses.gif 是白底不透明的像素墨鏡：從邊緣 flood-fill 把外圍白色去背、保留鏡片裡的白色反光像素，
/// 並裁到墨鏡範圍（影像中心＝墨鏡中心）。
nonisolated enum PixelSunglasses {
    static let image: CGImage? = makeImage()

    private static func makeImage() -> CGImage? {
        guard let url = Bundle.main.url(forResource: "Sunglasses", withExtension: "gif"),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let frame = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            return nil
        }
        let width = frame.width, height = frame.height
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ), let data = context.data else {
            return nil
        }
        context.draw(frame, in: CGRect(x: 0, y: 0, width: width, height: height))
        let pixels = data.bindMemory(to: UInt8.self, capacity: width * height * 4)

        func isLight(_ index: Int) -> Bool {
            pixels[index * 4] > 128 && pixels[index * 4 + 1] > 128 && pixels[index * 4 + 2] > 128
        }
        // 從四邊開始 flood-fill：與外圍相連的亮色像素設為透明。
        var visited = [Bool](repeating: false, count: width * height)
        var stack: [Int] = []
        for x in 0..<width { stack.append(x); stack.append((height - 1) * width + x) }
        for y in 0..<height { stack.append(y * width); stack.append(y * width + width - 1) }
        while let index = stack.popLast() {
            guard !visited[index], isLight(index) else { continue }
            visited[index] = true
            for channel in 0..<4 { pixels[index * 4 + channel] = 0 }
            let x = index % width, y = index / width
            if x > 0 { stack.append(index - 1) }
            if x < width - 1 { stack.append(index + 1) }
            if y > 0 { stack.append(index - width) }
            if y < height - 1 { stack.append(index + width) }
        }
        // 裁到不透明像素的範圍。
        var minX = width, maxX = -1, minY = height, maxY = -1
        for y in 0..<height {
            for x in 0..<width where pixels[(y * width + x) * 4 + 3] > 0 {
                minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
            }
        }
        guard maxX >= minX, maxY >= minY, let keyed = context.makeImage() else { return nil }
        return keyed.cropping(to: CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1))
    }
}

// MARK: - 爆炸瞬間的漫畫疊層（衝擊波、火花、KABOOM!）

nonisolated enum ExplosionBlastRenderer {
    private static let sparkCount = 30
    private static let burstSpikes = 16

    /// context 為左上原點；local = BOOM 後經過秒數；focus = 爆炸中心（畫布座標）。
    static func draw(in context: CGContext, canvas: CGRect, local: Double, focus: CGPoint, unit: CGFloat) {
        guard local >= 0, local < ExplosionTimeline.blastLength, canvas.width > 1 else { return }
        context.saveGState()
        defer { context.restoreGState() }
        context.clip(to: canvas)
        let diagonal = hypot(canvas.width, canvas.height)

        // 1. 衝擊波：快速擴張的白橘色圓環。
        if local < 0.6 {
            let progress = CGFloat(local / 0.6)
            let radius = diagonal * 0.75 * (1 - pow(1 - progress, 2))
            context.setStrokeColor(CGColor(srgbRed: 1, green: 0.85, blue: 0.55, alpha: 0.85 * (1 - progress)))
            context.setLineWidth(max(2, unit * 0.5 * (1 - progress)))
            context.strokeEllipse(in: CGRect(x: focus.x - radius, y: focus.y - radius, width: radius * 2, height: radius * 2))
        }

        // 2. 火花碎片：固定種子的方向與速度，帶重力下墜。
        if local < 1.2 {
            let fade = CGFloat(1 - local / 1.2)
            context.setLineCap(.round)
            for index in 0..<sparkCount {
                let angle = EyeLightningRenderer.noise(index &+ 7_000, 0) * 2 * .pi
                let speed = (0.35 + EyeLightningRenderer.noise(index &+ 7_000, 1) * 0.65) * Double(diagonal) * 0.9
                let t = local
                func position(_ t: Double) -> CGPoint {
                    // 初速快、迅速減速（空氣阻力），再加上重力下墜。
                    let travel = speed * (1 - exp(-t * 3))
                    return CGPoint(
                        x: focus.x + CGFloat(cos(angle) * travel),
                        y: focus.y + CGFloat(sin(angle) * travel + 0.5 * Double(diagonal) * 0.6 * t * t)
                    )
                }
                let head = position(t)
                let tail = position(max(0, t - 0.06))
                let warm = EyeLightningRenderer.noise(index &+ 7_000, 2)
                context.setStrokeColor(CGColor(srgbRed: 1, green: 0.55 + 0.4 * warm, blue: 0.15, alpha: fade))
                context.setLineWidth(max(1.5, unit * CGFloat(0.12 + 0.12 * warm)))
                context.move(to: tail)
                context.addLine(to: head)
                context.strokePath()
            }
        }

        // 3. 漫畫爆炸星＋KABOOM! 字卡：彈出、停留、最後 0.3 秒縮小淡出。
        let pop = min(local / 0.22, 1)
        var scale = CGFloat(1 + 2.4 * pow(pop - 1, 3) + 1.4 * pow(pop - 1, 2))
        let outro = max(0, local - (ExplosionTimeline.blastLength - 0.3)) / 0.3
        scale *= CGFloat(1 - outro * 0.4)
        let alpha = CGFloat(1 - outro)
        guard scale > 0.01, alpha > 0.01 else { return }

        let burstRadius = min(canvas.width, canvas.height) * 0.36 * scale
        // 爆炸星放在爆炸中心上方，仍保持在畫面內。
        let center = CGPoint(
            x: min(max(focus.x, canvas.minX + burstRadius * 1.05), canvas.maxX - burstRadius * 1.05),
            y: min(max(focus.y - unit * 2.2, canvas.minY + burstRadius * 0.9), canvas.maxY - burstRadius)
        )
        context.setAlpha(alpha)
        drawBurst(in: context, center: center, radius: burstRadius, fill: CGColor(srgbRed: 1, green: 0.46, blue: 0.16, alpha: 1), stroke: unit * 0.18)
        drawBurst(in: context, center: center, radius: burstRadius * 0.72, fill: CGColor(srgbRed: 0.96, green: 0.83, blue: 0.18, alpha: 1), stroke: 0)
        drawText("KABOOM!", in: context, center: center, width: burstRadius * 1.5, stroke: unit * 0.2)
    }

    private static func drawBurst(in context: CGContext, center: CGPoint, radius: CGFloat, fill: CGColor, stroke: CGFloat) {
        let path = CGMutablePath()
        for index in 0..<(burstSpikes * 2) {
            let angle = CGFloat(index) / CGFloat(burstSpikes * 2) * 2 * .pi - .pi / 2
            let jag = 0.85 + 0.15 * CGFloat(EyeLightningRenderer.noise(index &+ 7_500, 0))
            let r = index.isMultiple(of: 2) ? radius * jag : radius * 0.62
            let point = CGPoint(x: center.x + cos(angle) * r, y: center.y + sin(angle) * r * 0.78)
            index == 0 ? path.move(to: point) : path.addLine(to: point)
        }
        path.closeSubpath()
        context.addPath(path)
        context.setFillColor(fill)
        if stroke > 0 {
            context.setStrokeColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1))
            context.setLineWidth(stroke)
            context.setLineJoin(.miter)
            context.drawPath(using: .fillStroke)
        } else {
            context.fillPath()
        }
    }

    private static func drawText(_ text: String, in context: CGContext, center: CGPoint, width: CGFloat, stroke: CGFloat) {
        // 先以 100pt 量出寬度，再縮放到目標寬度。
        let probe = UIFont.systemFont(ofSize: 100, weight: .black, width: .compressed)
        let probeWidth = CTLineGetTypographicBounds(CTLineCreateWithAttributedString(attributed(text, font: probe, fill: true)), nil, nil, nil)
        let fontSize = max(8, 100 * width / CGFloat(max(probeWidth, 1)))
        let font = UIFont.systemFont(ofSize: fontSize, weight: .black, width: .compressed)

        context.saveGState()
        context.translateBy(x: center.x, y: center.y)
        context.rotate(by: -8 * .pi / 180)
        // CoreText 需要 y 向上：在左上原點的 context 內局部翻轉。
        context.scaleBy(x: 1, y: -1)
        for fill in [false, true] {
            let line = CTLineCreateWithAttributedString(attributed(text, font: font, fill: fill, stroke: stroke))
            let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
            context.textPosition = CGPoint(x: -bounds.midX, y: -bounds.midY)
            CTLineDraw(line, context)
        }
        context.restoreGState()
    }

    private static func attributed(_ text: String, font: UIFont, fill: Bool, stroke: CGFloat = 0) -> NSAttributedString {
        // 先畫粗黑描邊，再疊上黃色字面。
        var attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font as CTFont,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): fill
                ? CGColor(srgbRed: 1, green: 0.97, blue: 0.9, alpha: 1)
                : CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1)
        ]
        if !fill {
            attributes[NSAttributedString.Key(kCTStrokeWidthAttributeName as String)] = stroke / max(font.pointSize, 1) * 100
            attributes[NSAttributedString.Key(kCTStrokeColorAttributeName as String)] = CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1)
        }
        return NSAttributedString(string: text, attributes: attributes)
    }
}

// MARK: - 匯出／預覽逐幀處理

/// AVVideoComposition 的 Core Image handler 逐幀呼叫（預覽與匯出共用同一個類別）。
nonisolated final class ExplosionFrameProcessor: @unchecked Sendable {
    private let schedule: ExplosionTimeline
    private let footage: ExplosionFootage?
    /// 漫畫疊層的解析度倍率：預覽用 0.5 省電，匯出用 1。
    private let overlayScale: CGFloat
    private let lock = NSLock()
    private var faceTimeline: FaceTrackTimeline?
    /// 臉暫時消失時沿用最後一次的雙眼，墨鏡與煤灰不會突然不見。
    private var lastEyes: EyePositions?

    init(duration: Double, footage: ExplosionFootage?, faceTimeline: FaceTrackTimeline?, overlayScale: CGFloat = 1) {
        self.schedule = ExplosionTimeline(duration: duration)
        self.footage = footage
        self.faceTimeline = faceTimeline
        self.overlayScale = min(max(overlayScale, 0.25), 1)
    }

    func setTimeline(_ timeline: FaceTrackTimeline?) {
        lock.withLock { faceTimeline = timeline }
    }

    func process(_ source: CIImage, time: Double) -> CIImage {
        let extent = source.extent
        guard extent.width > 0, extent.height > 0, extent.width.isFinite, extent.height.isFinite else {
            return source
        }

        let eyes: EyePositions? = lock.withLock {
            if let frame = faceTimeline?.frame(at: time) { lastEyes = frame.eyes }
            return lastEyes
        }
        // 臉部幾何（Core Image 座標，y 向上）；沒有臉時以畫面中上方為爆炸中心。
        let face = eyes.map { FaceFeatureFrame(eyes: $0, features: .typical, size: extent.size) }
        let focus = face.map { CGPoint(x: extent.minX + $0.noseTip.x, y: extent.minY + $0.noseTip.y) }
            ?? CGPoint(x: extent.midX, y: extent.minY + extent.height * 0.6)
        let unit = face?.eyeDistance ?? min(extent.width, extent.height) * 0.18

        var output: CIImage
        if time < schedule.boomTime {
            output = fuse(source, extent: extent, focus: focus, time: time)
        } else {
            output = aftermath(source, extent: extent, face: face, focus: focus, unit: unit, time: time)
        }

        // 整體晃動（含墨鏡與字卡），再蓋上閃白。
        let shake = ExplosionShake.transform(amount: schedule.shakeAmount(at: time), time: time, extent: extent)
        if !shake.isIdentity {
            output = output.clampedToExtent().transformed(by: shake).cropped(to: extent)
        }
        let flash = schedule.flashAlpha(at: time)
        if flash > 0.005 {
            output = CIImage(color: CIColor(red: 1, green: 0.97, blue: 0.9, alpha: flash))
                .cropped(to: extent)
                .composited(over: output)
        }
        return output.cropped(to: extent)
    }

    // MARK: 引信

    private func fuse(_ source: CIImage, extent: CGRect, focus: CGPoint, time: Double) -> CIImage {
        let zoom = schedule.fuseZoom(at: time)
        // 以臉為中心放大：中心點在畫面內時，放大 ≥ 1 一定蓋滿畫面，不會露出黑邊。
        let center = CGPoint(
            x: min(max(focus.x, extent.minX), extent.maxX),
            y: min(max(focus.y, extent.minY), extent.maxY)
        )
        var output = source
            .clampedToExtent()
            .transformed(by: CGAffineTransform(translationX: -center.x, y: -center.y)
                .concatenating(CGAffineTransform(scaleX: zoom, y: zoom))
                .concatenating(CGAffineTransform(translationX: center.x, y: center.y)))
            .cropped(to: extent)

        let red = schedule.fuseRedAlpha(at: time)
        if red > 0.005 {
            let diagonal = hypot(extent.width, extent.height)
            let gradient = CIFilter.radialGradient()
            gradient.center = CGPoint(x: extent.midX, y: extent.midY)
            gradient.radius0 = Float(diagonal * 0.22)
            gradient.radius1 = Float(diagonal * 0.6)
            gradient.color0 = CIColor(red: 0.9, green: 0.1, blue: 0.05, alpha: 0)
            gradient.color1 = CIColor(red: 0.9, green: 0.1, blue: 0.05, alpha: red)
            if let vignette = gradient.outputImage?.cropped(to: extent) {
                output = vignette.composited(over: output)
            }
        }
        return output
    }

    // MARK: 爆炸與殘局

    private func aftermath(_ source: CIImage, extent: CGRect, face: FaceFeatureFrame?, focus: CGPoint, unit: CGFloat, time: Double) -> CIImage {
        let local = time - schedule.boomTime
        var output = source

        // 1. 焦黑調色。
        let scorch = schedule.scorch(at: time)
        if scorch > 0.001 {
            let scorched = StyleColorGrade.scorched.apply(to: source)
            let dissolve = CIFilter.dissolveTransition()
            dissolve.inputImage = source
            dissolve.targetImage = scorched
            dissolve.time = Float(scorch)
            output = dissolve.outputImage?.cropped(to: extent) ?? scorched
        }

        // 2. 臉上的煤灰（固定位置的深褐色斑塊，跟著臉移動）。
        if scorch > 0.001, let face {
            output = soot(over: output, face: face, extent: extent, amount: scorch)
        }

        // 3. 火球煙霧：黑底素材以「濾色」合成，黑色自然透明；前段染成火橘色、之後轉為灰煙並淡出。
        if let footage, let frame = footage.frame(at: local) {
            output = blendFootage(CIImage(cgImage: frame), over: output, extent: extent, focus: focus, local: local, footageDuration: footage.duration)
        }

        // 4. 墨鏡從天而降。
        if let face, let drop = schedule.sunglassesDrop(at: time) {
            output = sunglasses(over: output, face: face, extent: extent, drop: drop)
        }

        // 5. 衝擊波、火花與 KABOOM! 字卡（CG 繪製，只在爆炸後 1.5 秒內產生）。
        if local < ExplosionTimeline.blastLength {
            let scale = overlayScale
            let size = CGSize(width: extent.width * scale, height: extent.height * scale)
            // 畫布座標為左上原點：y 要翻轉。
            let canvasFocus = CGPoint(x: (focus.x - extent.minX) * scale, y: (extent.maxY - focus.y) * scale)
            if let overlay = OverlayImageRenderer.makeImage(size: size, draw: { context, canvas in
                ExplosionBlastRenderer.draw(in: context, canvas: canvas, local: local, focus: canvasFocus, unit: unit * scale)
            }) {
                output = CIImage(cgImage: overlay)
                    .transformed(by: CGAffineTransform(scaleX: 1 / scale, y: 1 / scale)
                        .concatenating(CGAffineTransform(translationX: extent.minX, y: extent.minY)))
                    .composited(over: output)
            }
        }
        return output
    }

    private func blendFootage(_ smoke: CIImage, over image: CIImage, extent: CGRect, focus: CGPoint, local: Double, footageDuration: Double) -> CIImage {
        let smokeExtent = smoke.extent
        guard smokeExtent.width > 0, smokeExtent.height > 0 else { return image }
        // 從臉的位置迅速膨脹到蓋滿畫面。
        let grow = 0.55 + 0.75 * (1 - CGFloat(exp(-local * 4)))
        let targetWidth = max(extent.width, extent.height) * 1.35 * grow
        let scale = targetWidth / smokeExtent.width
        let fire = CGFloat(exp(-local * 1.6))
        let fade = CGFloat(min(1, max(0, (footageDuration - local) / 1.0)))
        let tinted = smoke.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: (1 + 1.3 * fire) * fade, y: 0, z: 0, w: 0),
            "inputGVector": CIVector(x: 0, y: (1 + 0.35 * fire) * fade, z: 0, w: 0),
            "inputBVector": CIVector(x: 0, y: 0, z: (1 - 0.55 * fire) * fade, w: 0),
            "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1)
        ])
        let placed = tinted.transformed(by: CGAffineTransform(translationX: -smokeExtent.midX, y: -smokeExtent.midY)
            .concatenating(CGAffineTransform(scaleX: scale, y: scale))
            .concatenating(CGAffineTransform(translationX: focus.x, y: focus.y + extent.height * 0.05)))
        let screen = CIFilter.screenBlendMode()
        screen.inputImage = placed.cropped(to: extent)
        screen.backgroundImage = image
        return screen.outputImage?.cropped(to: extent) ?? image
    }

    /// 煤灰斑點的位置（雙眼局部座標：x 沿雙眼、y 沿臉的下方，單位＝眼距）與大小。
    private static let sootSpots: [(x: CGFloat, y: CGFloat, radius: CGFloat, alpha: CGFloat)] = [
        (-0.75, 0.75, 0.42, 0.55), (0.8, 0.6, 0.36, 0.5), (0.1, -0.55, 0.5, 0.45),
        (-0.35, 1.45, 0.3, 0.4), (0.55, 1.3, 0.26, 0.45), (-0.95, -0.2, 0.3, 0.35)
    ]

    private func soot(over image: CIImage, face: FaceFeatureFrame, extent: CGRect, amount: CGFloat) -> CIImage {
        var output = image
        for spot in Self.sootSpots {
            let center = CGPoint(
                x: extent.minX + face.eyeMid.x + (face.axis.dx * spot.x + face.down.dx * spot.y) * face.eyeDistance,
                y: extent.minY + face.eyeMid.y + (face.axis.dy * spot.x + face.down.dy * spot.y) * face.eyeDistance
            )
            let gradient = CIFilter.radialGradient()
            gradient.center = center
            gradient.radius0 = Float(spot.radius * face.eyeDistance * 0.2)
            gradient.radius1 = Float(spot.radius * face.eyeDistance)
            gradient.color0 = CIColor(red: 0.07, green: 0.05, blue: 0.03, alpha: spot.alpha * amount)
            gradient.color1 = CIColor(red: 0.07, green: 0.05, blue: 0.03, alpha: 0)
            if let blot = gradient.outputImage?.cropped(to: extent) {
                output = blot.composited(over: output)
            }
        }
        return output
    }

    private func sunglasses(over image: CIImage, face: FaceFeatureFrame, extent: CGRect, drop: CGFloat) -> CIImage {
        guard let glasses = PixelSunglasses.image else { return image }
        let glassesImage = CIImage(cgImage: glasses).samplingNearest()
        let size = glassesImage.extent.size
        // 墨鏡寬 ≈ 2.4 個眼距；鏡片中心比整張圖中心略低一點。
        let scale = face.eyeDistance * 2.4 / max(size.width, 1)
        let target = CGPoint(x: extent.minX + face.eyeMid.x, y: extent.minY + face.eyeMid.y + size.height * scale * 0.1)
        let start = CGPoint(x: target.x, y: extent.maxY + size.height * scale)
        let position = CGPoint(x: target.x, y: start.y + (target.y - start.y) * drop)
        let placed = glassesImage
            .transformed(by: CGAffineTransform(translationX: -size.width / 2, y: -size.height / 2)
                .concatenating(CGAffineTransform(scaleX: scale, y: scale))
                .concatenating(CGAffineTransform(rotationAngle: face.roll))
                .concatenating(CGAffineTransform(translationX: position.x, y: position.y)))
        return placed.composited(over: image).cropped(to: extent)
    }
}

// MARK: - 音效

enum ExplosionSounds {
    static var dunDunDunURL: URL? {
        BundledSound.url(matching: ["dun-dun-dun", "dun"])
    }

    static var shortExplosionURL: URL? {
        BundledSound.url(matching: ["short-explotion", "short-explosion"])
    }

    static var minecraftExplosionURL: URL? {
        BundledSound.url(matching: ["minecraft-explosion", "minecraft"])
    }
}
