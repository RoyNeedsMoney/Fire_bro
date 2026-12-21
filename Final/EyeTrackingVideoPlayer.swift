import AVFoundation
import CoreImage
import CoreVideo
import ImageIO
import SwiftUI
import UIKit
import Vision

/// 回放時即時疊加的風格特效。已燒錄特效的匯出影片應傳 .none，避免重複疊加。
enum PlaybackEffect: Equatable {
    case none
    /// 粉紅玻璃紙＋腮紅＋泡泡
    case romanticLove
    /// 畫面晃動＋POV 文字框
    case hussHussHuss
    /// 依 Vision 鎖定的眼睛疊加特效（閃電等）
    case eyes(EyeEffectKind)
    /// 爆炸版（推近、爆炸、焦黑、墨鏡全部在 videoComposition 內處理）
    case explosion
    /// 臉部變形：需要改變像素，所以由 videoComposition 處理（與匯出共用同一個 processor）
    case faceWarp(FaceWarpKind)
}

/// 預覽時掛在 AVPlayerItem.videoComposition 上的影格處理。
private enum PreviewComposition: Equatable {
    case grade(StyleColorGrade)
    case faceWarp(FaceWarpKind)
    case explosion
}

struct EyeTrackingVideoPlayer: UIViewRepresentable {
    let videoURL: URL
    let showsDebugInfo: Bool
    var effect: PlaybackEffect = .none

    func makeUIView(context: Context) -> EyeTrackingPlayerView {
        let playerView = EyeTrackingPlayerView()
        playerView.configure(videoURL: videoURL)
        playerView.setDebugInfoVisible(showsDebugInfo)
        playerView.setEffect(effect)
        return playerView
    }

    func updateUIView(_ uiView: EyeTrackingPlayerView, context: Context) {
        uiView.configure(videoURL: videoURL)
        uiView.setDebugInfoVisible(showsDebugInfo)
        uiView.setEffect(effect)
    }

    static func dismantleUIView(_ uiView: EyeTrackingPlayerView, coordinator: ()) {
        uiView.stopPlayback()
    }
}

