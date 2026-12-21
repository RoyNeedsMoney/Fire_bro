import CoreGraphics
import CoreImage
import Foundation
import UIKit
import Vision

// MARK: - 臉部 / 眼睛 / 臉頰幾何

/// 雙眼中心，Vision 正規化座標（原點左下、0...1，以轉正後的影像為準）。
nonisolated struct EyePositions {
    let left: CGPoint
    let right: CGPoint
    /// 臉朝向的畫面方向（畫布座標、y 向下）：由 Vision 的 yaw / pitch 換算，長度越短代表越正對鏡頭。
    var gaze: CGVector = .zero
}

/// 一張臉的偵測結果：臉框、頭部傾斜角（roll）、雙眼中心與下巴／嘴巴／鼻子。
nonisolated struct FaceGeometry {
    let boundingBox: CGRect
    let roll: CGFloat
    let eyes: EyePositions
    /// landmarks 失敗時為典型比例。
    var features: FaceFeatureOffsets = .typical
}

// MARK: - 下巴 / 嘴巴 / 鼻子

/// 下巴、嘴巴、鼻子相對雙眼的位置。以「雙眼局部座標」儲存：
/// x（u）沿左眼 → 右眼、y（v）沿臉的下方，單位＝眼距，原點為雙眼中點。
/// 以眼睛為基準：時間軸修正雙眼後特徵點自動跟著正確；側臉、遮擋時也能回退典型比例。
nonisolated struct FaceFeatureOffsets {
    var noseBridge: CGPoint
    var noseTip: CGPoint
    var mouthCenter: CGPoint
    /// 嘴巴寬度（眼距倍數）。
    var mouthWidth: CGFloat
    var chin: CGPoint

    /// 一般成人正臉的比例（沒有 landmarks 時的保底）。
    static let typical = FaceFeatureOffsets(
        noseBridge: CGPoint(x: 0, y: 0.15),
        noseTip: CGPoint(x: 0, y: 0.72),
        mouthCenter: CGPoint(x: 0, y: 1.2),
        mouthWidth: 0.85,
        chin: CGPoint(x: 0, y: 1.9)
    )

    func interpolated(to other: FaceFeatureOffsets, _ t: CGFloat) -> FaceFeatureOffsets {
        func lerp(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t) }
        return FaceFeatureOffsets(
            noseBridge: lerp(noseBridge, other.noseBridge),
            noseTip: lerp(noseTip, other.noseTip),
            mouthCenter: lerp(mouthCenter, other.mouthCenter),
            mouthWidth: mouthWidth + (other.mouthWidth - mouthWidth) * t,
            chin: lerp(chin, other.chin)
        )
    }

    /// 加權平均（時間軸平滑用）。
    static func weightedAverage(_ items: [(FaceFeatureOffsets, CGFloat)]) -> FaceFeatureOffsets {
        let total = items.reduce(CGFloat(0)) { $0 + $1.1 }
        guard total > 0 else { return items.first?.0 ?? .typical }
        func average(_ keyPath: KeyPath<FaceFeatureOffsets, CGPoint>) -> CGPoint {
            let sum = items.reduce(CGPoint.zero) { CGPoint(x: $0.x + $1.0[keyPath: keyPath].x * $1.1, y: $0.y + $1.0[keyPath: keyPath].y * $1.1) }
            return CGPoint(x: sum.x / total, y: sum.y / total)
        }
        return FaceFeatureOffsets(
            noseBridge: average(\.noseBridge),
            noseTip: average(\.noseTip),
            mouthCenter: average(\.mouthCenter),
            mouthWidth: items.reduce(CGFloat(0)) { $0 + $1.0.mouthWidth * $1.1 } / total,
            chin: average(\.chin)
        )
    }
}

/// 把雙眼＋特徵點 offsets 換算成某個畫布的像素座標（y 向上，與 Core Image 相同）。
nonisolated struct FaceFeatureFrame {
    let left: CGPoint
    let right: CGPoint
    let eyeMid: CGPoint
    /// 左眼 → 右眼的單位向量（y 向上）。
    let axis: CGVector
    /// 臉的「下方」單位向量（y 向上座標，所以正臉時 dy < 0）。
    let down: CGVector
    let eyeDistance: CGFloat
    let noseBridge: CGPoint
    let noseTip: CGPoint
    let mouthCenter: CGPoint
    let mouthWidth: CGFloat
    let chin: CGPoint

    /// 臉的傾斜角（弧度，y 向上逆時針）。
    var roll: CGFloat { atan2(axis.dy, axis.dx) }

    init(eyes: EyePositions, features: FaceFeatureOffsets, size: CGSize) {
        var left = CGPoint(x: eyes.left.x * size.width, y: eyes.left.y * size.height)
        var right = CGPoint(x: eyes.right.x * size.width, y: eyes.right.y * size.height)
        if left.x > right.x { swap(&left, &right) }
        let length = hypot(right.x - left.x, right.y - left.y)
        let axis = length > 0.001 ? CGVector(dx: (right.x - left.x) / length, dy: (right.y - left.y) / length) : CGVector(dx: 1, dy: 0)
        let down = CGVector(dx: axis.dy, dy: -axis.dx)
        let distance = max(length, min(size.width, size.height) * 0.04)
        let mid = CGPoint(x: (left.x + right.x) / 2, y: (left.y + right.y) / 2)
        func place(_ p: CGPoint) -> CGPoint {
            CGPoint(
                x: mid.x + (axis.dx * p.x + down.dx * p.y) * distance,
                y: mid.y + (axis.dy * p.x + down.dy * p.y) * distance
            )
        }
        self.left = left
        self.right = right
        self.eyeMid = mid
        self.axis = axis
        self.down = down
        self.eyeDistance = distance
        self.noseBridge = place(features.noseBridge)
        self.noseTip = place(features.noseTip)
        self.mouthCenter = place(features.mouthCenter)
        self.mouthWidth = features.mouthWidth * distance
        self.chin = place(features.chin)
    }
}

nonisolated struct FaceDetectionOutcome {
    let faceCount: Int
    let face: FaceGeometry?
    let detectionMode: String
}

/// 左右臉頰中心（Vision 正規化座標）、腮紅半徑（以影像寬度正規化）與旋轉角（弧度，y 向上逆時針）。
nonisolated struct CheekPositions {
    let left: CGPoint
    let right: CGPoint
    let radius: CGFloat
    let angle: CGFloat

    /// 往 target 內插，用於平滑抖動。
    func blended(toward target: CheekPositions, factor: CGFloat) -> CheekPositions {
        func lerp(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * factor }
        func lerpPoint(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: lerp(a.x, b.x), y: lerp(a.y, b.y)) }
        return CheekPositions(
            left: lerpPoint(left, target.left),
            right: lerpPoint(right, target.right),
            radius: lerp(radius, target.radius),
            angle: lerp(angle, target.angle)
        )
    }
}

// MARK: - Vision 偵測（回放預覽與匯出共用）

