import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import UIKit

// MARK: - 眼睛位置平滑

extension EyePositions: SmoothTrackable {
    nonisolated var anchor: CGPoint { left }

    nonisolated func blended(toward target: EyePositions, factor: CGFloat) -> EyePositions {
        func lerp(_ a: CGPoint, _ b: CGPoint) -> CGPoint {
            CGPoint(x: a.x + (b.x - a.x) * factor, y: a.y + (b.y - a.y) * factor)
        }
        return EyePositions(
            left: lerp(left, target.left),
            right: lerp(right, target.right),
            gaze: CGVector(
                dx: gaze.dx + (target.gaze.dx - gaze.dx) * factor,
                dy: gaze.dy + (target.gaze.dy - gaze.dy) * factor
            )
        )
    }
}

typealias EyeEffectTracker = SmoothedFeatureTracker<EyePositions>

nonisolated enum EyeEstimator {
    /// 模擬器保底用的「假眼睛」：位於直式畫面中上方（與 CheekEstimator.simulated 的臉頰同一張假臉）。
    static func simulated(at time: Double) -> EyePositions {
        let sway = CGFloat(sin(time * 1.2)) * 0.015
        let bob = CGFloat(sin(time * 0.9)) * 0.01
        return EyePositions(
            left: CGPoint(x: 0.40 + sway, y: 0.58 + bob),
            right: CGPoint(x: 0.60 + sway, y: 0.58 + bob),
            gaze: CGVector(dx: sin(time * 0.6) * 0.5, dy: -0.25)
        )
    }

    /// Vision 推論失敗時的保底：模擬器回傳模擬眼睛，實機回傳 nil（特效淡出）。
    static func simulatorFallback(at time: Double) -> EyePositions? {
#if targetEnvironment(simulator)
        simulated(at: time)
#else
        nil
#endif
    }
}

/// 把 Vision 正規化座標（左下原點）的雙眼轉成畫布座標（左上原點），並整理出共用的幾何量。
nonisolated struct EyeCanvasGeometry {
    let left: CGPoint
    let right: CGPoint
    /// 由左眼指向右眼的單位向量（畫布座標）。
    let axis: CGPoint
    /// 臉的「下方」單位向量（畫布座標，y 向下）。
    let down: CGPoint
    /// 兩眼距離；所有特效尺寸都以它為基準，臉遠近不同時比例一致。
    let eyeDistance: CGFloat
    /// 臉朝向的單位向量（畫布座標）。
    let gazeDirection: CGPoint
    /// 臉朝向偏離鏡頭的程度（0 = 正對鏡頭，越大越側／仰）。
    let gazeStrength: CGFloat

    init(eyes: EyePositions, canvas: CGRect) {
        func point(_ p: CGPoint) -> CGPoint {
            CGPoint(x: canvas.minX + p.x * canvas.width, y: canvas.minY + (1 - p.y) * canvas.height)
        }
        var left = point(eyes.left)
        var right = point(eyes.right)
        if left.x > right.x { swap(&left, &right) }

        let dx = right.x - left.x
        let dy = right.y - left.y
        let length = hypot(dx, dy)
        let axis = length > 0.001 ? CGPoint(x: dx / length, y: dy / length) : CGPoint(x: 1, y: 0)

        self.left = left
        self.right = right
        self.axis = axis
        self.down = CGPoint(x: -axis.y, y: axis.x)
        self.eyeDistance = max(length, min(canvas.width, canvas.height) * 0.08)

        let gazeLength = hypot(eyes.gaze.dx, eyes.gaze.dy)
        self.gazeStrength = gazeLength
        // 幾乎正對鏡頭時方向不穩定，改用略往下的預設方向（光柱朝觀眾射來的感覺）。
        self.gazeDirection = gazeLength > 0.05
            ? CGPoint(x: eyes.gaze.dx / gazeLength, y: eyes.gaze.dy / gazeLength)
            : CGPoint(x: 0, y: 1)
    }
}

// MARK: - 「我的眼睛有閃電」繪製（預覽與匯出共用）

