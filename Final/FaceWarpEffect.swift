import CoreGraphics
import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation

// MARK: - 臉部變形種類

/// 直接改變像素的臉部變形（局部座標偏移），不是疊貼圖。
nonisolated enum FaceWarpKind: Equatable {
    /// 尖下巴：下巴沿臉的下方拉成尖錐。
    case pointyChin
    /// 大嘴巴：嘴巴放大 300% 蓋住鼻子與下巴。
    case bigMouth
    /// 尖鼻子：鼻尖鼓起並沿鼻樑方向凸出。
    case pointyNose
}

// MARK: - Shader（Core Image Metal warp kernel，執行期編譯）

/// warp kernel 是「反向映射」：對輸出畫面的每個像素，回傳要從原圖哪個座標取樣。
/// 以 CIKernel.kernels(withMetalString:) 在執行期編譯，不需要額外的 Metal build settings；
/// 編譯失敗時退回內建的 CIBumpDistortion，不會 crash。
nonisolated enum FaceWarpKernels {
    private static let source = """
    #include <CoreImage/CoreImage.h>
    using namespace metal;

    extern "C" {
    namespace coreimage {

    // 尖錐拉伸：取樣點 = p − dir × len × 側向高斯 × 沿軸曲線。
    // 位移在「新尖端」（anchor + dir × len）達到最大：原本 anchor 的像素被搬到新尖端，
    // anchor 往內 back 的區域被拉長填滿中間；尖端往外 front 的背景被壓縮。
    // 只動到 anchor 附近，不會把眼睛、眼鏡往下拖。back ≥ 0.5 len 才不會摺疊。
    // 中線拉最長、兩側高斯衰減 → 尖錐。
    [[ stitchable ]] float2 faceSpikeWarp(float2 anchor, float2 dir, float len, float width, float back, float front, destination dest) {
        float2 p = dest.coord();
        float2 d = p - anchor;
        float along = dot(d, dir);
        float side = dot(d, float2(-dir.y, dir.x));
        // 越靠近尖端越窄，形成錐形。
        float taper = mix(1.0, 0.45, clamp(along / max(len, 1.0), 0.0, 1.0));
        float w = max(width * taper, 1.0);
        float lateral = exp(-(side * side) / (w * w));
        float profile = along < len
            ? smoothstep(-back, len, along)
            : 1.0 - smoothstep(len, len + front, along);
        return p - dir * (len * lateral * profile);
    }

    // 鼓起：中心放大 scale 倍、到 radius 平滑回到原圖。
    [[ stitchable ]] float2 faceBulgeWarp(float2 center, float radius, float scale, destination dest) {
        float2 p = dest.coord();
        float2 d = p - center;
        float r = length(d);
        if (r >= radius) { return p; }
        float t = smoothstep(0.0, 1.0, r / radius);
        return center + d * mix(1.0 / scale, 1.0, t);
    }

    }
    }
    """

    static let spike: CIWarpKernel? = kernel(named: "faceSpikeWarp")
    static let bulge: CIWarpKernel? = kernel(named: "faceBulgeWarp")

    private static let all: [CIKernel] = {
        do {
            return try CIKernel.kernels(withMetalString: source)
        } catch {
            print("Face warp kernel compile failed: \(error.localizedDescription)")
            return []
        }
    }()

    private static func kernel(named name: String) -> CIWarpKernel? {
        all.first { $0.name == name } as? CIWarpKernel
    }
}

// MARK: - 變形繪製（預覽與匯出共用）