/// 同步執行的人臉＋眼睛偵測。輸入必須是已轉正（.up）的影像。
/// 回放時由 EyeLandmarkAnalyzer 在背景佇列呼叫，匯出時由 RomanticLoveFrameProcessor 逐幀呼叫。
nonisolated enum FaceEyeDetector {
    /// Stage 1 臉框偵測失敗時會 throw（例如模擬器上的 err=-12914），呼叫端可改用模擬座標。
    static func detect(in cgImage: CGImage) throws -> FaceDetectionOutcome {
        // 影像經過等比縮放，長寬比與原始影格相同，可直接用來做像素空間的幾何計算。
        let orientedSize = CGSize(width: cgImage.width, height: cgImage.height)
        let handler = VNImageRequestHandler(cgImage: cgImage, orientation: .up)

        // Stage 1: face rectangles. This detector only needs the overall
        // face shape, so it is far more robust to glasses and small/narrow
        // eyes than the landmark model.
        let faceRequest = VNDetectFaceRectanglesRequest()
        // Revision 3 提供連續的 yaw / pitch（landmarks 的 yaw 只有 ±45° 級距），用來決定眼睛光柱的方向。
        if VNDetectFaceRectanglesRequest.supportedRevisions.contains(VNDetectFaceRectanglesRequestRevision3) {
            faceRequest.revision = VNDetectFaceRectanglesRequestRevision3
        }
        preferCPUOnSimulator(faceRequest)
        try handler.perform([faceRequest])

        let faces = faceRequest.results ?? []
        // Track the largest (closest) face rather than an arbitrary first result.
        guard let face = faces.max(by: { lhs, rhs in
            lhs.boundingBox.width * lhs.boundingBox.height
                < rhs.boundingBox.width * rhs.boundingBox.height
        }) else {
            return FaceDetectionOutcome(faceCount: 0, face: nil, detectionMode: "No face")
        }

        // Stage 2: landmarks on that specific face. Passing the face in
        // lets Vision crop to it, so a small face still gets full detail.
        let landmarksRequest = VNDetectFaceLandmarksRequest()
        if VNDetectFaceLandmarksRequest.supportedRevisions.contains(VNDetectFaceLandmarksRequestRevision3) {
            landmarksRequest.revision = VNDetectFaceLandmarksRequestRevision3
        }
        landmarksRequest.inputFaceObservations = [face]
        preferCPUOnSimulator(landmarksRequest)

        var landmarkFace: VNFaceObservation?
        do {
            try handler.perform([landmarksRequest])
            landmarkFace = landmarksRequest.results?.first
        } catch {
            print("Vision landmarks failed: \(errorDescription(for: error))")
        }

        let observation = landmarkFace ?? face
        let roll = CGFloat(observation.roll?.doubleValue ?? 0)
        let gaze = gazeDirection(for: face)

        if let landmarkFace,
           var eyes = landmarkEyes(for: landmarkFace, orientedSize: orientedSize) {
            eyes.gaze = gaze
            return FaceDetectionOutcome(
                faceCount: faces.count,
                face: FaceGeometry(
                    boundingBox: landmarkFace.boundingBox,
                    roll: roll,
                    eyes: eyes,
                    features: landmarkFeatures(for: landmarkFace, eyes: eyes, orientedSize: orientedSize)
                ),
                detectionMode: "Landmarks"
            )
        }

        // Stage 3: landmarks missing or implausible (glare on glasses,
        // eyes read as closed). Estimate from face proportions instead
        // so the rings still follow the face.
        var estimated = estimatedEyes(for: observation, orientedSize: orientedSize)
        estimated.gaze = gaze
        return FaceDetectionOutcome(
            faceCount: faces.count,
            face: FaceGeometry(
                boundingBox: observation.boundingBox,
                roll: roll,
                eyes: estimated
            ),
            detectionMode: "Face box estimate"
        )
    }

    /// 由臉框偵測的 yaw / pitch 換算臉朝向的畫面方向（畫布座標、y 向下）。
    /// 以 test.MOV 實測：臉朝畫面左側時 yaw < 0，仰頭（由下往上拍）時 pitch < 0。
    private static func gazeDirection(for face: VNFaceObservation) -> CGVector {
        let yaw = face.yaw?.doubleValue ?? 0
        let pitch = face.pitch?.doubleValue ?? 0
        return CGVector(dx: sin(yaw), dy: sin(pitch))
    }

    static func errorDescription(for error: Error) -> String {
        let nsError = error as NSError
        return "domain=\(nsError.domain), code=\(nsError.code), description=\(nsError.localizedDescription)"
    }

    /// The simulator has no Neural Engine/GPU inference context for Vision, so
    /// requests fail unless explicitly pinned to the CPU. Devices keep the default.
    private static func preferCPUOnSimulator(_ request: VNRequest) {
#if targetEnvironment(simulator)
        guard let stageDevices = try? request.supportedComputeStageDevices else { return }
        for (stage, devices) in stageDevices {
            if let cpuDevice = devices.first(where: { device in
                if case .cpu = device { return true }
                return false
            }) {
                request.setComputeDevice(cpuDevice, for: stage)
            }
        }
#endif
    }

    /// Eye centres from landmarks, or nil when the result looks implausible.
    ///
    /// The eye *contour* centre is the primary signal. Pupil points are
    /// documented as unreliable when the eye looks closed — which is how small
    /// eyes and lens glare often read — so a pupil is only blended in when it
    /// actually falls inside its eye contour.
    private static func landmarkEyes(for face: VNFaceObservation, orientedSize: CGSize) -> EyePositions? {
        guard let landmarks = face.landmarks,
              let leftContour = landmarks.leftEye,
              let rightContour = landmarks.rightEye,
              let left = eyeCenter(contour: leftContour, pupil: landmarks.leftPupil, face: face.boundingBox),
              let right = eyeCenter(contour: rightContour, pupil: landmarks.rightPupil, face: face.boundingBox) else {
            return nil
        }

        // Sanity checks in pixel space: both eyes inside the (slightly grown)
        // face box, and a believable distance apart relative to face width.
        let faceBox = face.boundingBox.insetBy(
            dx: -face.boundingBox.width * 0.1,
            dy: -face.boundingBox.height * 0.1
        )
        guard faceBox.contains(left), faceBox.contains(right) else { return nil }

        let faceWidthPixels = face.boundingBox.width * orientedSize.width
        let eyeDistancePixels = hypot(
            (left.x - right.x) * orientedSize.width,
            (left.y - right.y) * orientedSize.height
        )
        guard faceWidthPixels > 0,
              (0.2...0.75).contains(eyeDistancePixels / faceWidthPixels) else {
            return nil
        }

        return EyePositions(left: left, right: right)
    }

    /// 由 landmarks 推算下巴、嘴巴、鼻子的雙眼局部座標；每一項數值不合理時個別回退典型比例。
    private static func landmarkFeatures(
        for face: VNFaceObservation,
        eyes: EyePositions,
        orientedSize: CGSize
    ) -> FaceFeatureOffsets {
        let typical = FaceFeatureOffsets.typical
        guard let landmarks = face.landmarks else { return typical }

        // 與 FaceFeatureFrame 相同的局部座標系（像素空間、y 向上，左眼在畫面左側）。
        var left = CGPoint(x: eyes.left.x * orientedSize.width, y: eyes.left.y * orientedSize.height)
        var right = CGPoint(x: eyes.right.x * orientedSize.width, y: eyes.right.y * orientedSize.height)
        if left.x > right.x { swap(&left, &right) }
        let distance = hypot(right.x - left.x, right.y - left.y)
        guard distance > 1 else { return typical }
        let axis = CGVector(dx: (right.x - left.x) / distance, dy: (right.y - left.y) / distance)
        let down = CGVector(dx: axis.dy, dy: -axis.dx)
        let mid = CGPoint(x: (left.x + right.x) / 2, y: (left.y + right.y) / 2)

        func localPoints(_ region: VNFaceLandmarkRegion2D?) -> [CGPoint] {
            guard let region else { return [] }
            return region.normalizedPoints.map { normalized in
                let image = imagePoint(normalized, in: face.boundingBox)
                let pixel = CGPoint(x: image.x * orientedSize.width - mid.x, y: image.y * orientedSize.height - mid.y)
                return CGPoint(
                    x: (pixel.x * axis.dx + pixel.y * axis.dy) / distance,
                    y: (pixel.x * down.dx + pixel.y * down.dy) / distance
                )
            }
        }
        func average(_ points: some Collection<CGPoint>) -> CGPoint? {
            guard !points.isEmpty else { return nil }
            let sum = points.reduce(CGPoint.zero) { CGPoint(x: $0.x + $1.x, y: $0.y + $1.y) }
            return CGPoint(x: sum.x / CGFloat(points.count), y: sum.y / CGFloat(points.count))
        }
        func valid(_ point: CGPoint?, v range: ClosedRange<CGFloat>) -> CGPoint? {
            guard let point, range.contains(point.y), abs(point.x) < 0.9 else { return nil }
            return point
        }

        var result = typical
        // 下巴：臉輪廓最「下方」的 3 個點平均。
        let contour = localPoints(landmarks.faceContour).sorted { $0.y > $1.y }
        if let chin = valid(average(contour.prefix(3)), v: 0.9...3.0) {
            result.chin = chin
        }
        // 嘴巴：外唇輪廓的外接框中心與寬度。
        let lips = localPoints(landmarks.outerLips)
        if let minX = lips.map(\.x).min(), let maxX = lips.map(\.x).max(),
           let minY = lips.map(\.y).min(), let maxY = lips.map(\.y).max(),
           let mouth = valid(CGPoint(x: (minX + maxX) / 2, y: (minY + maxY) / 2), v: 0.4...2.0),
           (0.35...1.6).contains(maxX - minX) {
            result.mouthCenter = mouth
            result.mouthWidth = maxX - minX
        }
        let hasMouth = result.mouthCenter.y != typical.mouthCenter.y
        // 鼻子：鼻子＋鼻樑點中最下方為鼻尖、鼻樑最上方為鼻根。
        let nose = localPoints(landmarks.nose) + localPoints(landmarks.noseCrest)
        if let tip = valid(average(nose.sorted { $0.y > $1.y }.prefix(2)), v: 0.25...1.3) {
            result.noseTip = tip
        }
        if let bridge = valid(localPoints(landmarks.noseCrest).min { $0.y < $1.y }, v: -0.3...0.6) {
            result.noseBridge = bridge
        }
        // 由下往上拍時臉在畫面上被壓扁，典型比例的嘴巴會落在下巴附近；嘴巴偵測失敗時改用鼻尖與下巴之間推算。
        if !hasMouth || result.mouthCenter.y <= result.noseTip.y || result.mouthCenter.y >= result.chin.y {
            let t: CGFloat = 0.45
            result.mouthCenter = CGPoint(
                x: result.noseTip.x + (result.chin.x - result.noseTip.x) * t,
                y: result.noseTip.y + (result.chin.y - result.noseTip.y) * t
            )
        }
        // 順序保護：鼻尖在下巴上方。
        if result.noseTip.y >= result.chin.y {
            result = typical
        }
        return result
    }

    /// Returns an eye centre in image-normalized coordinates.
    private static func eyeCenter(
        contour: VNFaceLandmarkRegion2D,
        pupil: VNFaceLandmarkRegion2D?,
        face: CGRect
    ) -> CGPoint? {
        let contourPoints = contour.normalizedPoints.map { imagePoint($0, in: face) }
        guard !contourPoints.isEmpty else { return nil }

        let xs = contourPoints.map(\.x)
        let ys = contourPoints.map(\.y)
        guard let minX = xs.min(), let maxX = xs.max(),
              let minY = ys.min(), let maxY = ys.max() else { return nil }

        // Centre of the contour's bounding box: steadier than the point average
        // when one edge of the contour is noisy (e.g. a glasses frame edge).
        let contourCenter = CGPoint(x: (minX + maxX) / 2, y: (minY + maxY) / 2)

        guard let pupilPoint = pupil?.normalizedPoints.first.map({ imagePoint($0, in: face) }) else {
            return contourCenter
        }

        // Narrow eyes produce a flat contour, so allow vertical slack.
        let eyeBounds = CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
            .insetBy(dx: -(maxX - minX) * 0.15, dy: -max(maxY - minY, (maxX - minX) * 0.3))
        guard eyeBounds.contains(pupilPoint) else { return contourCenter }

        return CGPoint(
            x: (contourCenter.x + pupilPoint.x) / 2,
            y: (contourCenter.y + pupilPoint.y) / 2
        )
    }

    private static func imagePoint(_ point: CGPoint, in face: CGRect) -> CGPoint {
        CGPoint(x: face.minX + point.x * face.width, y: face.minY + point.y * face.height)
    }

    /// Estimates eye positions from typical face proportions, rotated by the
    /// face's roll so the rings stay aligned when the head tilts.
    private static func estimatedEyes(for face: VNFaceObservation, orientedSize: CGSize) -> EyePositions {
        let box = face.boundingBox
        let width = box.width * orientedSize.width
        let height = box.height * orientedSize.height
        let center = CGPoint(x: box.midX * orientedSize.width, y: box.midY * orientedSize.height)
        let roll = CGFloat(face.roll?.doubleValue ?? 0)
        // 側臉時兩眼在畫面上的距離會縮短 cos(yaw)，否則遠側眼睛會被估到鼻尖外的空中。
        let yawScale = CGFloat(max(0.35, cos(face.yaw?.doubleValue ?? 0)))

        func eye(dx: CGFloat) -> CGPoint {
            // Eyes sit ~21% of face width from centre, ~13% of height above it
            // (Vision's coordinate space has y pointing up).
            let offsetX = dx * width * yawScale
            let offsetY = 0.13 * height
            let rotatedX = offsetX * cos(roll) - offsetY * sin(roll)
            let rotatedY = offsetX * sin(roll) + offsetY * cos(roll)
            return CGPoint(
                x: (center.x + rotatedX) / orientedSize.width,
                y: (center.y + rotatedY) / orientedSize.height
            )
        }

        return EyePositions(left: eye(dx: -0.21), right: eye(dx: 0.21))
    }
}