/// 從 Vision 鎖定的雙眼放出閃電：
/// 1. 雙眼整個塗滿白光；
/// 2. 兩道與首頁「生活印刷廠」雷射同風格的螢光柱（青色光暈＋白色核心），沿臉朝向的方向射出，白色核心比眼睛再粗一圈；
/// 3. 光柱周圍纏繞「滋滋滋」電弧與火花（仿首頁紅色電流雷射，每 1/30 秒重新產生）；
/// 4. 每眼 3 道鋸齒閃電朝外側劈出並帶分岔，形狀每 1/12 秒依「影片時間」重新產生，偶爾整個畫面閃一下；
/// 5. 兩片眼鏡鏡片塗白（鏡框維持原樣；沒戴眼鏡時就是眼睛周圍兩片白光）。
/// 所有尺寸都以兩眼距離為基準，只由影片時間與眼睛位置／朝向決定，因此預覽與匯出一致。
nonisolated enum EyeLightningRenderer {
    private static let strikesPerSecond = 12.0
    /// 每眼 2 道主閃電（以前 3 道又細又長，像玻璃裂痕佈滿全畫面）。
    private static let boltAngles: [CGFloat] = [-0.32, 0.34]
    /// 眼睛白色填滿的大小（相對兩眼距離）：一般眼睛寬約為兩眼距離的 0.45，放大到 0.6 確保整個眼睛（含眼鏡反光邊）都被蓋住。
    private static let eyeFillWidthRatio: CGFloat = 0.6
    private static let eyeFillHeightRatio: CGFloat = 0.38
    /// 光柱白色核心寬度 = 眼睛填滿寬度 × 0.80（比眼睛再大一圈）。
    private static let beamCoreRatio: CGFloat = 0.80
    private static let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

    /// context 必須是左上為原點（UIKit 慣例）。
    static func draw(
        in context: CGContext,
        canvas: CGRect,
        time: Double,
        eyes: EyePositions?,
        opacity: CGFloat
    ) {
        guard canvas.width > 1, canvas.height > 1, let eyes, opacity > 0.001 else { return }
        context.saveGState()
        defer { context.restoreGState() }
        context.clip(to: canvas)

        let geometry = EyeCanvasGeometry(eyes: eyes, canvas: canvas)
        let strike = Int(floor(max(time, 0) * strikesPerSecond))
        let flicker = CGFloat(0.7 + 0.3 * noise(strike, 1))
        let alpha = opacity * flicker

        // 偶爾整個畫面泛起青白閃光。
        if noise(strike / 2, 7) > 0.8 {
            context.setFillColor(CGColor(srgbRed: 0.7, green: 0.92, blue: 1, alpha: 0.12 * opacity))
            context.fill(canvas)
        }

        drawWhiteLenses(in: context, geometry: geometry, opacity: opacity)

        let eyeFillWidth = geometry.eyeDistance * eyeFillWidthRatio
        // 臉明顯轉向／抬頭（已扣除拍攝角度基準）才射出長光柱；接近正對鏡頭時改成朝觀眾爆開的星芒。
        let beamAmount = smoothstep(0.3, 0.55, geometry.gazeStrength)
        if beamAmount < 1 {
            drawStarbursts(in: context, geometry: geometry, time: time, opacity: opacity * (1 - 0.6 * beamAmount))
        }
        if beamAmount > 0.001 {
            let beam = drawGazeBeams(in: context, canvas: canvas, geometry: geometry, eyeFillWidth: eyeFillWidth, time: time, opacity: opacity * beamAmount)
            drawSizzlingArcs(in: context, geometry: geometry, beam: beam, time: time, opacity: opacity * beamAmount)
        }

        let reach = hypot(canvas.width, canvas.height)
        let eyesWithDirection: [(CGPoint, CGPoint)] = [
            (geometry.left, CGPoint(x: -geometry.axis.x, y: -geometry.axis.y)),
            (geometry.right, geometry.axis)
        ]

        for (eyeIndex, (eye, outward)) in eyesWithDirection.enumerated() {
            let baseAngle = atan2(outward.y, outward.x)
            for (boltIndex, angleOffset) in boltAngles.enumerated() {
                let seed = strike &* 31 &+ eyeIndex &* 7 &+ boltIndex &* 3
                let angle = baseAngle + angleOffset + CGFloat(noise(seed, 2) - 0.5) * 0.4
                let length = reach * CGFloat(0.16 + 0.16 * noise(seed, 3))
                let end = CGPoint(x: eye.x + cos(angle) * length, y: eye.y + sin(angle) * length)
                let points = jaggedPoints(from: eye, to: end, segments: 12, jitter: length * 0.06, seed: seed)
                strokeBolt(points, in: context, width: geometry.eyeDistance, alpha: alpha)

                // 分岔：從主幹中段長出一條較短的支線。
                if noise(seed, 5) > 0.35 {
                    let origin = points[4 + Int(noise(seed, 6) * 5)]
                    let branchAngle = angle + (noise(seed, 8) > 0.5 ? 0.6 : -0.6)
                    let branchLength = length * CGFloat(0.25 + 0.2 * noise(seed, 9))
                    let branchEnd = CGPoint(
                        x: origin.x + cos(branchAngle) * branchLength,
                        y: origin.y + sin(branchAngle) * branchLength
                    )
                    let branch = jaggedPoints(from: origin, to: branchEnd, segments: 7, jitter: branchLength * 0.06, seed: seed &+ 500)
                    strokeBolt(branch, in: context, width: geometry.eyeDistance * 0.6, alpha: alpha * 0.85)
                }
            }
        }

        // 最上層：把眼睛整個塗滿白光（外圍一圈青白光暈）。
        let eyeAngle = atan2(geometry.axis.y, geometry.axis.x)
        for (eyeIndex, eye) in [geometry.left, geometry.right].enumerated() {
            let pulse = 1 + 0.06 * CGFloat(sin(time * 30 + Double(eyeIndex)))
            drawFilledEye(
                in: context,
                at: eye,
                size: CGSize(width: eyeFillWidth * pulse, height: geometry.eyeDistance * eyeFillHeightRatio * pulse),
                angle: eyeAngle,
                opacity: opacity
            )
        }
    }

    // MARK: 螢光柱

    /// 仿首頁 LaserBeam：粗的青色光暈膠囊＋白色核心，從眼睛沿臉朝向的方向射出。
    /// 越正對鏡頭光柱越短（透視感），側臉／仰頭時一路射出畫面外。
    /// 光柱的幾何資訊，供電弧沿著光柱繪製。
    private struct BeamGeometry {
        let direction: CGPoint
        let length: CGFloat
        let coreWidth: CGFloat
    }

    @discardableResult
    private static func drawGazeBeams(
        in context: CGContext,
        canvas: CGRect,
        geometry: EyeCanvasGeometry,
        eyeFillWidth: CGFloat,
        time: Double,
        opacity: CGFloat
    ) -> BeamGeometry {
        let reach = hypot(canvas.width, canvas.height)
        let length = reach * min(1, max(0.35, geometry.gazeStrength * 1.8))
        let direction = geometry.gazeDirection
        // 與首頁雷射一樣帶一點能量抖動。
        let shimmer = 1 + 0.05 * CGFloat(sin(time * 40))
        let coreWidth = eyeFillWidth * beamCoreRatio * shimmer

        // 從眼睛「長出來」：起點寬度約為眼睛大小，在 taperLength 內放寬到完整粗細，眼睛後方不會有圓頭蓋住鼻子／臉頰。
        let taperLength = geometry.eyeDistance * 0.6

        // (寬度倍率, 顏色, 起點透明度, 終點透明度)：多層漸淡的青色光暈模擬柔和發光 → 白色核心。
        let layers: [(CGFloat, (CGFloat, CGFloat, CGFloat), CGFloat, CGFloat)] = [
            (2.2, (0.30, 0.78, 1.00), 0.06, 0.0),
            (1.85, (0.35, 0.82, 1.00), 0.09, 0.0),
            (1.55, (0.45, 0.88, 1.00), 0.14, 0.03),
            (1.25, (0.60, 0.93, 1.00), 0.30, 0.08),
            (1.0, (1.00, 1.00, 1.00), 1.0, 0.4)
        ]

        for (widthRatio, rgb, startAlpha, endAlpha) in layers {
            for eye in [geometry.left, geometry.right] {
                drawBeamLayer(
                    in: context,
                    from: eye,
                    direction: direction,
                    length: length,
                    taperLength: taperLength,
                    startWidth: eyeFillWidth * min(widthRatio, 1.3),
                    width: coreWidth * widthRatio,
                    rgb: rgb,
                    startAlpha: startAlpha * opacity,
                    endAlpha: endAlpha * opacity
                )
            }
        }
        return BeamGeometry(direction: direction, length: length, coreWidth: coreWidth)
    }

    // MARK: 朝鏡頭的星芒

    /// 正對鏡頭時：每眼一團青白光暈＋旋轉的尖刺光芒（長短交錯、每 1/12 秒抖動），像能量朝觀眾爆出來。
    private static func drawStarbursts(in context: CGContext, geometry: EyeCanvasGeometry, time: Double, opacity: CGFloat) {
        guard opacity > 0.001 else { return }
        let d = geometry.eyeDistance
        let strike = Int(floor(max(time, 0) * strikesPerSecond))
        let rayCount = 10

        for (eyeIndex, eye) in [geometry.left, geometry.right].enumerated() {
            // 柔光暈
            let glowComponents: [CGFloat] = [
                0.85, 0.97, 1, 0.75 * opacity,
                0.45, 0.82, 1, 0.28 * opacity,
                0.3, 0.7, 1, 0
            ]
            if let glow = CGGradient(colorSpace: colorSpace, colorComponents: glowComponents, locations: [0, 0.35, 1], count: 3) {
                context.drawRadialGradient(glow, startCenter: eye, startRadius: 0, endCenter: eye, endRadius: d * 0.95, options: [])
            }

            context.saveGState()
            context.translateBy(x: eye.x, y: eye.y)
            context.rotate(by: CGFloat(time * (eyeIndex == 0 ? 1.4 : -1.4)))
            for ray in 0..<rayCount {
                let seed = strike &* 13 &+ eyeIndex &* 97 &+ ray &* 7
                let angle = CGFloat(ray) / CGFloat(rayCount) * 2 * .pi
                let isLong = ray.isMultiple(of: 2)
                let length = d * (isLong ? 1.25 : 0.7) * CGFloat(0.8 + 0.4 * noise(seed, 4))
                let halfWidth = d * (isLong ? 0.075 : 0.05)
                let tip = CGPoint(x: cos(angle) * length, y: sin(angle) * length)
                let side = CGPoint(x: -sin(angle) * halfWidth, y: cos(angle) * halfWidth)

                let rayPath = CGMutablePath()
                rayPath.move(to: CGPoint(x: side.x, y: side.y))
                rayPath.addLine(to: tip)
                rayPath.addLine(to: CGPoint(x: -side.x, y: -side.y))
                rayPath.closeSubpath()

                context.addPath(rayPath)
                context.setFillColor(CGColor(srgbRed: 0.55, green: 0.9, blue: 1, alpha: 0.55 * opacity))
                context.fillPath()

                let core = CGMutablePath()
                core.move(to: CGPoint(x: side.x * 0.4, y: side.y * 0.4))
                core.addLine(to: CGPoint(x: tip.x * 0.8, y: tip.y * 0.8))
                core.addLine(to: CGPoint(x: -side.x * 0.4, y: -side.y * 0.4))
                core.closeSubpath()
                context.addPath(core)
                context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.9 * opacity))
                context.fillPath()
            }
            context.restoreGState()
        }
    }

    private static func smoothstep(_ edge0: CGFloat, _ edge1: CGFloat, _ x: CGFloat) -> CGFloat {
        let t = min(max((x - edge0) / (edge1 - edge0), 0), 1)
        return t * t * (3 - 2 * t)
    }

    // MARK: 滋滋滋電弧

    /// 仿首頁 SizzlingRedLaser：每 1/30 秒重新產生的鋸齒電弧貼著光柱兩側與中央竄動，偶爾瞬間增亮，
    /// 光柱邊緣隨機噴出短小的鋸齒火花。
    private static func drawSizzlingArcs(
        in context: CGContext,
        geometry: EyeCanvasGeometry,
        beam: BeamGeometry,
        time: Double,
        opacity: CGFloat
    ) {
        let frame = Int(floor(max(time, 0) * 30))
        let flicker = CGFloat(0.6 + 0.4 * noise(frame, 5))
        let surge: CGFloat = noise(frame / 3, 99) > 0.8 ? 1.5 : 1
        let alpha = opacity * flicker
        let direction = beam.direction
        let normal = CGPoint(x: -direction.y, y: direction.x)
        let width = beam.coreWidth
        let arcLength = beam.length * 0.9

        func point(_ origin: CGPoint, along distance: CGFloat, side offset: CGFloat) -> CGPoint {
            CGPoint(
                x: origin.x + direction.x * distance + normal.x * offset,
                y: origin.y + direction.y * distance + normal.y * offset
            )
        }

        context.saveGState()
        context.setLineJoin(.round)
        context.setLineCap(.round)

        for (eyeIndex, eye) in [geometry.left, geometry.right].enumerated() {
            // 3 條電弧：兩側邊緣各一、中央一條
            for (arcIndex, side) in [CGFloat(1), 0, -1].enumerated() {
                let seed = frame &* 17 &+ eyeIndex &* 101 &+ arcIndex &* 13
                let segments = 24
                let path = CGMutablePath()
                for index in 0...segments {
                    let fraction = CGFloat(index) / CGFloat(segments)
                    let jitter = CGFloat(noise(seed &+ index &* 7, 3) * 2 - 1) * width * 0.35 * surge
                    let taper = min(1, fraction * 4)
                    let p = point(eye, along: arcLength * fraction, side: (side * width * 0.55 + jitter) * taper)
                    if index == 0 { path.move(to: p) } else { path.addLine(to: p) }
                }
                let layers: [(CGFloat, CGColor)] = [
                    (0.12, CGColor(srgbRed: 0.35, green: 0.8, blue: 1, alpha: 0.35 * alpha)),
                    (0.05, CGColor(srgbRed: 0.6, green: 0.92, blue: 1, alpha: 0.8 * alpha)),
                    (0.02, CGColor(srgbRed: 1, green: 1, blue: 1, alpha: alpha))
                ]
                for (ratio, color) in layers {
                    context.addPath(path)
                    context.setStrokeColor(color)
                    context.setLineWidth(max(1, width * ratio * surge))
                    context.strokePath()
                }
            }

            // 火花：從光柱邊緣往外噴的短鋸齒
            for spark in 0..<16 {
                let seed = frame &* 23 &+ eyeIndex &* 211 &+ spark &* 5
                let along = arcLength * CGFloat(0.05 + 0.85 * noise(seed, 1))
                let sideSign: CGFloat = noise(seed, 2) > 0.5 ? 1 : -1
                let start = point(eye, along: along, side: sideSign * width * CGFloat(0.5 + 0.5 * noise(seed, 3)))
                let length = width * CGFloat(0.15 + 0.3 * noise(seed, 4))
                let kink = CGFloat(noise(seed, 6) - 0.5) * length * 0.8
                let mid = point(start, along: kink, side: sideSign * length * 0.5)
                let tip = point(start, along: length * 0.25, side: sideSign * length)

                let color = spark.isMultiple(of: 3)
                    ? CGColor(srgbRed: 1, green: 1, blue: 1, alpha: alpha)
                    : CGColor(srgbRed: 0.55, green: 0.9, blue: 1, alpha: 0.9 * alpha)
                context.setStrokeColor(color)
                context.setLineWidth(max(1, width * 0.025))
                context.move(to: start)
                context.addLine(to: mid)
                context.addLine(to: tip)
                context.strokePath()
            }
        }
        context.restoreGState()
    }

    // MARK: 鏡片塗白

    /// 只把兩片鏡片塗白（鏡框、鼻橋、鏡腳維持原樣）：外圍淡淡白光 → 實心白色鏡片。
    /// 鏡片大小以 test.MOV 的圓框眼鏡實測：鏡框外緣寬約等於兩眼距離，鏡片（框內）約 0.92 × 0.78 倍。
    private static func drawWhiteLenses(in context: CGContext, geometry: EyeCanvasGeometry, opacity: CGFloat) {
        let d = geometry.eyeDistance
        let center = CGPoint(x: (geometry.left.x + geometry.right.x) / 2, y: (geometry.left.y + geometry.right.y) / 2)
        // 轉頭時兩眼距離在畫面上會變短（只有水平方向被壓縮），鏡片高度改用還原轉頭後的臉部尺寸，
        // 寬度則維持透視壓縮，避免側臉時鏡片太扁蓋不住。
        let sinYaw = geometry.gazeStrength > 0.05 ? geometry.gazeDirection.x * geometry.gazeStrength : 0
        let cosYaw = max(0.45, sqrt(max(0, 1 - sinYaw * sinYaw)))
        let faceScale = d / cosYaw
        let lensHeight = faceScale * 0.78
        let lensWidth = max(d * 0.92, lensHeight * 0.65)
        let lensY = -faceScale * 0.02
        let corner = min(lensWidth, lensHeight) * 0.4

        context.saveGState()
        context.translateBy(x: center.x, y: center.y)
        // 局部座標：x 沿雙眼連線、y 朝臉的下方
        context.rotate(by: atan2(geometry.axis.y, geometry.axis.x))

        // 鏡片外圍的柔光（羽化，不再是硬邊白紙）
        for sign in [CGFloat(-1), 1] {
            let center = CGPoint(x: sign * d / 2, y: lensY)
            let glow: [CGFloat] = [
                0.8, 0.95, 1, 0.55 * opacity,
                0.45, 0.82, 1, 0
            ]
            if let gradient = CGGradient(colorSpace: colorSpace, colorComponents: glow, locations: [0, 1], count: 2) {
                context.saveGState()
                context.translateBy(x: center.x, y: center.y)
                context.scaleBy(x: 1, y: lensHeight / lensWidth)
                context.drawRadialGradient(gradient, startCenter: .zero, startRadius: lensWidth * 0.35, endCenter: .zero, endRadius: lensWidth * 0.85, options: [])
                context.restoreGState()
            }
        }

        // 鏡片本體：中心純白發亮 → 邊緣半透明青白，看得出是「在發光」的鏡片
        for sign in [CGFloat(-1), 1] {
            let lens = CGRect(x: sign * d / 2 - lensWidth / 2, y: lensY - lensHeight / 2, width: lensWidth, height: lensHeight)
            let fill: [CGFloat] = [
                1, 1, 1, opacity,
                0.92, 0.98, 1, 0.92 * opacity,
                0.7, 0.9, 1, 0.55 * opacity
            ]
            guard let gradient = CGGradient(colorSpace: colorSpace, colorComponents: fill, locations: [0, 0.55, 1], count: 3) else { continue }
            context.saveGState()
            context.addPath(CGPath(roundedRect: lens, cornerWidth: corner, cornerHeight: corner, transform: nil))
            context.clip()
            context.translateBy(x: lens.midX, y: lens.midY)
            context.scaleBy(x: 1, y: lensHeight / lensWidth)
            context.drawRadialGradient(gradient, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: lensWidth * 0.62, options: [.drawsAfterEndLocation])
            context.restoreGState()
        }
        context.restoreGState()
    }

    /// 一層光柱：從眼睛處的 startWidth 在 taperLength 內放寬到 width，之後等寬直射，沿方向由亮漸淡。
    private static func drawBeamLayer(
        in context: CGContext,
        from start: CGPoint,
        direction: CGPoint,
        length: CGFloat,
        taperLength: CGFloat,
        startWidth: CGFloat,
        width: CGFloat,
        rgb: (CGFloat, CGFloat, CGFloat),
        startAlpha: CGFloat,
        endAlpha: CGFloat
    ) {
        guard width > 0.5, length > 1 else { return }
        let components: [CGFloat] = [
            rgb.0, rgb.1, rgb.2, startAlpha,
            rgb.0, rgb.1, rgb.2, endAlpha
        ]
        guard let gradient = CGGradient(colorSpace: colorSpace, colorComponents: components, locations: [0, 1], count: 2) else { return }

        let normal = CGPoint(x: -direction.y, y: direction.x)
        func point(along distance: CGFloat, side halfWidth: CGFloat) -> CGPoint {
            CGPoint(
                x: start.x + direction.x * distance + normal.x * halfWidth,
                y: start.y + direction.y * distance + normal.y * halfWidth
            )
        }
        let taper = min(taperLength, length)
        let end = point(along: length, side: 0)

        let shape = CGMutablePath()
        shape.move(to: point(along: 0, side: startWidth / 2))
        shape.addLine(to: point(along: taper, side: width / 2))
        shape.addLine(to: point(along: length, side: width / 2))
        shape.addLine(to: point(along: length, side: -width / 2))
        shape.addLine(to: point(along: taper, side: -width / 2))
        shape.addLine(to: point(along: 0, side: -startWidth / 2))
        shape.closeSubpath()

        context.saveGState()
        context.addPath(shape)
        context.clip()
        context.drawLinearGradient(gradient, start: start, end: end, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        context.restoreGState()
    }

    // MARK: 眼睛填滿

    private static func drawFilledEye(in context: CGContext, at center: CGPoint, size: CGSize, angle: CGFloat, opacity: CGFloat) {
        guard size.width > 0.5, size.height > 0.5 else { return }
        context.saveGState()
        context.translateBy(x: center.x, y: center.y)
        context.rotate(by: angle)

        // 外圍青白光暈：由實心邊緣往外淡出。
        let haloComponents: [CGFloat] = [
            0.75, 0.95, 1, 0.75 * opacity,
            0.4, 0.8, 1, 0
        ]
        if let halo = CGGradient(colorSpace: colorSpace, colorComponents: haloComponents, locations: [0, 1], count: 2) {
            context.saveGState()
            context.scaleBy(x: 1, y: size.height / size.width)
            context.drawRadialGradient(
                halo,
                startCenter: .zero, startRadius: size.width * 0.45,
                endCenter: .zero, endRadius: size.width * 0.9,
                options: []
            )
            context.restoreGState()
        }

        // 實心白色眼睛
        context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: opacity))
        context.fillEllipse(in: CGRect(x: -size.width / 2, y: -size.height / 2, width: size.width, height: size.height))
        context.restoreGState()
    }

    /// 外層青色光暈 → 亮青主體 → 純白核心，用多層粗細不同的線條模擬發光（不依賴 blur，預覽與匯出一致）。
    private static func strokeBolt(_ points: [CGPoint], in context: CGContext, width: CGFloat, alpha: CGFloat) {
        guard points.count > 1 else { return }
        let path = CGMutablePath()
        path.addLines(between: points)

        context.saveGState()
        context.setLineJoin(.round)
        context.setLineCap(.round)
        let layers: [(CGFloat, CGColor)] = [
            (0.30, CGColor(srgbRed: 0.35, green: 0.75, blue: 1.0, alpha: 0.16 * alpha)),
            (0.14, CGColor(srgbRed: 0.55, green: 0.88, blue: 1.0, alpha: 0.5 * alpha)),
            (0.055, CGColor(srgbRed: 1, green: 1, blue: 1, alpha: alpha))
        ]
        for (ratio, color) in layers {
            context.addPath(path)
            context.setStrokeColor(color)
            context.setLineWidth(max(width * ratio, 1))
            context.strokePath()
        }
        context.restoreGState()
    }

    /// 起點固定在眼睛、側向偏移以隨機漫步累積的鋸齒折線（起點收束，終點可自由延伸到畫面外）。
    private static func jaggedPoints(from start: CGPoint, to end: CGPoint, segments: Int, jitter: CGFloat, seed: Int) -> [CGPoint] {
        let dx = end.x - start.x
        let dy = end.y - start.y
        let length = max(hypot(dx, dy), 1)
        let normal = CGPoint(x: -dy / length, y: dx / length)

        var points = [start]
        var drift: CGFloat = 0
        for index in 1...segments {
            let fraction = CGFloat(index) / CGFloat(segments)
            drift += CGFloat(noise(seed &+ index &* 31, 77) * 2 - 1) * jitter
            let taper = min(1, fraction * 3)
            points.append(CGPoint(
                x: start.x + dx * fraction + normal.x * drift * taper,
                y: start.y + dy * fraction + normal.y * drift * taper
            ))
        }
        return points
    }

    /// 固定種子的偽亂數（0..<1）。
    static func noise(_ index: Int, _ channel: Int) -> Double {
        let value = sin(Double(index) * 12.9898 + Double(channel) * 78.233) * 43758.5453
        return value - floor(value)
    }
}