/// Keeps the video, debug text, and eye rings in one UIKit hierarchy. The
/// marker layers are added after AVPlayerLayer, so they always render above it.
final class EyeTrackingPlayerView: UIView {
    private let player = AVPlayer()
    private let playerLayer = AVPlayerLayer()
    private let videoOutput = AVPlayerItemVideoOutput(
        pixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            // Request an IOSurface-backed buffer. This is supported by hardware and
            // simulator decoding paths and makes the output usable by Vision directly.
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: String]()
        ] as [String: any Sendable]
    )
    private let analyzer = EyeLandmarkAnalyzer()
    private let leftEyeLayer = EyeTrackingPlayerView.makeEyeMarkerLayer()
    private let rightEyeLayer = EyeTrackingPlayerView.makeEyeMarkerLayer()
    private let debugLabel = UILabel()
    private let romanticOverlay = RomanticLoveOverlayView()
    private let blushTracker = BlushTracker()
    private var isRomanticLoveEnabled = false
    private let povCaptionOverlay = HussPOVCaptionOverlayView()
    /// huss 的閃白（faaah 破題與重拍），只蓋在 videoRect 範圍內。
    private let hussFlashView: UIView = {
        let view = UIView()
        view.backgroundColor = .white
        view.alpha = 0
        view.isUserInteractionEnabled = false
        view.isHidden = true
        return view
    }()
    /// 目前套用在預覽影格上的處理（調色、臉部變形或爆炸，與匯出一致）。
    private var appliedComposition: PreviewComposition?
    private let eyeEffectOverlay = EyeEffectOverlayView()
    private let eyeEffectTracker = EyeEffectTracker()
    private var eyeEffectKind: EyeEffectKind?
    /// 與匯出共用的整段臉部時間軸；分析完成前沿用即時偵測＋平滑。
    private var faceTimeline: FaceTrackTimeline?
    private var faceTimelineRequestedURL: URL?
    /// 紅圈只是追蹤診斷用，只在 Debug 展開時顯示，避免和特效重疊（匯出影片也不會有紅圈）。
    private var isDebugVisible = false
    private var isHussShakeEnabled = false
    /// 晃動時目前套用在 playerLayer 上的轉換（以畫面中心為原點），眼睛標記也跟著同步移動。
    private var shakeTransform: CGAffineTransform = .identity
    /// 反向抵銷 playerLayer 的轉換，讓放大後的影片仍被裁切在原本的 videoRect 內。
    private let shakeMaskLayer: CALayer = {
        let mask = CALayer()
        mask.backgroundColor = UIColor.black.cgColor
        return mask
    }()

    private var videoURL: URL?
    private var displayLink: CADisplayLink?
    private var statusObservation: NSKeyValueObservation?
    private var visionOrientation: CGImagePropertyOrientation = .up
    // Frames are only sent to Vision once the track's orientation is known;
    // otherwise portrait videos are analyzed sideways and faces are missed.
    private var isOrientationLoaded = false
    // Playback time of the last successful detection, used to briefly keep the
    // rings on screen when a single frame misses instead of flickering.
    private var lastDetectionSeconds: Double?
    private static let detectionHoldSeconds = 0.4
    private var playerStatus = "準備中"
    private var playbackSeconds = 0.0
    private var receivedFrame = false
    private var faceCount = 0
    private var detectionMode = "Landmarks default"
    private var visionErrorCode = "--"
    // Keep Vision's normalized coordinates, rather than a point derived from a
    // possibly-empty videoRect. A later layout pass can then draw the rings.
    private var normalizedEyes: EyePositions?
    private var leftEyeScreenPoint: CGPoint?
    private var rightEyeScreenPoint: CGPoint?

    private static func makeEyeMarkerLayer() -> CAShapeLayer {
        let diameter: CGFloat = 22
        let markerLayer = CAShapeLayer()
        markerLayer.path = UIBezierPath(
            ovalIn: CGRect(x: -diameter / 2, y: -diameter / 2, width: diameter, height: diameter)
        ).cgPath
        markerLayer.fillColor = UIColor.clear.cgColor
        markerLayer.strokeColor = UIColor.systemRed.cgColor
        markerLayer.lineWidth = 4
        markerLayer.shadowColor = UIColor.black.cgColor
        markerLayer.shadowOpacity = 0.7
        markerLayer.shadowRadius = 2
        markerLayer.shadowOffset = .zero
        return markerLayer
    }

    override init(frame: CGRect) {
        super.init(frame: frame)

        backgroundColor = .black

        playerLayer.player = player
        playerLayer.videoGravity = .resizeAspect
        playerLayer.zPosition = 0
        layer.addSublayer(playerLayer)

        leftEyeLayer.zPosition = 1
        rightEyeLayer.zPosition = 1
        layer.addSublayer(leftEyeLayer)
        layer.addSublayer(rightEyeLayer)

        // 特效疊層在影片上方、debug 文字下方。
        romanticOverlay.isHidden = true
        addSubview(romanticOverlay)
        povCaptionOverlay.isHidden = true
        addSubview(povCaptionOverlay)
        eyeEffectOverlay.isHidden = true
        addSubview(eyeEffectOverlay)
        addSubview(hussFlashView)

        debugLabel.numberOfLines = 5
        debugLabel.font = .monospacedSystemFont(ofSize: 11, weight: .medium)
        debugLabel.textColor = .white
        debugLabel.backgroundColor = UIColor.black.withAlphaComponent(0.65)
        debugLabel.layer.cornerRadius = 6
        debugLabel.layer.masksToBounds = true
        debugLabel.isHidden = true
        addSubview(debugLabel)

        hideEyeMarkers()
        refreshDebugLabel()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        // 晃動時 playerLayer 帶有 transform，不能設定 frame，改用 bounds＋position。
        playerLayer.bounds = CGRect(origin: .zero, size: bounds.size)
        playerLayer.position = CGPoint(x: bounds.midX, y: bounds.midY)
        updateShakeMaskGeometry()
        romanticOverlay.frame = bounds
        romanticOverlay.videoRect = playerLayer.videoRect
        povCaptionOverlay.frame = bounds
        povCaptionOverlay.videoRect = playerLayer.videoRect
        eyeEffectOverlay.frame = bounds
        eyeEffectOverlay.videoRect = playerLayer.videoRect
        hussFlashView.frame = playerLayer.videoRect
        refreshDebugLabel()

        // A layout pass can occur before videoRect is available. Keep the last
        // normalized detections and redraw once the player layer has a videoRect.
        redrawEyeMarkers()
    }

    func configure(videoURL: URL) {
        guard self.videoURL != videoURL else { return }

        stopPlayback()
        self.videoURL = videoURL
        playbackSeconds = 0
        receivedFrame = false
        faceCount = 0
        detectionMode = "Landmarks default"
        visionErrorCode = "--"
        normalizedEyes = nil
        leftEyeScreenPoint = nil
        rightEyeScreenPoint = nil
        isOrientationLoaded = false
        lastDetectionSeconds = nil
        blushTracker.reset()
        eyeEffectTracker.reset()
        faceTimeline = nil
        faceTimelineRequestedURL = nil
        hideEyeMarkers()

        let item = AVPlayerItem(url: videoURL)
        item.add(videoOutput)
        appliedComposition = nil
        player.replaceCurrentItem(with: item)
        observePlayerStatus(for: item)
        loadVisionOrientation(for: videoURL)
        installDisplayLink()
        player.play()
        playerStatus = "啟動播放器"
        refreshDebugLabel()
    }

    func setDebugInfoVisible(_ isVisible: Bool) {
        isDebugVisible = isVisible
        debugLabel.isHidden = !isVisible
        if isVisible {
            redrawEyeMarkers()
        } else {
            hideEyeMarkers()
        }
    }

    func setEffect(_ effect: PlaybackEffect) {
        switch effect {
        case .romanticLove:
            setPreviewComposition(.grade(.romantic))
        case .eyes(.womenchiTears):
            setPreviewComposition(.grade(.melancholy))
        case .faceWarp(let kind):
            setPreviewComposition(.faceWarp(kind))
        case .explosion:
            setPreviewComposition(.explosion)
        default:
            setPreviewComposition(nil)
        }
        setRomanticLoveEffectEnabled(effect == .romanticLove)
        setHussPOVCaptionEnabled(effect == .hussHussHuss)
        setHussScreenShakeEnabled(effect == .hussHussHuss)
        if case .eyes(let kind) = effect {
            setEyeEffect(kind)
        } else {
            setEyeEffect(nil)
        }
    }

    /// 以 videoComposition 對預覽影格套用與匯出相同的處理（GPU 即時處理）：
    /// 調色、臉部變形與爆炸都直接共用匯出的 frame processor，所以預覽看到的就是匯出結果。
    private func setPreviewComposition(_ kind: PreviewComposition?) {
        guard kind != appliedComposition, let item = player.currentItem else { return }
        appliedComposition = kind
        guard let kind else {
            item.videoComposition = nil
            return
        }
        let asset = item.asset
        let videoURL = videoURL
        Task { [weak self] in
            do {
                let composition: AVVideoComposition
                switch kind {
                case .grade(let grade):
                    composition = try await StyleColorGrade.previewComposition(for: grade, asset: asset)
                case .faceWarp(let warp):
                    let processor = FaceWarpFrameProcessor(kind: warp)
                    composition = try await Self.processorComposition(asset: asset) { processor.process($0, time: $1) }
                    // 時間軸分析完成前先逐幀偵測；完成後改用平滑後的整段時間軸（與匯出相同）。
                    if let videoURL {
                        Task { processor.setTimeline(await FaceTrackCache.timeline(for: videoURL)) }
                    }
                case .explosion:
                    let duration = try await asset.load(.duration).seconds
                    // 預覽的漫畫疊層用半解析度繪製，減少每幀 CPU 負擔。
                    let processor = ExplosionFrameProcessor(
                        duration: duration,
                        footage: await ExplosionFootage.shared(),
                        faceTimeline: nil,
                        overlayScale: 0.5
                    )
                    composition = try await Self.processorComposition(asset: asset) { processor.process($0, time: $1) }
                    if let videoURL {
                        Task { processor.setTimeline(await FaceTrackCache.timeline(for: videoURL)) }
                    }
                }
                guard let self, self.appliedComposition == kind, self.player.currentItem === item else { return }
                item.videoComposition = composition
            } catch {
                print("Preview composition failed: \(error.localizedDescription)")
            }
        }
    }

    /// 以 Core Image handler 逐幀呼叫 process 的 videoComposition。
    nonisolated private static func processorComposition(
        asset: AVAsset,
        process: @escaping @Sendable (CIImage, Double) -> CIImage
    ) async throws -> AVVideoComposition {
        try await AVMutableVideoComposition.videoComposition(
            with: asset,
            applyingCIFiltersWithHandler: { request in
                let time = CMTimeGetSeconds(request.compositionTime)
                request.finish(with: process(request.sourceImage, time.isFinite ? time : 0), context: nil)
            }
        )
    }

    private func setEyeEffect(_ kind: EyeEffectKind?) {
        guard eyeEffectKind != kind else { return }
        eyeEffectKind = kind
        eyeEffectOverlay.isHidden = kind == nil
        if let kind {
            eyeEffectOverlay.kind = kind
        } else {
            eyeEffectTracker.reset()
        }
        updateEyeEffectOverlay()
    }

    /// 每個 display link 依「影片時間」推進眼睛特效的平滑與淡入淡出，與匯出邏輯一致。
    private func updateEyeEffectOverlay() {
        guard eyeEffectKind != nil else { return }
        let time = playbackSeconds.isFinite ? playbackSeconds : 0
        requestFaceTimelineIfNeeded()
        eyeEffectTracker.advance(to: time)
        eyeEffectOverlay.videoRect = playerLayer.videoRect
        eyeEffectOverlay.time = time
        if let faceTimeline {
            let frame = faceTimeline.frame(at: time)
            eyeEffectOverlay.eyes = frame?.eyes
            eyeEffectOverlay.opacity = frame?.opacity ?? 0
        } else {
            eyeEffectOverlay.eyes = eyeEffectTracker.value
            eyeEffectOverlay.opacity = eyeEffectTracker.opacity
        }
        eyeEffectOverlay.setNeedsDisplay()
    }

    /// 需要臉部特效時才開始分析整段影片（與匯出共用快取，匯出時不必重算）。
    private func requestFaceTimelineIfNeeded() {
        guard let videoURL, faceTimelineRequestedURL != videoURL else { return }
        faceTimelineRequestedURL = videoURL
        Task { [weak self] in
            let timeline = await FaceTrackCache.timeline(for: videoURL)
            guard let self, self.videoURL == videoURL else { return }
            self.faceTimeline = timeline
        }
    }

    private func setRomanticLoveEffectEnabled(_ isEnabled: Bool) {
        guard isRomanticLoveEnabled != isEnabled else { return }
        isRomanticLoveEnabled = isEnabled
        romanticOverlay.isHidden = !isEnabled
        if !isEnabled { blushTracker.reset() }
        updateRomanticOverlay()
    }

    private func setHussPOVCaptionEnabled(_ isEnabled: Bool) {
        povCaptionOverlay.isHidden = !isEnabled
        povCaptionOverlay.videoRect = playerLayer.videoRect
        hussFlashView.isHidden = !isEnabled
        if !isEnabled {
            povCaptionOverlay.transform = .identity
            hussFlashView.alpha = 0
        }
    }

    private func setHussScreenShakeEnabled(_ isEnabled: Bool) {
        guard isHussShakeEnabled != isEnabled else { return }
        isHussShakeEnabled = isEnabled
        if isEnabled {
            playerLayer.mask = shakeMaskLayer
            updateShakeMaskGeometry()
            updateHussShake()
        } else {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            playerLayer.setAffineTransform(.identity)
            shakeMaskLayer.setAffineTransform(.identity)
            playerLayer.mask = nil
            CATransaction.commit()
            shakeTransform = .identity
            redrawEyeMarkers()
        }
    }

    /// 遮罩放在 playerLayer 座標內的 videoRect（中心與 playerLayer 中心相同）。
    private func updateShakeMaskGeometry() {
        guard isHussShakeEnabled else { return }
        let videoRect = playerLayer.videoRect.isEmpty ? playerLayer.bounds : playerLayer.videoRect
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        shakeMaskLayer.bounds = CGRect(origin: .zero, size: videoRect.size)
        shakeMaskLayer.position = CGPoint(x: videoRect.midX, y: videoRect.midY)
        CATransaction.commit()
    }

    /// 依「影片時間」套用與匯出相同的晃動量。
    private func updateHussShake() {
        guard isHussShakeEnabled else { return }
        let videoRect = playerLayer.videoRect
        guard !videoRect.isEmpty else { return }

        let time = playbackSeconds.isFinite ? playbackSeconds : 0
        let aspect = max(videoRect.width, videoRect.height) / min(videoRect.width, videoRect.height)
        let transform = HussScreenShake.offset(at: time, aspectRatio: aspect).affineTransform(for: videoRect.size)
        shakeTransform = transform

        updateShakeMaskGeometry()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        playerLayer.setAffineTransform(transform)
        shakeMaskLayer.setAffineTransform(transform.inverted())
        CATransaction.commit()
        // 字卡掉落與閃白，與匯出相同的時間函式。
        povCaptionOverlay.transform = CGAffineTransform(
            translationX: 0,
            y: HussPOVCaptionRenderer.dropOffset(at: time) * videoRect.height
        )
        hussFlashView.frame = videoRect
        hussFlashView.alpha = HussScreenShake.flashAlpha(at: time)
        redrawEyeMarkers()
    }

    /// 每個 display link 依「影片時間」推進腮紅淡入淡出並重繪泡泡，與匯出邏輯一致。
    private func updateRomanticOverlay() {
        guard isRomanticLoveEnabled else { return }
        let time = playbackSeconds.isFinite ? playbackSeconds : 0
        requestFaceTimelineIfNeeded()
        blushTracker.advance(to: time)
        romanticOverlay.videoRect = playerLayer.videoRect
        romanticOverlay.time = time
        if let faceTimeline {
            let frame = faceTimeline.frame(at: time)
            romanticOverlay.cheeks = frame?.cheeks
            romanticOverlay.blushOpacity = frame?.opacity ?? 0
        } else {
            romanticOverlay.cheeks = blushTracker.cheeks
            romanticOverlay.blushOpacity = blushTracker.opacity
        }
        romanticOverlay.setNeedsDisplay()
    }

    func stopPlayback() {
        player.pause()
        displayLink?.invalidate()
        displayLink = nil
        statusObservation = nil

        if let currentItem = player.currentItem,
           currentItem.outputs.contains(videoOutput) {
            currentItem.remove(videoOutput)
        }
    }

    private func observePlayerStatus(for item: AVPlayerItem) {
        statusObservation = item.observe(\.status, options: [.initial, .new]) { [weak self] item, _ in
            DispatchQueue.main.async {
                guard let self else { return }

                switch item.status {
                case .readyToPlay:
                    self.playerStatus = "AVPlayer 已就緒"
                case .failed:
                    self.playerStatus = "播放器失敗：\(item.error?.localizedDescription ?? "未知錯誤")"
                    print("AVPlayerItem failed: \(item.error?.localizedDescription ?? "unknown error")")
                case .unknown:
                    self.playerStatus = "等待播放器"
                @unknown default:
                    self.playerStatus = "未知播放器狀態"
                }
                self.refreshDebugLabel()
            }
        }
    }

    private func loadVisionOrientation(for videoURL: URL) {
        Task { [weak self] in
            do {
                let asset = AVURLAsset(url: videoURL)
                guard let videoTrack = try await asset.loadTracks(withMediaType: .video).first else {
                    self?.playerStatus = "找不到影片軌道"
                    self?.refreshDebugLabel()
                    return
                }

                let transform = try await videoTrack.load(.preferredTransform)
                guard let self, self.videoURL == videoURL else { return }
                self.visionOrientation = Self.orientation(for: transform)
                self.isOrientationLoaded = true
            } catch {
                // Fall back to .up so detection still runs for unrotated videos.
                self?.isOrientationLoaded = true
                self?.playerStatus = "讀取影片方向失敗"
                self?.refreshDebugLabel()
                print("Unable to load video preferredTransform: \(error.localizedDescription)")
            }
        }
    }

    /// Maps preferredTransform to the orientation Vision needs. Values are rounded
    /// because transforms often carry tiny floating-point errors, and mirrored
    /// variants are included because front-camera recordings can be mirrored.
    private static func orientation(for transform: CGAffineTransform) -> CGImagePropertyOrientation {
        switch (transform.a.rounded(), transform.b.rounded(), transform.c.rounded(), transform.d.rounded()) {
        case (0, 1, -1, 0):
            .right
        case (0, -1, 1, 0):
            .left
        case (-1, 0, 0, -1):
            .down
        case (-1, 0, 0, 1):
            .upMirrored
        case (1, 0, 0, -1):
            .downMirrored
        case (0, 1, 1, 0):
            .leftMirrored
        case (0, -1, -1, 0):
            .rightMirrored
        default:
            .up
        }
    }

    private func installDisplayLink() {
        let displayLink = CADisplayLink(target: self, selector: #selector(displayLinkDidFire))
        displayLink.add(to: .main, forMode: .common)
        self.displayLink = displayLink
    }

    @objc private func displayLinkDidFire(_ displayLink: CADisplayLink) {
        guard let currentItem = player.currentItem else { return }

        // Convert the *next* display refresh from the display clock to the player's
        // timebase. Deliberately do not gate this on hasNewPixelBuffer(forItemTime:):
        // that comparison can remain false after seeks and during simulator playback.
        let hostTime = displayLink.timestamp + displayLink.duration
        let outputTime = videoOutput.itemTime(forHostTime: hostTime)
        let itemTime = outputTime.isValid ? outputTime : currentItem.currentTime()
        playbackSeconds = CMTimeGetSeconds(itemTime)
        updateRomanticOverlay()
        updateEyeEffectOverlay()
        updateHussShake()
        // videoRect 在第一個影格後才非同步就緒；變動時 overlay 才會重繪。
        if !povCaptionOverlay.isHidden {
            povCaptionOverlay.videoRect = playerLayer.videoRect
        }

        guard itemTime.isValid,
              let pixelBuffer = videoOutput.copyPixelBuffer(
                forItemTime: itemTime,
                itemTimeForDisplay: nil
              ) else {
            receivedFrame = false
            refreshDebugLabel()
            return
        }

        receivedFrame = true
        refreshDebugLabel()

        guard isOrientationLoaded else { return }

        analyzer.analyze(
            pixelBuffer: pixelBuffer,
            orientation: visionOrientation,
            playbackSeconds: playbackSeconds
        ) { [weak self] result in
            DispatchQueue.main.async {
                self?.apply(result: result)
            }
        }
    }

    private func apply(result: EyeAnalysisResult) {
        faceCount = result.faceCount
        detectionMode = result.detectionMode
        visionErrorCode = debugErrorCode(from: result.errorDescription)
        blushTracker.submit(result.cheeks, at: playbackSeconds)
        eyeEffectTracker.submit(result.effectEyes, at: playbackSeconds)

        if let errorDescription = result.errorDescription {
            playerStatus = "Vision 偵測容錯中"
            print("Vision analysis: \(errorDescription)")
        }

        guard let detectedEyes = result.eyes else {
            // Keep the previous rings for a short moment so a single missed
            // frame (blink, motion blur) doesn't make the overlay flicker.
            if let lastDetectionSeconds,
               abs(playbackSeconds - lastDetectionSeconds) < Self.detectionHoldSeconds {
                refreshDebugLabel()
                return
            }
            self.normalizedEyes = nil
            lastDetectionSeconds = nil
            leftEyeScreenPoint = nil
            rightEyeScreenPoint = nil
            hideEyeMarkers()
            refreshDebugLabel()
            return
        }

        lastDetectionSeconds = playbackSeconds
        normalizedEyes = smoothed(detectedEyes, previous: normalizedEyes)
        redrawEyeMarkers()
        refreshDebugLabel()
    }

    /// Exponential smoothing to remove landmark jitter. Large jumps (seek, new
    /// face) snap immediately so the rings don't slide across the screen.
    private func smoothed(_ eyes: EyePositions, previous: EyePositions?) -> EyePositions {
        guard let previous else { return eyes }

        let jump = hypot(eyes.left.x - previous.left.x, eyes.left.y - previous.left.y)
        guard jump < 0.08 else { return eyes }

        let factor: CGFloat = 0.6
        func blend(_ new: CGPoint, _ old: CGPoint) -> CGPoint {
            CGPoint(x: old.x + (new.x - old.x) * factor, y: old.y + (new.y - old.y) * factor)
        }
        return EyePositions(left: blend(eyes.left, previous.left), right: blend(eyes.right, previous.right))
    }

    private func redrawEyeMarkers() {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { [weak self] in
                self?.redrawEyeMarkers()
            }
            return
        }

        guard isDebugVisible,
              let normalizedEyes,
              !playerLayer.videoRect.isEmpty else {
            return
        }

        // videoRect becomes valid asynchronously after the player has its first
        // frame. Only convert coordinates once it is non-empty, then retain the
        // normalized points so subsequent layout changes remain correct.
        leftEyeScreenPoint = point(fromVisionPoint: normalizedEyes.left, in: playerLayer.videoRect)
        rightEyeScreenPoint = point(fromVisionPoint: normalizedEyes.right, in: playerLayer.videoRect)

        guard let leftEyeScreenPoint,
              let rightEyeScreenPoint,
              leftEyeScreenPoint.x.isFinite,
              leftEyeScreenPoint.y.isFinite,
              rightEyeScreenPoint.x.isFinite,
              rightEyeScreenPoint.y.isFinite else {
            return
        }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        leftEyeLayer.position = leftEyeScreenPoint
        rightEyeLayer.position = rightEyeScreenPoint
        leftEyeLayer.isHidden = false
        rightEyeLayer.isHidden = false
        CATransaction.commit()
    }

    private func point(fromVisionPoint point: CGPoint, in videoRect: CGRect) -> CGPoint {
        let unshaken = CGPoint(
            x: videoRect.minX + point.x * videoRect.width,
            y: videoRect.minY + (1 - point.y) * videoRect.height
        )
        guard isHussShakeEnabled else { return unshaken }
        // 套用與 playerLayer 相同的晃動，讓紅圈跟著晃動後的眼睛。
        let center = CGPoint(x: playerLayer.position.x, y: playerLayer.position.y)
        let moved = CGPoint(x: unshaken.x - center.x, y: unshaken.y - center.y).applying(shakeTransform)
        return CGPoint(x: moved.x + center.x, y: moved.y + center.y)
    }

    private func hideEyeMarkers() {
        leftEyeLayer.isHidden = true
        rightEyeLayer.isHidden = true
    }

    private func refreshDebugLabel() {
        let leftPointText = pointDescription(leftEyeScreenPoint)
        let rightPointText = pointDescription(rightEyeScreenPoint)

        debugLabel.text = String(
            format: "t: %.2fs  frame: %@  player: %@\nmode: %@\nfaces: %d  err: %@\nL: %@\nR: %@",
            playbackSeconds.isFinite ? playbackSeconds : 0,
            receivedFrame ? "yes" : "no",
            playerStatus,
            detectionMode,
            faceCount,
            visionErrorCode,
            leftPointText,
            rightPointText
        )
        debugLabel.sizeToFit()
        let labelWidth = max(0, min(bounds.width - 16, max(debugLabel.bounds.width + 12, 190)))
        debugLabel.frame = CGRect(x: 8, y: 8, width: labelWidth, height: max(debugLabel.bounds.height + 8, 84))
    }

    private func pointDescription(_ point: CGPoint?) -> String {
        guard let point else { return "--" }
        return String(format: "(%.0f, %.0f)", point.x, point.y)
    }

    private func debugErrorCode(from errorDescription: String?) -> String {
        guard let errorDescription else { return "--" }
        return errorDescription.components(separatedBy: ", description=").first ?? errorDescription
    }
}