// MARK: - 臉頰推算

nonisolated enum CheekEstimator {
    /// 由雙眼推算左右臉頰：沿雙眼連線往外約 0.21 個眼距、往下約 0.47 個眼距，腮紅半徑約 0.44 個眼距。
    /// 只用眼睛而不用臉框：仰頭／側臉時 Vision 的臉框會縮小變形，眼距（經時間軸修正後）較可靠。
    /// 計算在像素空間進行，避免直式影片的長寬比把角度拉歪。
    static func cheeks(eyes: EyePositions, imageSize: CGSize) -> CheekPositions {
        let width = max(imageSize.width, 1)
        let height = max(imageSize.height, 1)

        var leftEye = CGPoint(x: eyes.left.x * width, y: eyes.left.y * height)
        var rightEye = CGPoint(x: eyes.right.x * width, y: eyes.right.y * height)
        // 確保 leftEye 在畫面左側，這樣「往下」的垂直向量方向才固定。
        if leftEye.x > rightEye.x { swap(&leftEye, &rightEye) }

        var axis = CGPoint(x: rightEye.x - leftEye.x, y: rightEye.y - leftEye.y)
        let eyeDistance = max(hypot(axis.x, axis.y), min(width, height) * 0.04)
        axis = hypot(axis.x, axis.y) > 0.0001
            ? CGPoint(x: axis.x / hypot(axis.x, axis.y), y: axis.y / hypot(axis.x, axis.y))
            : CGPoint(x: 1, y: 0)
        // Vision 座標 y 向上：axis 順時針轉 90° 即為臉的「下方」。
        let down = CGPoint(x: axis.y, y: -axis.x)

        // 比例以 test.MOV 正臉（3.0s）原本校正好的位置換算成眼距倍率。
        let outward = 0.21 * eyeDistance
        let drop = 0.47 * eyeDistance

        let leftCheek = CGPoint(
            x: leftEye.x - axis.x * outward + down.x * drop,
            y: leftEye.y - axis.y * outward + down.y * drop
        )
        let rightCheek = CGPoint(
            x: rightEye.x + axis.x * outward + down.x * drop,
            y: rightEye.y + axis.y * outward + down.y * drop
        )

        return CheekPositions(
            left: CGPoint(x: leftCheek.x / width, y: leftCheek.y / height),
            right: CGPoint(x: rightCheek.x / width, y: rightCheek.y / height),
            radius: eyeDistance * 0.44 / width,
            angle: atan2(axis.y, axis.x)
        )
    }

    static func cheeks(for face: FaceGeometry, imageSize: CGSize) -> CheekPositions {
        cheeks(eyes: face.eyes, imageSize: imageSize)
    }

    /// 模擬器保底用的「假臉頰」：位於直式畫面中上方，輕微左右擺動讓預覽有動態感。
    static func simulated(at time: Double) -> CheekPositions {
        let sway = CGFloat(sin(time * 1.2)) * 0.015
        let bob = CGFloat(sin(time * 0.9)) * 0.01
        return CheekPositions(
            left: CGPoint(x: 0.36 + sway, y: 0.48 + bob),
            right: CGPoint(x: 0.64 + sway, y: 0.48 + bob),
            radius: 0.085,
            angle: CGFloat(sin(time * 0.7)) * 0.08
        )
    }

    /// Vision 推論失敗時的保底：模擬器回傳模擬臉頰，實機回傳 nil（腮紅淡出）。
    static func simulatorFallback(at time: Double) -> CheekPositions? {
#if targetEnvironment(simulator)
        simulated(at: time)
#else
        nil
#endif
    }
}