// MARK: - womenchi 繪製（預覽與匯出共用）

/// womenchi（悲傷風）：三層景深的斜落雨絲＋地面水花 → 從 Vision 鎖定的雙眼流下的眼淚 → 右下角彈出的 Sad Cry Sticker。
/// 藍灰憂鬱色調與暗角由 StyleColorGrade.melancholy 直接對影格調色（預覽與匯出共用）。
/// 雨與貼圖不依賴臉部偵測，眼淚只在偵測到眼睛時出現並跟著淡入淡出。
nonisolated enum WomenchiRenderer {
    /// (數量, 線寬〔畫面寬比例〕, 長度〔畫面高比例〕, 每秒落下的畫面高度, 最低透明度, 透明度變化)：遠 → 近。
    private static let rainLayers: [(count: Int, width: CGFloat, length: CGFloat, speed: Double, alpha: CGFloat, alphaRange: CGFloat)] = [
        (70, 0.0016, 0.035, 1.5, 0.14, 0.14),
        (40, 0.0030, 0.065, 2.2, 0.22, 0.2),
        (12, 0.0055, 0.12, 3.0, 0.28, 0.22)
    ]
    private static let tearPeriod = 1.4
    private static let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

    static func draw(in context: CGContext, canvas: CGRect, time: Double, eyes: EyePositions?, opacity: CGFloat) {
        guard canvas.width > 1, canvas.height > 1 else { return }
        let time = max(time, 0)
        context.saveGState()
        defer { context.restoreGState() }
        context.clip(to: canvas)

        drawRain(in: context, canvas: canvas, time: time)
        drawSplashes(in: context, canvas: canvas, time: time)
        if let eyes, opacity > 0.001 {
            drawTears(in: context, canvas: canvas, time: time, eyes: eyes, opacity: opacity)
        }
        drawSticker(in: context, canvas: canvas, time: time)
    }

    /// 由上往下斜落的雨絲，分遠、中、近三層：越近越粗、越長、越快、越亮。位置只由時間決定。
    private static func drawRain(in context: CGContext, canvas: CGRect, time: Double) {
        context.saveGState()
        context.setLineCap(.round)
        for (layerIndex, layer) in rainLayers.enumerated() {
            context.setLineWidth(max(1, canvas.width * layer.width))
            for drop in 0..<layer.count {
                let index = layerIndex * 1000 + drop
                let speed = layer.speed * (0.85 + 0.3 * noise(index, 1))
                let progress = CGFloat((time * speed + noise(index, 2)).truncatingRemainder(dividingBy: 1))
                let length = canvas.height * layer.length * CGFloat(0.7 + 0.6 * noise(index, 3))
                let slant = length * 0.18
                let travel = canvas.height + length * 2
                let x = canvas.minX + canvas.width * CGFloat(noise(index, 4) * 1.15 - 0.05) - progress * travel * 0.18
                let y = canvas.minY - length + progress * travel
                let alpha = layer.alpha + layer.alphaRange * CGFloat(noise(index, 5))

                context.setStrokeColor(CGColor(srgbRed: 0.82, green: 0.9, blue: 1, alpha: alpha))
                context.move(to: CGPoint(x: x, y: y))
                context.addLine(to: CGPoint(x: x + slant, y: y - length))
                context.strokePath()
            }
        }
        context.restoreGState()
    }

    /// 畫面下緣隨機濺起的小水花（短暫擴散的橢圓環）。
    private static func drawSplashes(in context: CGContext, canvas: CGRect, time: Double) {
        let count = 14
        let lifetime = 0.35
        context.saveGState()
        for index in 0..<count {
            let period = 0.9 + 0.8 * noise(index &+ 500, 1)
            let local = (time + noise(index &+ 500, 2) * period).truncatingRemainder(dividingBy: period)
            guard local < lifetime else { continue }
            let cycle = Int(floor((time + noise(index &+ 500, 2) * period) / period))
            let seed = index &* 37 &+ cycle &* 11
            let progress = CGFloat(local / lifetime)
            let center = CGPoint(
                x: canvas.minX + canvas.width * CGFloat(noise(seed, 3)),
                y: canvas.maxY - canvas.height * CGFloat(0.02 + 0.12 * noise(seed, 4))
            )
            let radius = canvas.width * 0.03 * (0.3 + progress)
            context.setStrokeColor(CGColor(srgbRed: 0.85, green: 0.93, blue: 1, alpha: 0.45 * (1 - progress)))
            context.setLineWidth(max(1, canvas.width * 0.002))
            context.strokeEllipse(in: CGRect(x: center.x - radius, y: center.y - radius * 0.3, width: radius * 2, height: radius * 0.6))
        }
        context.restoreGState()
    }

    /// 每眼兩顆淚珠輪流從下眼瞼流出，沿著臉頰曲線（先往外繞過顴骨、再沿臉頰往下）流到下顎後滴落；
    /// 整條路徑留著淡淡的淚痕，淚珠後方的淚痕較亮。路徑以兩眼距離與臉的方向（含頭部傾斜）定位。
    private static func drawTears(in context: CGContext, canvas: CGRect, time: Double, eyes: EyePositions, opacity: CGFloat) {
        let geometry = EyeCanvasGeometry(eyes: eyes, canvas: canvas)
        let d = geometry.eyeDistance
        let down = geometry.down

        // 明顯側臉時，遠側那隻眼睛被鼻樑擋住，只讓靠近鏡頭的眼睛流淚（否則淚珠會掛在臉外的空中）。
        // gaze.dx < 0：臉朝畫面左側 → 畫面左邊那隻是遠側眼睛。
        let turn = geometry.gazeStrength > 0.05 ? geometry.gazeDirection.x * geometry.gazeStrength : 0
        let hiddenEye: Int? = turn < -0.5 ? 0 : (turn > 0.5 ? 1 : nil)

        for (eyeIndex, eye) in [geometry.left, geometry.right].enumerated() where eyeIndex != hiddenEye {
            let outward = eyeIndex == 0 ? CGPoint(x: -geometry.axis.x, y: -geometry.axis.y) : geometry.axis
            func local(_ u: CGFloat, _ v: CGFloat) -> CGPoint {
                CGPoint(x: eye.x + (outward.x * u + down.x * v) * d, y: eye.y + (outward.y * u + down.y * v) * d)
            }
            // 下眼瞼 → 顴骨外側 → 臉頰 → 下顎
            let curve = CheekTearCurve(p0: local(0.05, 0.2), p1: local(0.3, 0.55), p2: local(0.36, 1.05), p3: local(0.2, 1.55))

            // 整條淡淡的淚痕
            strokeCurve(curve, upTo: 1, in: context, width: max(1, d * 0.06), color: CGColor(srgbRed: 0.7, green: 0.88, blue: 1, alpha: 0.22 * opacity))

            for drop in 0..<2 {
                let phase = (time / tearPeriod + Double(drop) * 0.5 + Double(eyeIndex) * 0.23).truncatingRemainder(dividingBy: 1)
                let center: CGPoint
                let angle: CGFloat
                var fade: CGFloat = 1

                if phase < 0.85 {
                    // 沿臉頰流動，越流越快
                    let t = CGFloat(pow(phase / 0.85, 1.5))
                    center = curve.point(at: t)
                    let tangent = curve.tangent(at: t)
                    angle = atan2(tangent.y, tangent.x) - .pi / 2
                    // 淚珠後方較亮的濕痕
                    strokeCurve(curve, upTo: t, in: context, width: max(1, d * 0.05), color: CGColor(srgbRed: 0.8, green: 0.93, blue: 1, alpha: 0.4 * opacity))
                } else {
                    // 到下顎後往下滴落並淡出
                    let fall = CGFloat((phase - 0.85) / 0.15)
                    center = CGPoint(x: curve.p3.x + down.x * d * 0.6 * fall * fall, y: curve.p3.y + down.y * d * 0.6 * fall * fall)
                    angle = atan2(down.y, down.x) - .pi / 2
                    fade = 1 - fall
                }
                drawTearDrop(in: context, at: center, radius: d * 0.11, angle: angle, alpha: opacity * fade)
            }
        }
    }

    /// 沿曲線畫到參數 t 為止（以折線取樣）。
    private static func strokeCurve(_ curve: CheekTearCurve, upTo t: CGFloat, in context: CGContext, width: CGFloat, color: CGColor) {
        guard t > 0.01 else { return }
        let samples = 24
        context.saveGState()
        context.setLineCap(.round)
        context.setLineJoin(.round)
        context.setStrokeColor(color)
        context.setLineWidth(width)
        context.move(to: curve.point(at: 0))
        for index in 1...samples {
            context.addLine(to: curve.point(at: t * CGFloat(index) / CGFloat(samples)))
        }
        context.strokePath()
        context.restoreGState()
    }

    /// 尖端朝上的淚滴：圓形底部＋三角尖端＋白色高光。
    private static func drawTearDrop(in context: CGContext, at center: CGPoint, radius: CGFloat, angle: CGFloat, alpha: CGFloat) {
        guard radius > 0.5, alpha > 0.01 else { return }
        context.saveGState()
        context.translateBy(x: center.x, y: center.y)
        context.rotate(by: angle)

        let shape = CGMutablePath()
        shape.addEllipse(in: CGRect(x: -radius, y: -radius, width: radius * 2, height: radius * 2))
        shape.move(to: CGPoint(x: 0, y: -radius * 2.4))
        shape.addLine(to: CGPoint(x: radius * 0.92, y: -radius * 0.35))
        shape.addLine(to: CGPoint(x: -radius * 0.92, y: -radius * 0.35))
        shape.closeSubpath()

        context.addPath(shape)
        context.setFillColor(CGColor(srgbRed: 0.55, green: 0.8, blue: 1, alpha: 0.8 * alpha))
        context.fillPath()

        context.addPath(shape)
        context.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.7 * alpha))
        context.setLineWidth(max(1, radius * 0.12))
        context.strokePath()

        context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.9 * alpha))
        context.fillEllipse(in: CGRect(x: -radius * 0.45, y: -radius * 0.5, width: radius * 0.4, height: radius * 0.4))
        context.restoreGState()
    }

    /// 右下角的 Sad Cry Sticker 動態貼圖（依影片時間選擇 GIF 影格）。找不到 GIF 時略過。
    private static func drawSticker(in context: CGContext, canvas: CGRect, time: Double) {
        guard let gif = AnimatedGIFFrames.sadCry, let frame = gif.frame(at: time) else { return }
        // 開場 0.45 秒帶回彈地彈出，之後輕輕上下浮動。
        let pop = min(max(time / 0.45, 0), 1)
        let popScale = CGFloat(pop >= 1 ? 1 : 1 + 2.4 * pow(pop - 1, 3) + 1.4 * pow(pop - 1, 2))
        guard popScale > 0.01 else { return }
        let side = min(canvas.width, canvas.height) * 0.3 * popScale
        let aspect = CGFloat(frame.width) / CGFloat(max(frame.height, 1))
        let size = aspect >= 1
            ? CGSize(width: side, height: side / aspect)
            : CGSize(width: side * aspect, height: side)
        let bob = CGFloat(sin(time * 2.4)) * canvas.height * 0.006
        let anchor = CGPoint(x: canvas.maxX - canvas.width * 0.2, y: canvas.maxY - canvas.height * 0.13 + bob)
        let rect = CGRect(
            x: anchor.x - size.width / 2,
            y: anchor.y - size.height / 2,
            width: size.width,
            height: size.height
        )

        // context 為左上原點，CGImage 需局部翻轉才會正向。
        // 加一點投影，讓 GIF 的白色邊緣看起來像貼紙白邊，而不是鋸齒。
        context.saveGState()
        context.setShadow(offset: .zero, blur: size.height * 0.06, color: CGColor(srgbRed: 0, green: 0, blue: 0.1, alpha: 0.45))
        context.translateBy(x: rect.minX, y: rect.maxY)
        context.scaleBy(x: 1, y: -1)
        context.interpolationQuality = .high
        context.draw(frame, in: CGRect(origin: .zero, size: rect.size))
        context.restoreGState()
    }

    private static func noise(_ index: Int, _ channel: Int) -> Double {
        EyeLightningRenderer.noise(index &+ 3_000, channel)
    }
}

