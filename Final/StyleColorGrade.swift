import AVFoundation
import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation

/// 直接對影格像素調色（Core Image），取代以前「蓋一層半透明色塊」的做法：
/// 半透明色塊會把黑色抬成灰、整體像起霧；改用調色可以保留暗部與對比。
/// 匯出時在 frame processor 先調色再疊特效；預覽時以 AVPlayerItem.videoComposition 套用同一個函式，兩邊一致。
nonisolated enum StyleColorGrade {
    /// 浪漫：粉嫩、提亮中間調，暗部保留。
    case romantic
    /// womenchi：去飽和、偏冷藍、壓暗＋暗角的憂鬱感。
    case melancholy
    /// 爆炸版殘局：壓暗、去飽和、偏焦褐色＋重暗角。
    case scorched

    func apply(to image: CIImage) -> CIImage {
        let extent = image.extent
        guard extent.width.isFinite, extent.height.isFinite, extent.width > 0, extent.height > 0 else { return image }
        switch self {
        case .romantic:
            return Self.romantic(image, extent: extent)
        case .melancholy:
            return Self.melancholy(image, extent: extent)
        case .scorched:
            return Self.scorched(image, extent: extent)
        }
    }

    private static func romantic(_ image: CIImage, extent: CGRect) -> CIImage {
        let controls = CIFilter.colorControls()
        controls.inputImage = image
        controls.saturation = 1.05
        controls.brightness = 0.02
        controls.contrast = 0.97

        // 柔光疊粉紅：中間調偏粉、亮部更亮，純黑仍是黑。
        let pink = CIImage(color: CIColor(red: 1.0, green: 0.42, blue: 0.68, alpha: 0.75)).cropped(to: extent)
        let softLight = CIFilter.softLightBlendMode()
        softLight.inputImage = pink
        softLight.backgroundImage = controls.outputImage ?? image

        // 暖粉色偏移：紅、藍微升，綠微降。
        let matrix = CIFilter.colorMatrix()
        matrix.inputImage = softLight.outputImage ?? image
        matrix.rVector = CIVector(x: 1.02, y: 0, z: 0, w: 0)
        matrix.gVector = CIVector(x: 0, y: 0.95, z: 0, w: 0)
        matrix.bVector = CIVector(x: 0, y: 0, z: 1.0, w: 0)
        matrix.biasVector = CIVector(x: 0.03, y: 0.0, z: 0.03, w: 0)
        return (matrix.outputImage ?? image).cropped(to: extent)
    }

    private static func melancholy(_ image: CIImage, extent: CGRect) -> CIImage {
        let controls = CIFilter.colorControls()
        controls.inputImage = image
        controls.saturation = 0.4
        controls.brightness = -0.05
        controls.contrast = 1.08

        // 冷藍：紅降、藍升，暗部帶一點藍。
        let matrix = CIFilter.colorMatrix()
        matrix.inputImage = controls.outputImage ?? image
        matrix.rVector = CIVector(x: 0.86, y: 0, z: 0, w: 0)
        matrix.gVector = CIVector(x: 0, y: 0.94, z: 0, w: 0)
        matrix.bVector = CIVector(x: 0, y: 0, z: 1.06, w: 0)
        matrix.biasVector = CIVector(x: 0, y: 0.01, z: 0.05, w: 0)

        let vignette = CIFilter.vignette()
        vignette.inputImage = matrix.outputImage ?? image
        vignette.intensity = 0.9
        vignette.radius = 1.6
        return (vignette.outputImage ?? image).cropped(to: extent)
    }

    private static func scorched(_ image: CIImage, extent: CGRect) -> CIImage {
        let controls = CIFilter.colorControls()
        controls.inputImage = image
        controls.saturation = 0.55
        controls.brightness = -0.1
        controls.contrast = 1.18

        // 焦褐色：紅微升、藍明顯下降。
        let matrix = CIFilter.colorMatrix()
        matrix.inputImage = controls.outputImage ?? image
        matrix.rVector = CIVector(x: 1.05, y: 0, z: 0, w: 0)
        matrix.gVector = CIVector(x: 0, y: 0.88, z: 0, w: 0)
        matrix.bVector = CIVector(x: 0, y: 0, z: 0.7, w: 0)
        matrix.biasVector = CIVector(x: 0.01, y: 0, z: 0, w: 0)

        let vignette = CIFilter.vignette()
        vignette.inputImage = matrix.outputImage ?? image
        vignette.intensity = 1.4
        vignette.radius = 1.4
        return (vignette.outputImage ?? image).cropped(to: extent)
    }
}

nonisolated extension StyleColorGrade {
    /// 預覽用：只套調色的 videoComposition（GPU 即時處理，特效疊層仍由 UIView 繪製）。
    static func previewComposition(for grade: StyleColorGrade, asset: AVAsset) async throws -> AVVideoComposition {
        try await AVMutableVideoComposition.videoComposition(
            with: asset,
            applyingCIFiltersWithHandler: { request in
                request.finish(with: grade.apply(to: request.sourceImage), context: nil)
            }
        )
    }
}