// MARK: - 偵測結果平滑 / 淡入淡出（腮紅與眼睛特效共用）

/// 可被平滑追蹤的偵測結果（臉頰、眼睛…）。
nonisolated protocol SmoothTrackable {
    /// 用來判斷「跳太遠就直接跳過去」的參考點。
    var anchor: CGPoint { get }
    func blended(toward target: Self, factor: CGFloat) -> Self
}

extension CheekPositions: SmoothTrackable {
    nonisolated var anchor: CGPoint { left }
}

/// 把離散的偵測結果轉成平滑的位置與不透明度。
/// 預覽（每個 display link）與匯出（每一影格）都用同一套參數，結果一致。
nonisolated final class SmoothedFeatureTracker<Value: SmoothTrackable> {
    private static var holdSeconds: Double { 0.4 }
    private static var fadeInSeconds: Double { 0.25 }
    private static var fadeOutSeconds: Double { 0.45 }
    private static var snapDistance: CGFloat { 0.15 }

    private(set) var value: Value?
    private(set) var opacity: CGFloat = 0

    private var target: Value?
    private var targetTime: Double?
    private var lastAdvanceTime: Double?

    func reset() {
        value = nil
        opacity = 0
        target = nil
        targetTime = nil
        lastAdvanceTime = nil
    }

    /// 記錄一次偵測；nil 代表這次沒偵測到（短暫保留上一筆，超過 holdSeconds 才淡出）。
    func submit(_ detected: Value?, at time: Double) {
        guard let detected else { return }
        target = detected
        targetTime = time
    }

    func advance(to time: Double) {
        var deltaTime = lastAdvanceTime.map { time - $0 } ?? 0
        if deltaTime < 0 {
            // 倒帶 / seek：不做淡入淡出，直接以新的偵測為準。
            deltaTime = 0
            if let targetTime, targetTime > time { target = nil }
        }
        deltaTime = min(deltaTime, 0.2)
        lastAdvanceTime = time

        let hasFreshTarget = targetTime.map { abs(time - $0) <= Self.holdSeconds } ?? false
        if hasFreshTarget, let target {
            if let current = value,
               hypot(current.anchor.x - target.anchor.x, current.anchor.y - target.anchor.y) < Self.snapDistance {
                value = current.blended(toward: target, factor: min(1, CGFloat(deltaTime) * 12))
            } else {
                value = target
            }
            opacity = min(1, opacity + CGFloat(deltaTime / Self.fadeInSeconds))
        } else {
            opacity = max(0, opacity - CGFloat(deltaTime / Self.fadeOutSeconds))
            if opacity <= 0 { value = nil }
        }
    }
}

typealias BlushTracker = SmoothedFeatureTracker<CheekPositions>

extension SmoothedFeatureTracker where Value == CheekPositions {
    nonisolated var cheeks: CheekPositions? { value }
}

// MARK: - 繪製（預覽與匯出共用）

