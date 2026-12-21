import CoreGraphics
import CoreImage
import CoreText
import Foundation
import UIKit

// MARK: - POV 文字條繪製（預覽與匯出共用）

/// 「huss huss huss」的 POV 白底黑字文字框。
/// 版面完全以影片畫面（canvas）的相對尺寸計算，所以回放預覽與匯出燒錄的位置、比例一致。
nonisolated enum HussPOVCaptionRenderer {
    static let caption = "While they are out partying btw"

    /// 文字框中心距離畫面頂部的比例（經典 POV 字幕位置，約落在 20%～28% 之間）。
    private static let centerYRatio: CGFloat = 0.24
    /// 文字框最寬可佔畫面寬度的比例，確保不超出左右邊緣。
    private static let maxBoxWidthRatio: CGFloat = 0.88
    /// 字級以畫面短邊為基準：優先用最大字級排成一行，排不下就逐步縮小，仍排不下才換行。
    private static let maxFontRatio: CGFloat = 0.060
    private static let minFontRatio: CGFloat = 0.040
    private static let horizontalPaddingRatio: CGFloat = 0.55
    private static let verticalPaddingRatio: CGFloat = 0.38
    private static let cornerRadiusRatio: CGFloat = 0.30

    private static let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

    private struct Layout {
        let font: CTFont
        let lines: [CTLine]
        let lineWidths: [CGFloat]
        let ascent: CGFloat
        let lineHeight: CGFloat
        let boxRect: CGRect
        let verticalPadding: CGFloat
    }

    /// 在 canvas（影片畫面所在的矩形）內繪製。context 必須是左上為原點（UIKit 慣例）。
    static func draw(in context: CGContext, canvas: CGRect) {
        guard canvas.width > 1, canvas.height > 1, let layout = layout(for: canvas) else { return }

        context.saveGState()
        defer { context.restoreGState() }
        context.clip(to: canvas)

        // 純白實色底＋微圓角
        let cornerRadius = CTFontGetSize(layout.font) * cornerRadiusRatio
        context.addPath(CGPath(
            roundedRect: layout.boxRect,
            cornerWidth: cornerRadius,
            cornerHeight: cornerRadius,
            transform: nil
        ))
        context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        context.fillPath()

        // 逐行置中繪製黑字。CoreText 以 y 向上繪製，因此每行局部翻轉。
        for (index, line) in layout.lines.enumerated() {
            let baselineY = layout.boxRect.minY + layout.verticalPadding
                + CGFloat(index) * layout.lineHeight + layout.ascent
            let x = layout.boxRect.midX - layout.lineWidths[index] / 2

            context.saveGState()
            context.translateBy(x: x, y: baselineY)
            context.scaleBy(x: 1, y: -1)
            context.textMatrix = .identity
            context.textPosition = .zero
            CTLineDraw(line, context)
            context.restoreGState()
        }
    }

    /// 匯出用：產生與影格同尺寸的透明疊圖。
    static func makeOverlayImage(size: CGSize) -> CGImage? {
        let width = Int(size.width.rounded())
        let height = Int(size.height.rounded())
        guard width > 0, height > 0,
              let context = CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else {
            return nil
        }
        // CGBitmapContext 原點在左下，翻轉成左上以共用 draw(in:canvas:)。
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        draw(in: context, canvas: CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height)))
        return context.makeImage()
    }

    // MARK: 版面計算

    private static func layout(for canvas: CGRect) -> Layout? {
        let base = min(canvas.width, canvas.height)
        let maxBoxWidth = canvas.width * maxBoxWidthRatio
        let maxFontSize = base * maxFontRatio
        let minFontSize = base * minFontRatio

        // 1. 由大到小嘗試，找到能排成單行的字級。
        var fontSize = maxFontSize
        while fontSize >= minFontSize {
            let lines = wrappedLines(fontSize: fontSize, maxTextWidth: maxBoxWidth - 2 * fontSize * horizontalPaddingRatio)
            if lines.count == 1 {
                return makeLayout(fontSize: fontSize, lines: lines, canvas: canvas)
            }
            fontSize -= max(base * 0.002, 0.5)
        }

        // 2. 單行放不下：用最大字級自動換行。
        let wrapped = wrappedLines(fontSize: maxFontSize, maxTextWidth: maxBoxWidth - 2 * maxFontSize * horizontalPaddingRatio)
        guard !wrapped.isEmpty else { return nil }
        return makeLayout(fontSize: maxFontSize, lines: wrapped, canvas: canvas)
    }

    private static func makeFont(size: CGFloat) -> CTFont {
        UIFont.systemFont(ofSize: size, weight: .bold) as CTFont
    }

    /// 以 CTTypesetter 依最大寬度斷行（以單字為單位）。
    private static func wrappedLines(fontSize: CGFloat, maxTextWidth: CGFloat) -> [CTLine] {
        guard fontSize > 0, maxTextWidth > 0 else { return [] }
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): makeFont(size: fontSize),
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1)
        ]
        let attributed = NSAttributedString(string: caption, attributes: attributes)
        let typesetter = CTTypesetterCreateWithAttributedString(attributed)
        let length = attributed.length

        var lines: [CTLine] = []
        var start = 0
        while start < length {
            var count = CTTypesetterSuggestLineBreak(typesetter, start, Double(maxTextWidth))
            if count <= 0 { count = length - start }
            // 行尾空白在 makeLayout 以 CTLineGetTrailingWhitespaceWidth 扣除，置中才準確。
            lines.append(CTTypesetterCreateLine(typesetter, CFRange(location: start, length: count)))
            start += count
        }
        return lines
    }

    private static func makeLayout(fontSize: CGFloat, lines: [CTLine], canvas: CGRect) -> Layout {
        let font = makeFont(size: fontSize)
        let ascent = CTFontGetAscent(font)
        let descent = CTFontGetDescent(font)
        let lineHeight = ascent + descent + fontSize * 0.08

        let lineWidths = lines.map { line in
            CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil) - CTLineGetTrailingWhitespaceWidth(line))
        }
        let horizontalPadding = fontSize * horizontalPaddingRatio
        let verticalPadding = fontSize * verticalPaddingRatio

        let boxWidth = min((lineWidths.max() ?? 0) + 2 * horizontalPadding, canvas.width * maxBoxWidthRatio)
        let boxHeight = CGFloat(lines.count) * lineHeight - fontSize * 0.08 + 2 * verticalPadding
        let boxRect = CGRect(
            x: canvas.midX - boxWidth / 2,
            y: canvas.minY + canvas.height * centerYRatio - boxHeight / 2,
            width: boxWidth,
            height: boxHeight
        ).integral

        return Layout(
            font: font,
            lines: lines,
            lineWidths: lineWidths,
            ascent: ascent,
            lineHeight: lineHeight,
            boxRect: boxRect,
            verticalPadding: verticalPadding
        )
    }
}