/// 眼淚流經臉頰的三次貝茲曲線。
nonisolated struct CheekTearCurve {
    let p0: CGPoint
    let p1: CGPoint
    let p2: CGPoint
    let p3: CGPoint

    func point(at t: CGFloat) -> CGPoint {
        let u = 1 - t
        let a = u * u * u, b = 3 * u * u * t, c = 3 * u * t * t, e = t * t * t
        return CGPoint(
            x: a * p0.x + b * p1.x + c * p2.x + e * p3.x,
            y: a * p0.y + b * p1.y + c * p2.y + e * p3.y
        )
    }

    func tangent(at t: CGFloat) -> CGPoint {
        let u = 1 - t
        let a = 3 * u * u, b = 6 * u * t, c = 3 * t * t
        return CGPoint(
            x: a * (p1.x - p0.x) + b * (p2.x - p1.x) + c * (p3.x - p2.x),
            y: a * (p1.y - p0.y) + b * (p2.y - p1.y) + c * (p3.y - p2.y)
        )
    }
}

/// 解碼後的 GIF 影格與每格時間，供預覽與匯出依影片時間取用同一格。
nonisolated final class AnimatedGIFFrames: @unchecked Sendable {
    static let sadCry = AnimatedGIFFrames(resourceName: "Sad Cry Sticker")

    private let frames: [CGImage]
    /// 每一格結束的累計時間。
    private let frameEndTimes: [Double]
    private let totalDuration: Double

    init?(resourceName: String) {
        guard let url = Bundle.main.url(forResource: resourceName, withExtension: "gif"),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            return nil
        }

        var frames: [CGImage] = []
        var endTimes: [Double] = []
        var elapsed = 0.0
        for index in 0..<CGImageSourceGetCount(source) {
            guard let image = CGImageSourceCreateImageAtIndex(source, index, nil) else { continue }
            let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
            let gif = properties?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
            let delay = (gif?[kCGImagePropertyGIFUnclampedDelayTime] as? Double)
                ?? (gif?[kCGImagePropertyGIFDelayTime] as? Double)
                ?? 0.1
            elapsed += max(delay, 0.02)
            frames.append(image)
            endTimes.append(elapsed)
        }
        guard !frames.isEmpty, elapsed > 0 else { return nil }

        self.frames = frames
        self.frameEndTimes = endTimes
        self.totalDuration = elapsed
    }

    func frame(at time: Double) -> CGImage? {
        guard time.isFinite else { return frames.first }
        let local = max(time, 0).truncatingRemainder(dividingBy: totalDuration)
        let index = frameEndTimes.firstIndex { local < $0 } ?? frames.count - 1
        return frames[index]
    }
}