/// 浪漫戀愛特效的唯一繪製邏輯：邊緣粉紅暈影 → 臉頰腮紅 → 往上飄的粉紅泡泡 → 從臉旁飄出的愛心 → 底部湧入的肥皂泡沫帶。
/// 整體粉嫩色調改由 StyleColorGrade.romantic 直接對影格調色（不再蓋半透明色塊，暗部不會被抬灰）。
/// 所有尺寸都相對於影片畫面大小，且泡泡位置只由「影片時間」決定，
/// 因此回放預覽與匯出燒錄的畫面會一致。
nonisolated enum RomanticLoveRenderer {
    private static let bubbleCount = 56
    private static let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

    private struct RGBA {
        let r: CGFloat
        let g: CGFloat
        let b: CGFloat
        let a: CGFloat

        func with(alpha: CGFloat) -> RGBA { RGBA(r: r, g: g, b: b, a: alpha) }
    }

    private static let bubblePalette = [
        RGBA(r: 1.0, g: 0.45, b: 0.70, a: 1),
        RGBA(r: 1.0, g: 0.72, b: 0.85, a: 1),
        RGBA(r: 1.0, g: 0.88, b: 0.94, a: 1),
        RGBA(r: 0.98, g: 0.60, b: 0.82, a: 1)
    ]

    /// 在 canvas（影片畫面所在的矩形）內繪製。context 必須是左上為原點（UIKit 慣例）。
    static func draw(in context: CGContext, canvas: CGRect, time: Double, cheeks: CheekPositions?, blushOpacity: CGFloat) {
        guard canvas.width > 1, canvas.height > 1 else { return }
        context.saveGState()
        defer { context.restoreGState() }
        context.clip(to: canvas)

        drawCellophaneTint(in: context, canvas: canvas)
        if let cheeks, blushOpacity > 0.001 {
            drawBlush(in: context, canvas: canvas, cheeks: cheeks, opacity: blushOpacity)
        }
        drawBubbles(
            in: context,
            canvas: canvas,
            time: max(time, 0),
            faceZone: faceClearZone(canvas: canvas, cheeks: cheeks, presence: blushOpacity)
        )
        drawHearts(in: context, canvas: canvas, time: max(time, 0), cheeks: cheeks, presence: blushOpacity)
        drawFoamBubbles(in: context, canvas: canvas, time: max(time, 0))
    }

    /// 匯出用：產生與影格同尺寸的透明疊圖。
    static func makeOverlayImage(size: CGSize, time: Double, cheeks: CheekPositions?, blushOpacity: CGFloat) -> CGImage? {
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
        // CGBitmapContext 原點在左下，翻轉成左上以共用 draw(in:)。
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        draw(
            in: context,
            canvas: CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height)),
            time: time,
            cheeks: cheeks,
            blushOpacity: blushOpacity
        )
        return context.makeImage()
    }

    // MARK: 玻璃紙色調

    private static func drawCellophaneTint(in context: CGContext, canvas: CGRect) {
        // 只在四周留一圈淡淡的粉紅暈影；整體色調交給 StyleColorGrade.romantic。
        let center = CGPoint(x: canvas.midX, y: canvas.midY)
        if let vignette = gradient([
            (0, RGBA(r: 1.0, g: 0.45, b: 0.70, a: 0)),
            (1, RGBA(r: 1.0, g: 0.40, b: 0.66, a: 0.18))
        ]) {
            context.drawRadialGradient(
                vignette,
                startCenter: center,
                startRadius: min(canvas.width, canvas.height) * 0.45,
                endCenter: center,
                endRadius: hypot(canvas.width, canvas.height) / 2,
                options: [.drawsAfterEndLocation]
            )
        }
    }

    // MARK: 腮紅

    private static func drawBlush(in context: CGContext, canvas: CGRect, cheeks: CheekPositions, opacity: CGFloat) {
        guard let blush = gradient([
            (0, RGBA(r: 1.0, g: 0.36, b: 0.52, a: 0.55 * opacity)),
            (0.5, RGBA(r: 1.0, g: 0.45, b: 0.60, a: 0.30 * opacity)),
            (1, RGBA(r: 1.0, g: 0.55, b: 0.68, a: 0))
        ]) else { return }

        let radius = max(cheeks.radius * canvas.width, 1)
        for cheek in [cheeks.left, cheeks.right] {
            // Vision 座標（左下原點）→ 畫布座標（左上原點）
            let point = CGPoint(
                x: canvas.minX + cheek.x * canvas.width,
                y: canvas.minY + (1 - cheek.y) * canvas.height
            )
            context.saveGState()
            context.translateBy(x: point.x, y: point.y)
            // y 軸翻轉後，Vision 的逆時針角度要取負號。
            context.rotate(by: -cheeks.angle)
            context.scaleBy(x: 1.3, y: 0.9)
            context.drawRadialGradient(
                blush,
                startCenter: .zero,
                startRadius: 0,
                endCenter: .zero,
                endRadius: radius,
                options: []
            )
            context.restoreGState()
        }
    }

    // MARK: 泡泡

    /// 臉部保留區：以兩側臉頰推算臉的中心與大小（畫布座標）。presence 為偵測的淡入淡出程度（0...1）。
    private struct FaceClearZone {
        let center: CGPoint
        let radiusX: CGFloat
        let radiusY: CGFloat
        let presence: CGFloat
    }

    /// 由臉頰位置推算臉部保留區；沒有偵測到臉時回傳 nil（泡泡維持原本分布與強度）。
    private static func faceClearZone(canvas: CGRect, cheeks: CheekPositions?, presence: CGFloat) -> FaceClearZone? {
        guard let cheeks, presence > 0.001 else { return nil }
        // Vision 座標（左下原點）→ 畫布座標（左上原點）
        func point(_ p: CGPoint) -> CGPoint {
            CGPoint(x: canvas.minX + p.x * canvas.width, y: canvas.minY + (1 - p.y) * canvas.height)
        }
        let left = point(cheeks.left)
        let right = point(cheeks.right)
        let span = max(hypot(right.x - left.x, right.y - left.y), canvas.width * 0.08)
        // 臉頰中點往上約 0.3 個臉頰距離，大致是眼睛與鼻子之間的臉部中心。
        let center = CGPoint(x: (left.x + right.x) / 2, y: (left.y + right.y) / 2 - span * 0.3)
        return FaceClearZone(center: center, radiusX: span * 1.05, radiusY: span * 1.4, presence: min(presence, 1))
    }

    /// 泡泡經過臉部保留區時的透明度倍率：中心降到 25%，外圍平滑恢復，避免五官被完全遮住。
    private static func faceClearance(at point: CGPoint, zone: FaceClearZone?) -> CGFloat {
        guard let zone else { return 1 }
        let dx = (point.x - zone.center.x) / zone.radiusX
        let dy = (point.y - zone.center.y) / zone.radiusY
        let distance = sqrt(dx * dx + dy * dy)
        // distance <= 0.7：完全在臉內；>= 1.15：不受影響；中間 smoothstep 過渡。
        let t = min(max((distance - 0.7) / 0.45, 0), 1)
        let outside = t * t * (3 - 2 * t)
        let minimum: CGFloat = 0.25
        let inside = minimum + (1 - minimum) * outside
        return 1 - (1 - inside) * zone.presence
    }

    private static func drawBubbles(in context: CGContext, canvas: CGRect, time: Double, faceZone: FaceClearZone?) {
        let unit = min(canvas.width, canvas.height)

        for index in 0..<bubbleCount {
            let speed = 0.07 + 0.11 * noise(index, 1)
            let progress = (time * speed + noise(index, 2)).truncatingRemainder(dividingBy: 1)

            // 從畫面下方外側往上飄到上方外側，並左右輕晃。
            let wobble = sin(time * (0.8 + noise(index, 4)) + noise(index, 5) * 2 * .pi) * 0.03
            let x = canvas.minX + canvas.width * CGFloat(noise(index, 3) + wobble)
            let y = canvas.minY + canvas.height * CGFloat(1.08 - progress * 1.16)

            let sizeSeed = noise(index, 6)
            let radius = unit * CGFloat(0.012 + 0.05 * sizeSeed * sizeSeed)

            // 進出畫面時淡入淡出。
            let edgeFade = min(1, progress / 0.1, (1 - progress) / 0.15)
            let center = CGPoint(x: x, y: y)
            let alpha = CGFloat((0.35 + 0.5 * noise(index, 7)) * max(edgeFade, 0)) * faceClearance(at: center, zone: faceZone)
            guard alpha > 0.01 else { continue }

            let color = bubblePalette[Int(noise(index, 8) * Double(bubblePalette.count)) % bubblePalette.count]

            if noise(index, 9) < 0.35 {
                // 柔光光點（bokeh）
                if let glow = gradient([
                    (0, color.with(alpha: alpha * 0.55)),
                    (0.5, color.with(alpha: alpha * 0.22)),
                    (1, color.with(alpha: 0))
                ]) {
                    context.drawRadialGradient(
                        glow, startCenter: center, startRadius: 0,
                        endCenter: center, endRadius: radius * 1.6, options: []
                    )
                }
            } else {
                // 透明泡泡：中心淡、邊緣亮，再加上左上高光。
                if let body = gradient([
                    (0, color.with(alpha: alpha * 0.08)),
                    (0.7, color.with(alpha: alpha * 0.22)),
                    (0.92, color.with(alpha: alpha * 0.65)),
                    (1, color.with(alpha: 0))
                ]) {
                    context.drawRadialGradient(
                        body, startCenter: center, startRadius: 0,
                        endCenter: center, endRadius: radius, options: []
                    )
                }
                let highlightCenter = CGPoint(x: center.x - radius * 0.35, y: center.y - radius * 0.38)
                if let highlight = gradient([
                    (0, RGBA(r: 1, g: 1, b: 1, a: alpha * 0.9)),
                    (1, RGBA(r: 1, g: 1, b: 1, a: 0))
                ]) {
                    context.drawRadialGradient(
                        highlight, startCenter: highlightCenter, startRadius: 0,
                        endCenter: highlightCenter, endRadius: radius * 0.32, options: []
                    )
                }
            }
        }
    }

    // MARK: 愛心

    private static let heartCount = 16

    /// 從臉的兩側（沒偵測到臉時從畫面下方）往上飄的愛心，位置只由影片時間與臉頰位置決定。
    private static func drawHearts(in context: CGContext, canvas: CGRect, time: Double, cheeks: CheekPositions?, presence: CGFloat) {
        let unit = min(canvas.width, canvas.height)
        func point(_ p: CGPoint) -> CGPoint {
            CGPoint(x: canvas.minX + p.x * canvas.width, y: canvas.minY + (1 - p.y) * canvas.height)
        }
        let face: (left: CGPoint, right: CGPoint, span: CGFloat)? = cheeks.map {
            let left = point($0.left)
            let right = point($0.right)
            return (left, right, max(hypot(right.x - left.x, right.y - left.y), unit * 0.1))
        }

        for index in 0..<heartCount {
            let period = 2.4 + 1.4 * noise(index, 31)
            let phase = (time / period + noise(index, 32)).truncatingRemainder(dividingBy: 1)
            let isLeft = index.isMultiple(of: 2)

            let origin: CGPoint
            var alphaScale: CGFloat = 1
            if let face, presence > 0.01 {
                // 臉頰外側稍微往外的位置冒出來
                let base = isLeft ? face.left : face.right
                let outward: CGFloat = isLeft ? -1 : 1
                origin = CGPoint(
                    x: base.x + outward * face.span * CGFloat(0.35 + 0.35 * noise(index, 33)),
                    y: base.y + face.span * CGFloat(noise(index, 35) * 0.3)
                )
                alphaScale = presence
            } else {
                origin = CGPoint(
                    x: canvas.minX + canvas.width * CGFloat(0.08 + 0.84 * noise(index, 33)),
                    y: canvas.maxY - canvas.height * 0.12
                )
            }

            let rise = CGFloat(phase) * canvas.height * 0.32
            let sway = CGFloat(sin(time * (1.5 + noise(index, 36)) + noise(index, 37) * 6)) * unit * 0.025
            let center = CGPoint(x: origin.x + sway + (isLeft ? -1 : 1) * CGFloat(phase) * unit * 0.06, y: origin.y - rise)
            // 冒出時從小彈到原尺寸，飄到頂端淡出
            let pop = min(1, CGFloat(phase) * 6)
            let size = unit * CGFloat(0.045 + 0.04 * noise(index, 34)) * (0.4 + 0.6 * pop)
            let alpha = CGFloat(sin(phase * .pi)).squareRoot() * 0.95 * alphaScale
            guard alpha > 0.02 else { continue }
            let rotation = CGFloat(sin(time * 2.2 + Double(index))) * 0.3
            drawHeart(in: context, center: center, size: size, rotation: rotation, alpha: alpha, tone: noise(index, 38))
        }
    }

    /// 尖端朝下的愛心：粉紅→桃紅漸層、白色描邊與左上高光。
    private static func drawHeart(in context: CGContext, center: CGPoint, size s: CGFloat, rotation: CGFloat, alpha: CGFloat, tone: Double) {
        guard s > 1 else { return }
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 0, y: s * 0.32))
        path.addCurve(to: CGPoint(x: -s * 0.5, y: -s * 0.12), control1: CGPoint(x: -s * 0.12, y: s * 0.2), control2: CGPoint(x: -s * 0.5, y: s * 0.06))
        path.addCurve(to: CGPoint(x: 0, y: -s * 0.24), control1: CGPoint(x: -s * 0.5, y: -s * 0.44), control2: CGPoint(x: -s * 0.08, y: -s * 0.46))
        path.addCurve(to: CGPoint(x: s * 0.5, y: -s * 0.12), control1: CGPoint(x: s * 0.08, y: -s * 0.46), control2: CGPoint(x: s * 0.5, y: -s * 0.44))
        path.addCurve(to: CGPoint(x: 0, y: s * 0.32), control1: CGPoint(x: s * 0.5, y: s * 0.06), control2: CGPoint(x: s * 0.12, y: s * 0.2))
        path.closeSubpath()

        context.saveGState()
        context.translateBy(x: center.x, y: center.y)
        context.rotate(by: rotation)

        let top = tone < 0.5 ? RGBA(r: 1.0, g: 0.55, b: 0.75, a: alpha) : RGBA(r: 1.0, g: 0.68, b: 0.84, a: alpha)
        let bottom = tone < 0.5 ? RGBA(r: 0.93, g: 0.13, b: 0.42, a: alpha) : RGBA(r: 1.0, g: 0.30, b: 0.58, a: alpha)
        context.saveGState()
        context.addPath(path)
        context.clip()
        if let fill = gradient([(0, top), (1, bottom)]) {
            context.drawLinearGradient(fill, start: CGPoint(x: 0, y: -s * 0.45), end: CGPoint(x: 0, y: s * 0.32), options: [])
        }
        context.restoreGState()

        context.addPath(path)
        context.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: alpha * 0.9))
        context.setLineWidth(max(1, s * 0.06))
        context.strokePath()

        context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: alpha * 0.85))
        context.fillEllipse(in: CGRect(x: -s * 0.33, y: -s * 0.3, width: s * 0.16, height: s * 0.11))
        context.restoreGState()
    }

    // MARK: 底部肥皂泡沫帶

    private struct FoamBubble {
        let center: CGPoint
        let radius: CGFloat
        let phase: Double
    }

    /// 不透明本體：左上亮、邊緣偏粉紫的珍珠色。
    private static let foamBodyGradient = gradient([
        (0, RGBA(r: 1.0, g: 0.98, b: 0.99, a: 1)),
        (0.55, RGBA(r: 0.99, g: 0.86, b: 0.93, a: 1)),
        (1, RGBA(r: 0.93, g: 0.70, b: 0.86, a: 1))
    ])

    private static let rainbowStops: [RGBA] = [
        RGBA(r: 1.0, g: 0.60, b: 0.80, a: 1),
        RGBA(r: 1.0, g: 0.85, b: 0.60, a: 1),
        RGBA(r: 0.70, g: 1.0, b: 0.85, a: 1),
        RGBA(r: 0.65, g: 0.85, b: 1.0, a: 1),
        RGBA(r: 0.85, g: 0.70, b: 1.0, a: 1),
        RGBA(r: 1.0, g: 0.60, b: 0.80, a: 1)
    ]

    /// 肥皂膜的彩虹光澤：整顆淡淡一層、邊緣再加強一圈。
    private static let foamFilmGradient = rainbowGradient(alpha: 0.35)
    private static let foamRimGradient = rainbowGradient(alpha: 0.8)

    private static func rainbowGradient(alpha: CGFloat) -> CGGradient? {
        let count = rainbowStops.count
        return gradient(rainbowStops.enumerated().map { index, color in
            (CGFloat(index) / CGFloat(count - 1), color.with(alpha: alpha))
        })
    }

    /// 泡泡預先畫成精靈圖（彩虹膜方向分 12 格），每幀只需縮放貼圖，不必每顆重算漸層。
    private static let foamSpriteSteps = 12
    private static let foamSpriteSize = 160
    private static let foamSprites: [CGImage] = (0..<foamSpriteSteps).compactMap { step in
        let size = CGFloat(foamSpriteSize)
        let angle = Double(step) / Double(foamSpriteSteps) * 2 * .pi
        return OverlayImageRenderer.makeImage(size: CGSize(width: size, height: size)) { context, canvas in
            let bubble = FoamBubble(center: CGPoint(x: canvas.midX, y: canvas.midY), radius: size / 2 - 2, phase: 0)
            drawSoapBubble(in: context, bubble: bubble, filmAngle: angle)
        }
    }

    /// 沿畫面下緣、約 13% 高的泡沫帶，頂端呈緩慢起伏的波浪；開場 0.8 秒從畫面下方湧上來。
    private static func foamBubbles(in canvas: CGRect, time: Double) -> [FoamBubble] {
        let unit = min(canvas.width, canvas.height)
        let bandHeight = canvas.height * 0.13
        var bubbles: [FoamBubble] = []

        // 湧入：0 → 0.8 秒帶回彈地升到定位。
        let progress = min(max(time / 0.8, 0), 1)
        let eased = 1 + 2.2 * pow(progress - 1, 3) + 1.2 * pow(progress - 1, 2)
        let lift = CGFloat(1 - eased) * bandHeight * 1.6

        func animated(_ index: Int, center: CGPoint, radius: CGFloat) -> FoamBubble {
            let phase = noise(index, 20) * 2 * .pi
            let breathing = 1 + 0.05 * CGFloat(sin(time * 1.6 + phase))
            let bob = CGPoint(
                x: CGFloat(cos(time * 0.7 + phase)) * unit * 0.004,
                y: CGFloat(sin(time * 0.9 + phase)) * unit * 0.006
            )
            return FoamBubble(
                center: CGPoint(x: center.x + bob.x, y: center.y + bob.y + lift),
                radius: radius * breathing,
                phase: phase
            )
        }

        func top(at x: CGFloat) -> CGFloat {
            let u = Double((x - canvas.minX) / canvas.width)
            let wave = 0.78 + 0.14 * sin(u * 2 * .pi * 1.3 + time * 1.1) + 0.08 * sin(u * 2 * .pi * 3.1 - time * 0.7)
            return canvas.maxY - bandHeight * CGFloat(wave)
        }

        // 交錯網格鋪滿波浪線以下的區域（間距小於直徑，不露出影片）。
        let spacing = unit * 0.075
        let columns = Int((canvas.width / spacing).rounded(.up)) + 2
        let rows = Int((bandHeight * 1.3 / (spacing * 0.8)).rounded(.up)) + 1
        for row in 0..<rows {
            for column in 0..<columns {
                let index = 2000 + row * 64 + column
                let stagger = row.isMultiple(of: 2) ? 0 : spacing / 2
                let x = canvas.minX - spacing * 0.5 + CGFloat(column) * spacing + stagger
                    + CGFloat(noise(index, 2) - 0.5) * spacing * 0.4
                let y = canvas.maxY + spacing * 0.35 - CGFloat(row) * spacing * 0.8
                    + CGFloat(noise(index, 3) - 0.5) * spacing * 0.4
                guard y >= top(at: x) else { continue }
                let radius = unit * CGFloat(0.036 + 0.026 * noise(index, 1))
                bubbles.append(animated(index, center: CGPoint(x: x, y: y), radius: radius))
            }
        }

        // 波浪頂端點綴一排小泡泡，邊緣比較蓬鬆。
        let crownCount = 18
        for i in 0..<crownCount {
            let index = 2900 + i
            let x = canvas.minX + canvas.width * CGFloat((Double(i) + noise(index, 2)) / Double(crownCount))
            let radius = unit * CGFloat(0.014 + 0.016 * noise(index, 1))
            let center = CGPoint(x: x, y: top(at: x) - radius * CGFloat(0.2 + 0.6 * noise(index, 3)))
            bubbles.append(animated(index, center: center, radius: radius))
        }

        // 大的先畫、小的疊在前面，堆疊感比較自然。
        return bubbles.sorted { $0.radius > $1.radius }
    }

    private static func drawFoamBubbles(in context: CGContext, canvas: CGRect, time: Double) {
        let sprites = foamSprites
        guard !sprites.isEmpty else { return }
        context.saveGState()
        context.interpolationQuality = .medium
        for bubble in foamBubbles(in: canvas, time: time) {
            let turn = (time * 0.5 + bubble.phase) / (2 * .pi)
            let step = Int((turn - floor(turn)) * Double(sprites.count)) % sprites.count
            let rect = CGRect(
                x: bubble.center.x - bubble.radius,
                y: bubble.center.y - bubble.radius,
                width: bubble.radius * 2,
                height: bubble.radius * 2
            )
            drawUpright(sprites[step], in: rect, context: context)
        }
        context.restoreGState()
    }

    /// context 為左上原點，CGImage 需局部翻轉才會正向。
    private static func drawUpright(_ image: CGImage, in rect: CGRect, context: CGContext) {
        context.saveGState()
        context.translateBy(x: rect.minX, y: rect.maxY)
        context.scaleBy(x: 1, y: -1)
        context.draw(image, in: CGRect(origin: .zero, size: rect.size))
        context.restoreGState()
    }

    private static func drawSoapBubble(in context: CGContext, bubble: FoamBubble, filmAngle angle: Double) {
        let center = bubble.center
        let radius = bubble.radius
        guard radius > 0.5 else { return }
        let circle = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)

        context.saveGState()
        context.addEllipse(in: circle)
        context.clip()

        // 1. 不透明珍珠色本體
        if let foamBodyGradient {
            let lightPoint = CGPoint(x: center.x - radius * 0.3, y: center.y - radius * 0.35)
            context.drawRadialGradient(
                foamBodyGradient,
                startCenter: lightPoint, startRadius: 0,
                endCenter: center, endRadius: radius,
                options: [.drawsAfterEndLocation]
            )
        }

        // 2. 彩虹肥皂膜（方向由精靈圖格數決定，播放時輪流切換產生流光）
        let direction = CGPoint(x: CGFloat(cos(angle)) * radius, y: CGFloat(sin(angle)) * radius)
        let filmStart = CGPoint(x: center.x - direction.x, y: center.y - direction.y)
        let filmEnd = CGPoint(x: center.x + direction.x, y: center.y + direction.y)
        if let foamFilmGradient {
            context.drawLinearGradient(foamFilmGradient, start: filmStart, end: filmEnd, options: [])
        }

        // 3. 邊緣一圈較濃的彩虹
        if let foamRimGradient {
            context.saveGState()
            let innerRadius = radius * 0.78
            context.addEllipse(in: circle)
            context.addEllipse(in: CGRect(
                x: center.x - innerRadius, y: center.y - innerRadius,
                width: innerRadius * 2, height: innerRadius * 2
            ))
            context.clip(using: .evenOdd)
            context.drawLinearGradient(foamRimGradient, start: filmEnd, end: filmStart, options: [])
            context.restoreGState()
        }
        context.restoreGState()

        // 4. 細外框，讓重疊的泡泡分得清楚
        context.setStrokeColor(CGColor(srgbRed: 0.85, green: 0.45, blue: 0.68, alpha: 0.7))
        context.setLineWidth(max(1, radius * 0.035))
        context.strokeEllipse(in: circle.insetBy(dx: radius * 0.02, dy: radius * 0.02))

        // 5. 高光：左上主高光＋右下小反光
        context.saveGState()
        context.translateBy(x: center.x - radius * 0.35, y: center.y - radius * 0.38)
        context.rotate(by: -.pi / 5)
        context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.95))
        context.fillEllipse(in: CGRect(x: -radius * 0.19, y: -radius * 0.12, width: radius * 0.38, height: radius * 0.24))
        context.restoreGState()

        let dotRadius = radius * 0.07
        context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.8))
        context.fillEllipse(in: CGRect(
            x: center.x + radius * 0.4 - dotRadius, y: center.y + radius * 0.42 - dotRadius,
            width: dotRadius * 2, height: dotRadius * 2
        ))
    }

    // MARK: Helpers

    /// 固定種子的偽亂數（0..<1），讓同一時間點每次繪製結果都相同。
    private static func noise(_ index: Int, _ channel: Int) -> Double {
        let value = sin(Double(index) * 12.9898 + Double(channel) * 78.233) * 43758.5453
        return value - floor(value)
    }

    private static func gradient(_ stops: [(CGFloat, RGBA)]) -> CGGradient? {
        var components: [CGFloat] = []
        var locations: [CGFloat] = []
        for (location, color) in stops {
            components.append(contentsOf: [color.r, color.g, color.b, color.a])
            locations.append(location)
        }
        return CGGradient(
            colorSpace: colorSpace,
            colorComponents: components,
            locations: locations,
            count: locations.count
        )
    }
}