// MARK: - 回放預覽疊層

/// 疊在 AVPlayerLayer 上方的 POV 文字框，只畫在 videoRect 範圍內。
/// 文字框是靜態的，只有 videoRect 改變時才重繪。
final class HussPOVCaptionOverlayView: UIView {
    var videoRect: CGRect = .zero {
        didSet {
            if videoRect != oldValue { setNeedsDisplay() }
        }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = .clear
        isUserInteractionEnabled = false
        contentMode = .redraw
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext(), !videoRect.isEmpty else { return }
        HussPOVCaptionRenderer.draw(in: context, canvas: videoRect)
    }
}

// MARK: - 畫面晃動（預覽與匯出共用）

/// 某一時間點的晃動量。translation 以畫面寬高正規化、y 向下；rotation 為螢幕上順時針的弧度。
nonisolated struct HussShakeOffset {
    let translation: CGPoint
    let rotation: CGFloat
    let scale: CGFloat

    static let identity = HussShakeOffset(translation: .zero, rotation: 0, scale: 1)

    /// UIKit 座標（y 向下）、以畫面中心為原點的仿射轉換：先放大 → 旋轉 → 位移。
    func affineTransform(for size: CGSize) -> CGAffineTransform {
        CGAffineTransform(scaleX: scale, y: scale)
            .concatenating(CGAffineTransform(rotationAngle: rotation))
            .concatenating(CGAffineTransform(translationX: translation.x * size.width, y: translation.y * size.height))
    }
}