private struct EyeAnalysisResult {
    let faceCount: Int
    let eyes: EyePositions?
    let detectionMode: String
    let errorDescription: String?
    /// 由臉框與雙眼推算的左右臉頰；模擬器上 Vision 失敗時為模擬座標。
    var cheeks: CheekPositions? = nil
    /// 給眼睛特效使用的雙眼；模擬器上 Vision 失敗時為模擬座標（紅圈仍只畫真正偵測到的 eyes）。
    var effectEyes: EyePositions? = nil

}

/// Vision work is serialized off the main thread. Frames arriving while Vision
/// is busy are ignored so the overlay remains close to live playback.
private final class EyeLandmarkAnalyzer {
    private let analysisQueue = DispatchQueue(label: "EyeLandmarkAnalyzer")
    private let stateLock = NSLock()
    private var isAnalyzing = false
    // Reused across frames; creating a CIContext per frame is expensive.
    private let ciContext = CIContext()
    private static let maxAnalysisDimension: CGFloat = 960

    func analyze(
        pixelBuffer: CVPixelBuffer,
        orientation: CGImagePropertyOrientation,
        playbackSeconds: Double,
        completion: @escaping (EyeAnalysisResult) -> Void
    ) {
        stateLock.lock()
        guard !isAnalyzing else {
            stateLock.unlock()
            return
        }
        isAnalyzing = true
        stateLock.unlock()

        analysisQueue.async { [weak self] in
            guard let self else { return }
            defer { self.finishAnalysis() }

            // copyPixelBuffer returns an owned Core Video buffer. Keeping this local
            // strong reference throughout the queue operation guarantees that Vision
            // receives valid, unchanged contents for the handler's lifetime.
            let retainedPixelBuffer = pixelBuffer
            let width = CVPixelBufferGetWidth(retainedPixelBuffer)
            let height = CVPixelBufferGetHeight(retainedPixelBuffer)
            guard width > 0, height > 0 else {
                completion(
                    EyeAnalysisResult(
                        faceCount: 0,
                        eyes: nil,
                        detectionMode: "Invalid pixel buffer",
                        errorDescription: "CVPixelBuffer width=\(width), height=\(height)"
                    )
                )
                return
            }

            // Rotate the frame ourselves and give Vision an upright image. Letting
            // Vision rotate (orientation != .up) goes through VTPixelRotationSession,
            // which fails on the simulator with error -12914 for every portrait
            // frame. Downscaling also keeps CPU-only simulator inference fast;
            // normalized results are unaffected by the scale.
            let uprightImage = CIImage(cvPixelBuffer: retainedPixelBuffer).oriented(orientation)
            let scale = min(1, Self.maxAnalysisDimension / max(uprightImage.extent.width, uprightImage.extent.height))
            let scaledImage = uprightImage.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            guard let cgImage = self.ciContext.createCGImage(scaledImage, from: scaledImage.extent) else {
                let fallback = CheekEstimator.simulatorFallback(at: playbackSeconds)
                completion(
                    EyeAnalysisResult(
                        faceCount: 0,
                        eyes: nil,
                        detectionMode: fallback == nil ? "Frame conversion failed" : "Simulator fallback cheeks",
                        errorDescription: "CIContext.createCGImage returned nil",
                        cheeks: fallback,
                        effectEyes: EyeEstimator.simulatorFallback(at: playbackSeconds)
                    )
                )
                return
            }
            let imageSize = CGSize(width: cgImage.width, height: cgImage.height)

            do {
                let outcome = try FaceEyeDetector.detect(in: cgImage)
                completion(
                    EyeAnalysisResult(
                        faceCount: outcome.faceCount,
                        eyes: outcome.face?.eyes,
                        detectionMode: outcome.detectionMode,
                        errorDescription: nil,
                        cheeks: outcome.face.map { CheekEstimator.cheeks(for: $0, imageSize: imageSize) },
                        effectEyes: outcome.face?.eyes
                    )
                )
            } catch {
                let faceError = FaceEyeDetector.errorDescription(for: error)
                print("Vision face detection failed: \(faceError)")
                // 模擬器上 Vision 推論失敗（含 err=-12914）時改用模擬臉頰，讓特效仍可預覽。
                let fallback = CheekEstimator.simulatorFallback(at: playbackSeconds)
                completion(
                    EyeAnalysisResult(
                        faceCount: 0,
                        eyes: nil,
                        detectionMode: fallback == nil ? "Face detection failed" : "Simulator fallback cheeks",
                        errorDescription: faceError,
                        cheeks: fallback,
                        effectEyes: EyeEstimator.simulatorFallback(at: playbackSeconds)
                    )
                )
            }
        }
    }

    private func finishAnalysis() {
        stateLock.lock()
        isAnalyzing = false
        stateLock.unlock()
    }
}