nonisolated enum FaceWarpRenderer {
    /// 大嘴巴的最終放大倍率。
    static let mouthScale: CGFloat = 3.0

    /// 開場 0.0s（vine-boom）帶回彈地「啵」出來，之後微微呼吸。只由影片時間決定，預覽與匯出一致。
    static func amount(at time: Double) -> CGFloat {
        guard time > 0 else { return 0 }
        let pop = 1 - exp(-6 * time) * cos(12 * time)
        let breathe = 1 + 0.05 * sin(time * 5)
        return CGFloat(pop * breathe)
    }

    /// - Parameters:
    ///   - face: 已換算到 image 座標（左下原點，含 extent.origin）的臉部特徵點。
    static func apply(_ kind: FaceWarpKind, to image: CIImage, face: FaceFeatureFrame?, opacity: CGFloat, time: Double) -> CIImage {
        let extent = image.extent
        guard let face, opacity > 0.001, extent.width > 1, extent.height > 1 else { return image }
        let strength = amount(at: time) * min(max(opacity, 0), 1)
        guard strength > 0.001 else { return image }

        switch kind {
        case .pointyChin:
            // 往內只拉到嘴巴下緣（約 0.6 個眼距），嘴巴以上維持原樣。
            let length = face.eyeDistance * 1.2 * strength
            return spike(image, anchor: face.chin, direction: face.down, length: length, width: face.eyeDistance * 0.55, back: face.eyeDistance * 0.68)
        case .pointyNose:
            // 鼻樑 → 鼻尖方向，再往「臉的下方」偏一點，避免鼻子太短時方向抖動。
            let nose = CGVector(dx: face.noseTip.x - face.noseBridge.x, dy: face.noseTip.y - face.noseBridge.y)
            let noseLength = hypot(nose.dx, nose.dy)
            let along = noseLength > 1 ? CGVector(dx: nose.dx / noseLength, dy: nose.dy / noseLength) : face.down
            let mixed = CGVector(dx: along.dx * 0.6 + face.down.dx * 0.4, dy: along.dy * 0.6 + face.down.dy * 0.4)
            let mixedLength = max(hypot(mixed.dx, mixed.dy), 0.001)
            let direction = CGVector(dx: mixed.dx / mixedLength, dy: mixed.dy / mixedLength)
            let bulged = bulge(image, center: face.noseTip, radius: face.eyeDistance * 0.42, scale: 1 + 0.7 * strength)
            // 往內只拉到鼻樑中段，眼睛與眼鏡不受影響。
            let reach = max(hypot(face.noseTip.x - face.noseBridge.x, face.noseTip.y - face.noseBridge.y) * 0.75, face.eyeDistance * 0.3)
            return spike(bulged, anchor: face.noseTip, direction: direction, length: face.eyeDistance * 1.1 * strength, width: face.eyeDistance * 0.2, back: reach)
        case .bigMouth:
            return bigMouth(image, face: face, strength: strength)
        }
    }

    // MARK: 尖錐

    private static func spike(_ image: CIImage, anchor: CGPoint, direction: CGVector, length: CGFloat, width: CGFloat, back: CGFloat) -> CIImage {
        let extent = image.extent
        guard length > 0.5 else { return image }
        guard let kernel = FaceWarpKernels.spike else {
            // 保底：沿方向往外一點的位置鼓起。
            return bulge(image, center: CGPoint(x: anchor.x + direction.dx * length * 0.3, y: anchor.y + direction.dy * length * 0.3), radius: width * 2.2, scale: 1.6)
        }
        let padding = length * 1.2
        let output = kernel.apply(
            extent: extent,
            roiCallback: { _, rect in rect.insetBy(dx: -padding, dy: -padding) },
            image: image.clampedToExtent(),
            arguments: [
                CIVector(x: anchor.x, y: anchor.y),
                CIVector(x: direction.dx, y: direction.dy),
                length,
                width,
                // 小於 0.5 倍長度會摺疊。
                max(back, length * 0.55),
                length * 0.8
            ]
        )
        return output?.cropped(to: extent) ?? image
    }

    // MARK: 鼓起

    private static func bulge(_ image: CIImage, center: CGPoint, radius: CGFloat, scale: CGFloat) -> CIImage {
        let extent = image.extent
        guard radius > 1, scale > 1.001 else { return image }
        if let kernel = FaceWarpKernels.bulge {
            let output = kernel.apply(
                extent: extent,
                roiCallback: { _, rect in rect.insetBy(dx: -radius, dy: -radius) },
                image: image.clampedToExtent(),
                arguments: [CIVector(x: center.x, y: center.y), radius, scale]
            )
            return output?.cropped(to: extent) ?? image
        }
        let filter = CIFilter.bumpDistortion()
        filter.inputImage = image.clampedToExtent()
        filter.center = center
        filter.radius = Float(radius)
        filter.scale = Float(min(scale - 1, 1))
        return filter.outputImage?.cropped(to: extent) ?? image
    }

    // MARK: 大嘴巴

    /// 把嘴巴那塊放大 3 倍，用羽化的橢圓遮罩貼回原位，真的蓋住鼻子、下巴等其他地方。
    private static func bigMouth(_ image: CIImage, face: FaceFeatureFrame, strength: CGFloat) -> CIImage {
        let extent = image.extent
        let center = face.mouthCenter
        let scale = 1 + (mouthScale - 1) * strength
        guard scale > 1.01 else { return image }

        let enlarged = image
            .clampedToExtent()
            .transformed(by: CGAffineTransform(translationX: -center.x, y: -center.y)
                .concatenating(CGAffineTransform(scaleX: scale, y: scale))
                .concatenating(CGAffineTransform(translationX: center.x, y: center.y)))

        // 原本取嘴巴周圍「0.7 個嘴寬」的區域；橢圓（扁一點）並跟著臉的傾斜旋轉。
        let outerRadius = face.mouthWidth * 0.7 * scale
        let gradient = CIFilter.radialGradient()
        gradient.center = .zero
        gradient.radius0 = Float(outerRadius * 0.72)
        gradient.radius1 = Float(outerRadius)
        gradient.color0 = CIColor(red: 1, green: 1, blue: 1, alpha: 1)
        gradient.color1 = CIColor(red: 0, green: 0, blue: 0, alpha: 1)
        guard let mask = gradient.outputImage?
            .transformed(by: CGAffineTransform(scaleX: 1, y: 0.82)
                .concatenating(CGAffineTransform(rotationAngle: face.roll))
                .concatenating(CGAffineTransform(translationX: center.x, y: center.y)))
            .cropped(to: extent) else {
            return image
        }

        let blend = CIFilter.blendWithMask()
        blend.inputImage = enlarged.cropped(to: extent)
        blend.backgroundImage = image
        blend.maskImage = mask
        return blend.outputImage?.cropped(to: extent) ?? image
    }
}