/// 晃動只由「影片時間」決定，所以回放預覽與匯出燒錄完全一致：
/// - 0.0s faaah 破題：一次強烈的衝擊晃動＋閃白後快速衰減。
/// - 從 phonk 第一拍起：每拍一次節奏晃動＋放大衝擊（重拍較強）。
/// - 全程帶一點手持感的微晃。
/// 每幀都會依晃動量自動放大畫面，旋轉與位移時不會露出黑邊。
nonisolated enum HussScreenShake {
    /// phonk 背景節奏在影片中的進場時間（匯出混音也用這個值）。
    static let phonkStart = 0.4
    /// phonk 音檔第一拍在檔內的位置（以 onset 自相關分析 huss-huss-huss-phonk.mp3 實測：0.36s）。
    private static let firstBeatInSong = 0.36
    /// 影片中第一拍的時間。
    static let beatStart = phonkStart + firstBeatInSong
    /// 每拍間隔：實測 430ms（約 139.5 BPM）。以前寫死 450ms，到影片結尾會偏掉約半拍。
    static let beatInterval = 0.43

    private static let maxTranslation: CGFloat = 0.04
    private static let maxRotation: CGFloat = 3.5 * .pi / 180
    private static let handheldAmount: CGFloat = 0.12
    /// 每拍放大衝擊的幅度。
    private static let punchAmount: CGFloat = 0.07

    /// 目前這一拍的衰減量（0...1）與是否為重拍；phonk 第一拍之前為 0。
    private static func beat(at time: Double) -> (envelope: CGFloat, isAccent: Bool, local: Double) {
        guard time >= beatStart else { return (0, false, 0) }
        let elapsed = time - beatStart
        let index = Int(floor(elapsed / beatInterval))
        let local = elapsed - Double(index) * beatInterval
        let isAccent = index.isMultiple(of: 2)
        return (CGFloat(exp(-local * 9)) * (isAccent ? 1 : 0.6), isAccent, local)
    }

    /// - Parameter aspectRatio: 畫面長邊 / 短邊，用來計算避免黑邊所需的放大倍率。
    static func offset(at time: Double, aspectRatio: CGFloat) -> HussShakeOffset {
        guard time.isFinite, time >= 0 else { return .identity }

        // 開場衝擊：指數衰減。
        let impact = CGFloat(exp(-time * 5))
        let beat = beat(at: time)
        let amount = max(impact, beat.envelope) + handheldAmount

        // 多個不同頻率的正弦相加，產生不規則但可重現的抖動。
        let dx = jitter(time, 47, 29, 0.0) * maxTranslation * amount
        let dy = jitter(time, 41, 23, 1.7) * maxTranslation * amount
        let rotation = jitter(time, 37, 19, 3.1) * maxRotation * amount

        // 覆蓋原畫面所需的最小放大倍率：旋轉後的外接需求 + 兩側位移。
        let aspect = max(aspectRatio, 1)
        let angle = abs(rotation)
        // 位移以各自邊長正規化，放大 2×位移量即可補滿該方向。
        let coverScale = cos(angle) + aspect * sin(angle) + 2 * max(abs(dx), abs(dy))
        // 每拍（與開場）一下快速的放大衝擊。
        let punch = 1 + punchAmount * max(impact, beat.envelope > 0 ? CGFloat(exp(-beat.local * 16)) * (beat.isAccent ? 1 : 0.6) : 0)

        return HussShakeOffset(translation: CGPoint(x: dx, y: dy), rotation: rotation, scale: max(coverScale, 1) * punch)
    }

    /// 閃白的不透明度：faaah 破題一次強閃，之後每個重拍輕閃一下。
    static func flashAlpha(at time: Double) -> CGFloat {
        guard time.isFinite, time >= 0 else { return 0 }
        let opening = 0.8 * exp(-time * 12)
        let beat = beat(at: time)
        let accent = beat.isAccent ? 0.16 * exp(-beat.local * 22) : 0
        return CGFloat(max(opening, accent))
    }

    /// 回傳約 -1...1 的抖動值。
    private static func jitter(_ time: Double, _ fast: Double, _ slow: Double, _ phase: Double) -> CGFloat {
        CGFloat((sin(time * fast + phase) * 0.6 + sin(time * slow + phase * 2.3) * 0.4))
    }
}