// MARK: - 回放預覽疊層

/// 疊在 AVPlayerLayer 上方的即時預覽，只畫在 videoRect 範圍內。
final class RomanticLoveOverlayView: UIView {
    var videoRect: CGRect = .zero
    var time: Double = 0
    var cheeks: CheekPositions?
    var blushOpacity: CGFloat = 0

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
        RomanticLoveRenderer.draw(
            in: context,
            canvas: videoRect,
            time: time,
            cheeks: cheeks,
            blushOpacity: blushOpacity
        )
    }
}

// MARK: - 匯出逐幀處理

/// AVVideoComposition 的 Core Image handler 會逐幀呼叫 process(_:time:)：
/// 偵測臉頰（約 15 次/秒）→ 平滑 → 用與預覽相同的 RomanticLoveRenderer 畫疊圖 → 合成到影格上。
nonisolated final class RomanticLoveFrameProcessor: @unchecked Sendable {
    private static let detectionInterval = 1.0 / 15
    private static let maxAnalysisDimension: CGFloat = 960

    private let lock = NSLock()
    private let ciContext = CIContext()
    private let tracker = BlushTracker()
    private var lastDetectionTime = -Double.infinity
    /// 預先分析好的臉部時間軸；有的話直接查表，不再逐幀跑 Vision。
    private let timeline: FaceTrackTimeline?

    init(timeline: FaceTrackTimeline? = nil) {
        self.timeline = timeline
    }

    func process(_ source: CIImage, time: Double) -> CIImage {
        lock.lock()
        defer { lock.unlock() }

        let extent = source.extent
        guard extent.width > 0, extent.height > 0, extent.width.isFinite, extent.height.isFinite else {
            return source
        }

        let cheeks: CheekPositions?
        let blushOpacity: CGFloat
        if let timeline {
            let frame = timeline.frame(at: time)
            cheeks = frame?.cheeks
            blushOpacity = frame?.opacity ?? 0
        } else {
            if time < lastDetectionTime || time - lastDetectionTime >= Self.detectionInterval {
                lastDetectionTime = time
                tracker.submit(detectCheeks(in: source, time: time), at: time)
            }
            tracker.advance(to: time)
            cheeks = tracker.cheeks
            blushOpacity = tracker.opacity
        }

        guard let overlay = RomanticLoveRenderer.makeOverlayImage(
            size: extent.size,
            time: time,
            cheeks: cheeks,
            blushOpacity: blushOpacity
        ) else {
            return source
        }

        let overlayImage = CIImage(cgImage: overlay)
            .transformed(by: CGAffineTransform(translationX: extent.minX, y: extent.minY))
        // 先對影格調色（粉嫩但保留暗部），再疊上特效。
        return overlayImage.composited(over: StyleColorGrade.romantic.apply(to: source)).cropped(to: extent)
    }

    private func detectCheeks(in source: CIImage, time: Double) -> CheekPositions? {
        let extent = source.extent
        let scale = min(1, Self.maxAnalysisDimension / max(extent.width, extent.height))
        let scaled = source
            .transformed(by: CGAffineTransform(translationX: -extent.minX, y: -extent.minY))
            .transformed(by: CGAffineTransform(scaleX: scale, y: scale))

        guard let cgImage = ciContext.createCGImage(scaled, from: scaled.extent) else {
            return CheekEstimator.simulatorFallback(at: time)
        }

        do {
            let outcome = try FaceEyeDetector.detect(in: cgImage)
            return outcome.face.map {
                CheekEstimator.cheeks(for: $0, imageSize: CGSize(width: cgImage.width, height: cgImage.height))
            }
        } catch {
            print("Export Vision failed: \(FaceEyeDetector.errorDescription(for: error))")
            return CheekEstimator.simulatorFallback(at: time)
        }
    }
}

// MARK: - 浪漫戀愛音效

/// 在 bundle 內以檔名規則尋找音效，不寫死截斷後的顯示名稱。
enum RomanticLoveSounds {
    static var animeAhhURL: URL? {
        BundledSound.url(matching: ["anime-ahh", "anime"])
    }

    static var carelessURL: URL? {
        BundledSound.url(matching: ["careless"])
    }
}