// MARK: - 匯出／預覽逐幀處理

/// AVVideoComposition 的 Core Image handler 逐幀呼叫：查臉部時間軸 → 換算下巴／嘴巴／鼻子 → shader 變形。
/// 預覽（AVPlayerItem.videoComposition）與匯出共用同一個類別，所以預覽看到的就是匯出結果。
nonisolated final class FaceWarpFrameProcessor: @unchecked Sendable {
    private static let detectionInterval = 1.0 / 15
    private static let maxAnalysisDimension: CGFloat = 960

    private let kind: FaceWarpKind
    private let lock = NSLock()
    private let ciContext = CIContext()
    private let tracker = EyeEffectTracker()
    private var lastDetectionTime = -Double.infinity
    private var lastFeatures = FaceFeatureOffsets.typical
    /// 預先分析好的臉部時間軸；預覽時分析完成後才透過 setTimeline 補上。
    private var timeline: FaceTrackTimeline?

    init(kind: FaceWarpKind, timeline: FaceTrackTimeline? = nil) {
        self.kind = kind
        self.timeline = timeline
    }

    func setTimeline(_ timeline: FaceTrackTimeline?) {
        lock.withLock { self.timeline = timeline }
    }

    func process(_ source: CIImage, time: Double) -> CIImage {
        lock.lock()
        defer { lock.unlock() }

        let extent = source.extent
        guard extent.width > 0, extent.height > 0, extent.width.isFinite, extent.height.isFinite else {
            return source
        }

        let eyes: EyePositions?
        let features: FaceFeatureOffsets
        let opacity: CGFloat
        if let timeline {
            let frame = timeline.frame(at: time)
            eyes = frame?.eyes
            features = frame?.features ?? .typical
            opacity = frame?.opacity ?? 0
        } else {
            if time < lastDetectionTime || time - lastDetectionTime >= Self.detectionInterval {
                lastDetectionTime = time
                let face = detectFace(in: source, time: time)
                if let face { lastFeatures = face.features }
                tracker.submit(face?.eyes, at: time)
            }
            tracker.advance(to: time)
            eyes = tracker.value
            features = lastFeatures
            opacity = tracker.opacity
        }

        let face = eyes.map { eyes -> FaceFeatureFrame in
            // 正規化座標 → 以 extent 為準的 image 座標（左下原點）。
            let shifted = EyePositions(
                left: CGPoint(x: eyes.left.x + extent.minX / extent.width, y: eyes.left.y + extent.minY / extent.height),
                right: CGPoint(x: eyes.right.x + extent.minX / extent.width, y: eyes.right.y + extent.minY / extent.height),
                gaze: eyes.gaze
            )
            return FaceFeatureFrame(eyes: shifted, features: features, size: extent.size)
        }
        return FaceWarpRenderer.apply(kind, to: source, face: face, opacity: opacity, time: time)
    }

    private func detectFace(in source: CIImage, time: Double) -> FaceGeometry? {
        let extent = source.extent
        let scale = min(1, Self.maxAnalysisDimension / max(extent.width, extent.height))
        let scaled = source
            .transformed(by: CGAffineTransform(translationX: -extent.minX, y: -extent.minY))
            .transformed(by: CGAffineTransform(scaleX: scale, y: scale))

        let fallback = EyeEstimator.simulatorFallback(at: time).map {
            FaceGeometry(boundingBox: .zero, roll: 0, eyes: $0)
        }
        guard let cgImage = ciContext.createCGImage(scaled, from: scaled.extent) else { return fallback }
        do {
            return try FaceEyeDetector.detect(in: cgImage).face
        } catch {
            print("Face warp Vision failed: \(FaceEyeDetector.errorDescription(for: error))")
            return fallback
        }
    }
}