nonisolated extension HussPOVCaptionRenderer {
    /// 字卡從畫面上方掉下來（0.35 秒、帶回彈）的垂直位移，以畫面高度正規化、y 向下。
    static func dropOffset(at time: Double) -> CGFloat {
        guard time.isFinite else { return 0 }
        let progress = min(max(time / 0.35, 0), 1)
        let eased = 1 + 2.6 * pow(progress - 1, 3) + 1.6 * pow(progress - 1, 2)
        return CGFloat(-0.32 * (1 - eased))
    }
}

// MARK: - 匯出逐幀處理

/// AVVideoComposition 的 Core Image handler 逐幀呼叫：先依時間晃動影格，再疊上固定不動的 POV 文字框。
/// 文字框不隨時間變化，因此同尺寸影格共用同一張快取疊圖。
nonisolated final class HussHussHussFrameProcessor: @unchecked Sendable {
    private let lock = NSLock()
    private var cachedSize: CGSize?
    private var cachedOverlay: CIImage?

    func process(_ source: CIImage, time: Double) -> CIImage {
        let extent = source.extent
        guard extent.width > 0, extent.height > 0, extent.width.isFinite, extent.height.isFinite else {
            return source
        }

        let shaken = shake(source, extent: extent, time: time)

        lock.lock()
        if cachedSize != extent.size {
            cachedSize = extent.size
            cachedOverlay = HussPOVCaptionRenderer.makeOverlayImage(size: extent.size).map { CIImage(cgImage: $0) }
        }
        let overlay = cachedOverlay
        lock.unlock()

        guard let overlay else { return shaken }
        // Core Image y 向上：字卡往下掉的位移要反過來。
        let drop = -HussPOVCaptionRenderer.dropOffset(at: time) * extent.height
        var output = overlay
            .transformed(by: CGAffineTransform(translationX: extent.minX, y: extent.minY + drop))
            .composited(over: shaken)

        let flash = HussScreenShake.flashAlpha(at: time)
        if flash > 0.005 {
            output = CIImage(color: CIColor(red: 1, green: 1, blue: 1, alpha: flash))
                .cropped(to: extent)
                .composited(over: output)
        }
        return output.cropped(to: extent)
    }

    /// Core Image 座標 y 向上，因此垂直位移與旋轉方向要反過來，才會和預覽（UIKit y 向下）一致。
    private func shake(_ source: CIImage, extent: CGRect, time: Double) -> CIImage {
        let aspect = max(extent.width, extent.height) / min(extent.width, extent.height)
        let offset = HussScreenShake.offset(at: time, aspectRatio: aspect)
        let center = CGPoint(x: extent.midX, y: extent.midY)

        let transform = CGAffineTransform(translationX: -center.x, y: -center.y)
            .concatenating(CGAffineTransform(scaleX: offset.scale, y: offset.scale))
            .concatenating(CGAffineTransform(rotationAngle: -offset.rotation))
            .concatenating(CGAffineTransform(
                translationX: center.x + offset.translation.x * extent.width,
                y: center.y - offset.translation.y * extent.height
            ))
        return source
            .clampedToExtent()
            .transformed(by: transform)
            .cropped(to: extent)
    }
}

// MARK: - huss huss huss 音效

/// 在 bundle 內以檔名規則尋找音效。
enum HussHussHussSounds {
    static var faaahURL: URL? {
        BundledSound.url(matching: ["faaah", "faah"])
    }

    static var phonkURL: URL? {
        BundledSound.url(matching: ["huss-huss-huss-phonk", "huss-huss-huss", "huss"])
    }
}