// MARK: - 共用：疊圖產生

nonisolated enum OverlayImageRenderer {
    private static let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

    /// 產生與影格同尺寸的透明疊圖；draw 收到的 context 為左上原點。
    static func makeImage(size: CGSize, draw: (CGContext, CGRect) -> Void) -> CGImage? {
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
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        draw(context, CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height)))
        return context.makeImage()
    }
}

// MARK: - 眼睛特效種類

nonisolated enum EyeEffectKind: Equatable {
    /// 我的眼睛有閃電
    case lightning
    /// womenchi：憂鬱色調＋雨＋眼淚＋Sad Cry Sticker
    case womenchiTears

    /// 匯出時把疊圖合成到影格上：
    /// - 閃電：疊圖模糊後以「相加」混合做出 bloom 發光，再疊上清晰的疊圖。
    /// - womenchi：影格先調成憂鬱色調再疊圖。
    func composite(overlay: CIImage, over source: CIImage, extent: CGRect) -> CIImage {
        switch self {
        case .lightning:
            let blurRadius = max(extent.width, extent.height) * 0.012
            let bloom = overlay
                .clampedToExtent()
                .applyingGaussianBlur(sigma: blurRadius)
                .cropped(to: extent)
                .applyingFilter("CIColorMatrix", parameters: [
                    "inputRVector": CIVector(x: 0.8, y: 0, z: 0, w: 0),
                    "inputGVector": CIVector(x: 0, y: 0.8, z: 0, w: 0),
                    "inputBVector": CIVector(x: 0, y: 0, z: 0.8, w: 0),
                    "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0.8)
                ])
            let glowing = bloom.applyingFilter("CIAdditionCompositing", parameters: [kCIInputBackgroundImageKey: source])
            return overlay.composited(over: glowing).cropped(to: extent)
        case .womenchiTears:
            return overlay.composited(over: StyleColorGrade.melancholy.apply(to: source)).cropped(to: extent)
        }
    }

    func draw(in context: CGContext, canvas: CGRect, time: Double, eyes: EyePositions?, opacity: CGFloat) {
        switch self {
        case .lightning:
            EyeLightningRenderer.draw(in: context, canvas: canvas, time: time, eyes: eyes, opacity: opacity)
        case .womenchiTears:
            WomenchiRenderer.draw(in: context, canvas: canvas, time: time, eyes: eyes, opacity: opacity)
        }
    }
}