// MARK: - 音效

enum FaceWarpSounds {
    static var vineBoomURL: URL? {
        BundledSound.url(matching: ["vine-boom", "vine"])
    }

    static var rizzURL: URL? {
        BundledSound.url(matching: ["rizz-sound-effect", "rizz"])
    }

    static var gangGuanURL: URL? {
        BundledSound.url(matching: ["gang-guan-luo-di", "gang-guan"])
    }

    static var dunDunDunURL: URL? {
        BundledSound.url(matching: ["dun-dun-dun", "dun"])
    }
}

extension FaceWarpKind {
    /// 每種變形搭配的主題音效（vine-boom 破題後接上）。
    var themeSoundURL: URL? {
        switch self {
        case .pointyChin: FaceWarpSounds.rizzURL
        case .bigMouth: FaceWarpSounds.gangGuanURL
        case .pointyNose: FaceWarpSounds.dunDunDunURL
        }
    }

    var themeSoundFallbackName: String {
        switch self {
        case .pointyChin: "Rizz"
        case .bigMouth: "Gang Guan Luo Di"
        case .pointyNose: "Dun Dun Dun"
        }
    }

    /// 混音台下方的說明。
    var footnote: String {
        switch self {
        case .pointyChin:
            "Vision 鎖定下巴後，shader 把下巴沿臉的方向拉成尖錐（只動到嘴巴以下，眼睛不受影響）；沒偵測到臉時自動淡出。"
        case .bigMouth:
            "Vision 鎖定嘴巴後放大 300%、羽化貼回原位，直接蓋住鼻子與下巴；沒偵測到臉時自動淡出。"
        case .pointyNose:
            "Vision 鎖定鼻子後，shader 讓鼻尖鼓起並沿鼻樑方向凸出；沒偵測到臉時自動淡出。"
        }
    }

    var themeSoundSymbol: String {
        switch self {
        case .pointyChin: "sparkles"
        case .bigMouth: "mouth.fill"
        case .pointyNose: "music.note"
        }
    }
}
