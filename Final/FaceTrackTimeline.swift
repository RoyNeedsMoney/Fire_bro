import AVFoundation
import CoreGraphics
import Foundation

/// 某一時間點、已經過整段影片後處理的眼睛位置與特效不透明度。
nonisolated struct FaceTrackFrame {
    /// Vision 正規化座標（左下原點）的雙眼；gaze 已扣除整段影片的拍攝角度基準。
    let eyes: EyePositions
    let opacity: CGFloat
    /// 分析影像的像素尺寸（用來在像素空間推算臉頰，避免直式影片長寬比把角度拉歪）。
    let imageSize: CGSize
    /// 下巴／嘴巴／鼻子相對雙眼的位置（已平滑）。
    var features: FaceFeatureOffsets = .typical

    var cheeks: CheekPositions {
        CheekEstimator.cheeks(eyes: eyes, imageSize: imageSize)
    }
}

/// 預先掃過整段影片（15 次/秒）建立的臉部時間軸，預覽與匯出共用同一份結果。
///
/// 逐幀即時偵測在側臉、仰頭、手遮臉時會：完全漏掉、或把雙眼縮到鼻樑（眼距只剩 1/3）。
/// 有了整段資料就能用前後文修正：
/// 1. 眼距離群剔除：與整段影片的典型眼距（已扣除轉頭的透視縮短）相比過小／過大就不採用，
///    改用前後可信樣本內插的眼距，雙眼中點仍沿用該格偵測值（中點在這些情況下仍準確）。
/// 2. 補洞：中間 ≤ 1.5 秒的空窗以前後內插補上；開頭／結尾的空窗沿用最近一筆有效值。
/// 3. 前後對稱的加權平均平滑，不會像單向平滑那樣落後。
/// 4. gaze 扣除整段影片 pitch 的中位數：仰拍時「正對鏡頭」不會被誤判成一直抬頭。
nonisolated final class FaceTrackTimeline: @unchecked Sendable {
    static let sampleRate = 15.0
    private static let maxAnalysisDimension: CGFloat = 960
    /// 中間空窗最多補多久（秒）。
    private static let maxInterpolatedGap = 1.5
    /// 開頭／結尾空窗最多沿用多久（秒）。
    private static let maxHeldEdgeGap = 1.6
    /// 出現／消失時的淡入淡出秒數。
    private static let fadeSeconds = 0.2
    /// 眼距（扣除轉頭縮短後）低於典型值的這個比例視為偵測崩潰。
    private static let minScaleRatio: CGFloat = 0.6
    private static let maxScaleRatio: CGFloat = 1.7

    /// 像素空間（y 向上）的單格姿態。
    private struct Pose {
        var mid: CGPoint
        var distance: CGFloat
        var angle: CGFloat
        var gaze: CGVector
        var features: FaceFeatureOffsets
    }

    private struct RawSample {
        var pose: Pose
        var boxWidth: CGFloat
        var isLandmark: Bool
    }

    let imageSize: CGSize
    private let poses: [Pose?]
    private let opacities: [CGFloat]

    private init(imageSize: CGSize, poses: [Pose?], opacities: [CGFloat]) {
        self.imageSize = imageSize
        self.poses = poses
        self.opacities = opacities
    }

    // MARK: 查詢

    /// 依影片時間取樣（相鄰兩格線性內插）。該時間沒有臉時回傳 nil。
    func frame(at time: Double) -> FaceTrackFrame? {
        guard !poses.isEmpty, time.isFinite, imageSize.width > 0, imageSize.height > 0 else { return nil }
        let position = max(0, time) * Self.sampleRate
        let lower = min(Int(position), poses.count - 1)
        let upper = min(lower + 1, poses.count - 1)
        let fraction = CGFloat(min(max(position - Double(lower), 0), 1))

        let pose: Pose
        switch (poses[lower], poses[upper]) {
        case let (a?, b?):
            pose = Self.interpolate(a, b, fraction)
        case let (a?, nil):
            pose = a
        case let (nil, b?):
            pose = b
        case (nil, nil):
            return nil
        }
        let opacity = opacities[lower] + (opacities[upper] - opacities[lower]) * fraction
        guard opacity > 0.001 else { return nil }

        let half = CGPoint(x: cos(pose.angle) * pose.distance / 2, y: sin(pose.angle) * pose.distance / 2)
        let eyes = EyePositions(
            left: CGPoint(x: (pose.mid.x - half.x) / imageSize.width, y: (pose.mid.y - half.y) / imageSize.height),
            right: CGPoint(x: (pose.mid.x + half.x) / imageSize.width, y: (pose.mid.y + half.y) / imageSize.height),
            gaze: pose.gaze
        )
        return FaceTrackFrame(eyes: eyes, opacity: opacity, imageSize: imageSize, features: pose.features)
    }

    // MARK: 分析

    /// 掃過整段影片建立時間軸。@concurrent：即使由 MainActor 呼叫也在背景執行，不卡畫面。
    @concurrent
    static func analyze(url: URL) async throws -> FaceTrackTimeline {
        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration).seconds
        guard duration.isFinite, duration > 0 else {
            return FaceTrackTimeline(imageSize: .zero, poses: [], opacities: [])
        }

        let count = Int(duration * sampleRate) + 1
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: maxAnalysisDimension, height: maxAnalysisDimension)
        let tolerance = CMTime(seconds: 0.5 / sampleRate, preferredTimescale: 600)
        generator.requestedTimeToleranceBefore = tolerance
        generator.requestedTimeToleranceAfter = tolerance

        let times = (0..<count).map { index in
            CMTime(seconds: min(Double(index) / sampleRate, duration), preferredTimescale: 600)
        }

        var raw = [RawSample?](repeating: nil, count: count)
        var imageSize = CGSize.zero
        for await result in generator.images(for: times) {
            let requested = result.requestedTime.seconds
            let index = min(max(Int((requested * sampleRate).rounded()), 0), count - 1)
            guard let image = try? result.image else { continue }
            let size = CGSize(width: image.width, height: image.height)
            imageSize = size
            raw[index] = detect(in: image, size: size, time: requested)
        }

        return build(raw: raw, imageSize: imageSize)
    }

    private static func detect(in image: CGImage, size: CGSize, time: Double) -> RawSample? {
        do {
            let outcome = try FaceEyeDetector.detect(in: image)
            guard let face = outcome.face else { return nil }
            return makeRaw(eyes: face.eyes, features: face.features, size: size, boxWidth: face.boundingBox.width * size.width, isLandmark: outcome.detectionMode == "Landmarks")
        } catch {
            // 模擬器上 Vision 推論失敗時改用模擬眼睛（實機回傳 nil）。
            guard let eyes = EyeEstimator.simulatorFallback(at: time) else { return nil }
            let distance = hypot((eyes.right.x - eyes.left.x) * size.width, (eyes.right.y - eyes.left.y) * size.height)
            return makeRaw(eyes: eyes, features: .typical, size: size, boxWidth: distance / 0.5, isLandmark: true)
        }
    }

    private static func makeRaw(eyes: EyePositions, features: FaceFeatureOffsets, size: CGSize, boxWidth: CGFloat, isLandmark: Bool) -> RawSample {
        var left = CGPoint(x: eyes.left.x * size.width, y: eyes.left.y * size.height)
        var right = CGPoint(x: eyes.right.x * size.width, y: eyes.right.y * size.height)
        if left.x > right.x { swap(&left, &right) }
        let pose = Pose(
            mid: CGPoint(x: (left.x + right.x) / 2, y: (left.y + right.y) / 2),
            distance: hypot(right.x - left.x, right.y - left.y),
            angle: atan2(right.y - left.y, right.x - left.x),
            gaze: eyes.gaze,
            features: features
        )
        return RawSample(pose: pose, boxWidth: boxWidth, isLandmark: isLandmark)
    }

    // MARK: 後處理

    private static func build(raw: [RawSample?], imageSize: CGSize) -> FaceTrackTimeline {
        let count = raw.count
        guard count > 0, raw.contains(where: { $0 != nil }) else {
            return FaceTrackTimeline(imageSize: imageSize, poses: [Pose?](repeating: nil, count: count), opacities: [CGFloat](repeating: 0, count: count))
        }

        // 轉頭時眼距在畫面上會縮短 cos(yaw)；先還原再比較。
        func yawCos(_ gaze: CGVector) -> CGFloat {
            max(0.35, sqrt(max(0, 1 - gaze.dx * gaze.dx)))
        }

        // 1. 眼距離群剔除：以 landmarks 樣本「還原後眼距」的第 75 百分位為典型值
        //    （偵測崩潰一定是眼距變小，用中位數會被大量崩潰樣本拉低）。
        let landmarkScales = raw.compactMap { sample -> CGFloat? in
            guard let sample, sample.isLandmark else { return nil }
            return sample.pose.distance / yawCos(sample.pose.gaze)
        }
        let allScales = raw.compactMap { $0.map { $0.pose.distance / yawCos($0.pose.gaze) } }
        let typicalScale = percentile(landmarkScales.count >= 3 ? landmarkScales : allScales, 0.75) ?? 1

        var poses: [Pose?] = raw.map { $0?.pose }
        var distanceIsValid = raw.map { sample -> Bool in
            guard let sample else { return false }
            let scale = sample.pose.distance / yawCos(sample.pose.gaze)
            return scale >= typicalScale * minScaleRatio && scale <= typicalScale * maxScaleRatio
        }
        if !distanceIsValid.contains(true) {
            // 沒有任何可信眼距時，全部視為可信（至少保留原始偵測）。
            distanceIsValid = raw.map { $0 != nil }
        }

        let validIndices = distanceIsValid.indices.filter { distanceIsValid[$0] }
        for index in poses.indices where poses[index] != nil && !distanceIsValid[index] {
            guard var pose = poses[index] else { continue }
            let before = validIndices.last { $0 < index }
            let after = validIndices.first { $0 > index }
            let replacement: (distance: CGFloat, angle: CGFloat)
            switch (before.flatMap { poses[$0] }, after.flatMap { poses[$0] }, before, after) {
            case let (a?, b?, i?, j?):
                let t = CGFloat(index - i) / CGFloat(j - i)
                replacement = (a.distance + (b.distance - a.distance) * t, lerpAngle(a.angle, b.angle, t))
            case let (a?, nil, _, _):
                replacement = (a.distance, a.angle)
            case let (nil, b?, _, _):
                replacement = (b.distance, b.angle)
            default:
                replacement = (pose.distance, pose.angle)
            }
            // 內插值仍不得低於典型眼距的 80%（扣除轉頭縮短），避免前後樣本本身也偏小。
            pose.distance = max(replacement.distance, typicalScale * 0.8 * yawCos(pose.gaze))
            pose.angle = replacement.angle
            poses[index] = pose
        }

        // 2. 補洞：中間短空窗內插；開頭／結尾空窗沿用最近一筆。
        let interpolateLimit = Int(maxInterpolatedGap * sampleRate)
        let holdLimit = Int(maxHeldEdgeGap * sampleRate)
        let present = poses.indices.filter { poses[$0] != nil }
        if let first = present.first, let last = present.last {
            if first > 0, first <= holdLimit, let pose = poses[first] {
                for index in 0..<first { poses[index] = pose }
            }
            if last < count - 1, count - 1 - last <= holdLimit, let pose = poses[last] {
                for index in (last + 1)..<count { poses[index] = pose }
            }
            for (i, j) in zip(present, present.dropFirst()) where j - i > 1 && j - i - 1 <= interpolateLimit {
                guard let a = poses[i], let b = poses[j] else { continue }
                for index in (i + 1)..<j {
                    poses[index] = interpolate(a, b, CGFloat(index - i) / CGFloat(j - i))
                }
            }
        }

        // 3. 前後對稱的加權平均（1-2-3-2-1），只在連續有臉的區段內平滑。
        let weights: [CGFloat] = [1, 2, 3, 2, 1]
        var smoothed = poses
        for index in poses.indices {
            guard let center = poses[index] else { continue }
            var sum = Pose(mid: .zero, distance: 0, angle: 0, gaze: .zero, features: .typical)
            var total: CGFloat = 0
            var featureItems: [(FaceFeatureOffsets, CGFloat)] = []
            for (offset, weight) in zip(-2...2, weights) {
                let neighbor = index + offset
                guard poses.indices.contains(neighbor), let pose = poses[neighbor] else { continue }
                sum.mid.x += pose.mid.x * weight
                sum.mid.y += pose.mid.y * weight
                sum.distance += pose.distance * weight
                // 角度以中心格為基準展開，避免 ±π 附近平均錯誤。
                sum.angle += (center.angle + wrappedDelta(pose.angle - center.angle)) * weight
                sum.gaze.dx += pose.gaze.dx * weight
                sum.gaze.dy += pose.gaze.dy * weight
                featureItems.append((pose.features, weight))
                total += weight
            }
            smoothed[index] = Pose(
                mid: CGPoint(x: sum.mid.x / total, y: sum.mid.y / total),
                distance: sum.distance / total,
                angle: sum.angle / total,
                gaze: CGVector(dx: sum.gaze.dx / total, dy: sum.gaze.dy / total),
                features: FaceFeatureOffsets.weightedAverage(featureItems)
            )
        }

        // 4. gaze 扣除整段影片 pitch 的中位數（拍攝角度基準）。
        let baselinePitch = median(smoothed.compactMap { $0?.gaze.dy }) ?? 0
        for index in smoothed.indices {
            smoothed[index]?.gaze.dy -= baselinePitch
        }

        // 5. 不透明度：距離最近的「無臉」樣本越遠越不透明（淡入淡出都在有臉區段內完成）。
        let absentTimes = smoothed.indices.filter { smoothed[$0] == nil }.map { Double($0) / sampleRate }
        let opacities = smoothed.indices.map { index -> CGFloat in
            guard smoothed[index] != nil else { return 0 }
            let time = Double(index) / sampleRate
            guard let nearest = absentTimes.map({ abs($0 - time) }).min() else { return 1 }
            return CGFloat(min(1, nearest / fadeSeconds))
        }

        return FaceTrackTimeline(imageSize: imageSize, poses: smoothed, opacities: opacities)
    }

    // MARK: Helpers

    private static func interpolate(_ a: Pose, _ b: Pose, _ t: CGFloat) -> Pose {
        Pose(
            mid: CGPoint(x: a.mid.x + (b.mid.x - a.mid.x) * t, y: a.mid.y + (b.mid.y - a.mid.y) * t),
            distance: a.distance + (b.distance - a.distance) * t,
            angle: lerpAngle(a.angle, b.angle, t),
            gaze: CGVector(dx: a.gaze.dx + (b.gaze.dx - a.gaze.dx) * t, dy: a.gaze.dy + (b.gaze.dy - a.gaze.dy) * t),
            features: a.features.interpolated(to: b.features, t)
        )
    }

    private static func lerpAngle(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat {
        a + wrappedDelta(b - a) * t
    }

    private static func wrappedDelta(_ delta: CGFloat) -> CGFloat {
        atan2(sin(delta), cos(delta))
    }

    private static func percentile(_ values: [CGFloat], _ fraction: CGFloat) -> CGFloat? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let index = min(sorted.count - 1, max(0, Int((CGFloat(sorted.count - 1) * fraction).rounded())))
        return sorted[index]
    }

    private static func median(_ values: [CGFloat]) -> CGFloat? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let middle = sorted.count / 2
        return sorted.count.isMultiple(of: 2) ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle]
    }
}

// MARK: - 快取（預覽與匯出共用同一次分析）

nonisolated enum FaceTrackCache {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var tasks: [URL: Task<FaceTrackTimeline?, Never>] = [:]

    /// 取得（必要時開始分析）影片的臉部時間軸；同一支影片只分析一次。分析失敗回傳 nil。
    static func timeline(for url: URL) async -> FaceTrackTimeline? {
        let task = lock.withLock { () -> Task<FaceTrackTimeline?, Never> in
            if let existing = tasks[url] { return existing }
            let created = Task<FaceTrackTimeline?, Never>(priority: .userInitiated) {
                do {
                    return try await FaceTrackTimeline.analyze(url: url)
                } catch {
                    print("Face timeline analysis failed: \(error.localizedDescription)")
                    return nil
                }
            }
            tasks[url] = created
            return created
        }
        return await task.value
    }
}