// MARK: - 回放預覽疊層

/// 疊在 AVPlayerLayer 上方的眼睛特效即時預覽，只畫在 videoRect 範圍內。
final class EyeEffectOverlayView: UIView {
    var kind: EyeEffectKind = .lightning
    var videoRect: CGRect = .zero
    var time: Double = 0
    var eyes: EyePositions?
    var opacity: CGFloat = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = .clear
        isUserInteractionEnabled = false
        contentMode = .redraw
        // 每幀重繪整個畫面，2x 已足夠細緻且省電。
        contentScaleFactor = 2
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext(), !videoRect.isEmpty else { return }
        kind.draw(in: context, canvas: videoRect, time: time, eyes: eyes, opacity: opacity)
    }
}

// MARK: - 匯出逐幀處理

/// AVVideoComposition 的 Core Image handler 逐幀呼叫：
/// 偵測眼睛（約 15 次/秒）→ 平滑 → 用與預覽相同的繪製邏輯產生疊圖 → 合成到影格上。
nonisolated final class EyeEffectFrameProcessor: @unchecked Sendable {
    private static let detectionInterval = 1.0 / 15
    private static let maxAnalysisDimension: CGFloat = 960

    private let kind: EyeEffectKind
    private let lock = NSLock()
    private let ciContext = CIContext()
    private let tracker = EyeEffectTracker()
    private var lastDetectionTime = -Double.infinity
    /// 預先分析好的臉部時間軸；有的話直接查表，不再逐幀跑 Vision。
    private let timeline: FaceTrackTimeline?

    init(kind: EyeEffectKind, timeline: FaceTrackTimeline? = nil) {
        self.kind = kind
        self.timeline = timeline
    }

    func process(_ source: CIImage, time: Double) -> CIImage {
        lock.lock()
        defer { lock.unlock() }

        let extent = source.extent
        guard extent.width > 0, extent.height > 0, extent.width.isFinite, extent.height.isFinite else {
            return source
        }

        let eyes: EyePositions?
        let opacity: CGFloat
        if let timeline {
            let frame = timeline.frame(at: time)
            eyes = frame?.eyes
            opacity = frame?.opacity ?? 0
        } else {
            if time < lastDetectionTime || time - lastDetectionTime >= Self.detectionInterval {
                lastDetectionTime = time
                tracker.submit(detectEyes(in: source, time: time), at: time)
            }
            tracker.advance(to: time)
            eyes = tracker.value
            opacity = tracker.opacity
        }
        let kind = kind
        guard let overlay = OverlayImageRenderer.makeImage(size: extent.size, draw: { context, canvas in
            kind.draw(in: context, canvas: canvas, time: time, eyes: eyes, opacity: opacity)
        }) else {
            return source
        }

        let overlayImage = CIImage(cgImage: overlay)
            .transformed(by: CGAffineTransform(translationX: extent.minX, y: extent.minY))
        return kind.composite(overlay: overlayImage, over: source, extent: extent)
    }

    private func detectEyes(in source: CIImage, time: Double) -> EyePositions? {
        let extent = source.extent
        let scale = min(1, Self.maxAnalysisDimension / max(extent.width, extent.height))
        let scaled = source
            .transformed(by: CGAffineTransform(translationX: -extent.minX, y: -extent.minY))
            .transformed(by: CGAffineTransform(scaleX: scale, y: scale))

        guard let cgImage = ciContext.createCGImage(scaled, from: scaled.extent) else {
            return EyeEstimator.simulatorFallback(at: time)
        }

        do {
            return try FaceEyeDetector.detect(in: cgImage).face?.eyes
        } catch {
            // 模擬器上 Vision 推論失敗（Could not create inference context / err=-12914）時改用模擬眼睛。
            print("Export Vision failed: \(FaceEyeDetector.errorDescription(for: error))")
            return EyeEstimator.simulatorFallback(at: time)
        }
    }
}

// MARK: - 音效

enum WomenchiSounds {
    /// 優先 wo-men-chi；找不到時只保留原音。
    static var songURL: URL? {
        BundledSound.url(matching: ["wo-men-chi", "womenchi", "wo-men"])
    }
}

enum EyeLightningSounds {
    /// 優先 g-toilet-lasers；找不到時依序退回其他雷射／衝擊音效，全部找不到則只保留原音。
    static var lasersURL: URL? {
        BundledSound.url(matching: ["g-toilet-lasers", "g-toilet", "laser", "vine-boom"])
    }
}
