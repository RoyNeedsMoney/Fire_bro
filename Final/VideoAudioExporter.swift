import AVFAudio
import AVFoundation
import CoreImage
import Foundation
import Photos

/// 要混入影片的一段音效。
struct AudioMixClip {
    enum Start {
        /// 從影片的第 N 秒開始。
        case at(Double)
        /// 接在上一段音效之後；overlap > 0 表示與上一段重疊的秒數（0 = 緊接著）。
        case afterPrevious(overlap: Double)
    }

    let url: URL
    let start: Start
    let volume: Float
    var fadeInDuration: Double = 0
    /// 音效比剩餘影片短時，重複播放補滿到影片結尾（結尾自動淡出）。
    var loops = false
}

/// 匯出時燒錄到畫面上的特效。
enum VideoOverlayEffect {
    case romanticLove
    /// huss huss huss：畫面晃動＋畫面中上方固定的 POV 白底黑字文字框。
    case hussHussHuss
    /// 依 Vision 逐幀鎖定的眼睛燒錄特效（閃電等）。
    case eyes(EyeEffectKind)
    /// 爆炸版：推近倒數 → 中段爆炸 → 焦黑＋墨鏡。
    case explosion
    /// 臉部變形（尖下巴／大嘴巴／尖鼻子），以 shader 局部座標偏移直接改變像素。
    case faceWarp(FaceWarpKind)
}

enum VideoAudioExporter {
    private static let legacySoundStartSeconds = 0.5
    /// 音效被影片長度截斷時，結尾淡出避免爆音。
    private static let truncationFadeOutSeconds = 0.3
    private static let timescale: CMTimeScale = 600

    /// 原本的單一音效匯出（0.5 秒開始、原音與音效各 70%）。
    static func export(videoURL: URL, soundURL: URL) async throws -> URL {
        try await export(
            videoURL: videoURL,
            originalVolume: 0.70,
            clips: [AudioMixClip(url: soundURL, start: .at(legacySoundStartSeconds), volume: 0.70)]
        )
    }

    /// 多音效軌混音匯出。
    /// - Parameters:
    ///   - originalVolume: 原始錄音音量。
    ///   - clips: 依序放置的音效；超過影片長度的部分自動截斷。
    ///   - maxTotalGain: 若指定，同時播放的所有軌道音量總和超過此值時會等比例壓低，避免爆音。
    ///   - videoEffect: 若指定，逐幀燒錄畫面特效。
    static func export(
        videoURL: URL,
        originalVolume: Float,
        clips: [AudioMixClip],
        maxTotalGain: Float? = nil,
        videoEffect: VideoOverlayEffect? = nil
    ) async throws -> URL {
        let videoAsset = AVURLAsset(url: videoURL)
        let videoDuration = try await videoAsset.load(.duration)
        guard videoDuration.isValid, CMTimeCompare(videoDuration, .zero) > 0 else {
            throw VideoAudioExportError.invalidVideoDuration
        }

        guard let sourceVideoTrack = try await videoAsset.loadTracks(withMediaType: .video).first else {
            throw VideoAudioExportError.missingVideoTrack
        }

        let composition = AVMutableComposition()
        guard let compositionVideoTrack = composition.addMutableTrack(
            withMediaType: .video,
            preferredTrackID: kCMPersistentTrackID_Invalid
        ) else {
            throw VideoAudioExportError.couldNotCreateCompositionTrack
        }

        let fullVideoRange = CMTimeRange(start: .zero, duration: videoDuration)
        try compositionVideoTrack.insertTimeRange(fullVideoRange, of: sourceVideoTrack, at: .zero)
        compositionVideoTrack.preferredTransform = try await sourceVideoTrack.load(.preferredTransform)

        // 原音軌
        var originalAudioCompositionTracks: [AVMutableCompositionTrack] = []
        let originalAudioTracks = try await videoAsset.loadTracks(withMediaType: .audio)
        for sourceAudioTrack in originalAudioTracks {
            guard let compositionAudioTrack = composition.addMutableTrack(
                withMediaType: .audio,
                preferredTrackID: kCMPersistentTrackID_Invalid
            ) else {
                throw VideoAudioExportError.couldNotCreateCompositionTrack
            }
            try compositionAudioTrack.insertTimeRange(fullVideoRange, of: sourceAudioTrack, at: .zero)
            originalAudioCompositionTracks.append(compositionAudioTrack)
        }

        // 音效軌：逐一決定開始時間，並截斷到影片長度內
        let placedClips = try await place(clips: clips, in: composition, videoDuration: videoDuration)
        guard clips.isEmpty || !placedClips.isEmpty else {
            throw VideoAudioExportError.videoTooShort
        }

        // 音量總和控制：只在「所有軌道同時播放會爆音」的時段壓低，其他時段維持原音量。
        let durationSeconds = CMTimeGetSeconds(videoDuration)
        let gainCurve = gainCurve(
            originalGain: originalVolume * Float(originalAudioCompositionTracks.count),
            clips: placedClips,
            maxTotalGain: maxTotalGain,
            durationSeconds: durationSeconds
        )

        var audioMixParameters: [AVMutableAudioMixInputParameters] = []
        for track in originalAudioCompositionTracks {
            audioMixParameters.append(mixParameters(track: track, gainCurve: gainCurve) { _ in originalVolume })
        }
        for clip in placedClips {
            audioMixParameters.append(mixParameters(track: clip.track, gainCurve: gainCurve) { envelope(of: clip, at: $0) })
        }

        let audioMix = AVMutableAudioMix()
        audioMix.inputParameters = audioMixParameters

        guard let exportSession = AVAssetExportSession(
            asset: composition,
            presetName: AVAssetExportPresetHighestQuality
        ) else {
            throw VideoAudioExportError.couldNotCreateExportSession
        }
        guard exportSession.supportedFileTypes.contains(.mp4) else {
            throw VideoAudioExportError.unsupportedMP4Export
        }

        if let videoEffect {
            exportSession.videoComposition = try await makeVideoComposition(for: videoEffect, asset: composition, sourceURL: videoURL)
        }

        let outputURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("sound-overlay-\(UUID().uuidString)")
            .appendingPathExtension("mp4")
        exportSession.outputURL = outputURL
        exportSession.outputFileType = .mp4
        exportSession.audioMix = audioMix
        exportSession.shouldOptimizeForNetworkUse = true

        await exportSession.export()
        guard exportSession.status == .completed else {
            throw exportSession.error ?? VideoAudioExportError.exportFailed
        }

        removeOldExports(keeping: outputURL)
        return outputURL
    }

    // MARK: - 音效放置與混音

    private struct PlacedClip {
        let track: AVMutableCompositionTrack
        let start: CMTime
        let duration: CMTime
        let volume: Float
        let fadeInDuration: Double
        let isTruncated: Bool
        /// 音檔本身的峰值（0...1），用來估算混音後真正的峰值。
        let peakLevel: Float

        var startSeconds: Double { CMTimeGetSeconds(start) }
        var endSeconds: Double { CMTimeGetSeconds(CMTimeAdd(start, duration)) }
    }

    private static func place(
        clips: [AudioMixClip],
        in composition: AVMutableComposition,
        videoDuration: CMTime
    ) async throws -> [PlacedClip] {
        var placed: [PlacedClip] = []
        var previousStartSeconds: Double?
        var previousFullDurationSeconds: Double?

        for clip in clips {
            let soundAsset = AVURLAsset(url: clip.url)
            guard let sourceSoundTrack = try await soundAsset.loadTracks(withMediaType: .audio).first else {
                throw VideoAudioExportError.missingSoundTrack
            }
            let soundDuration = try await soundAsset.load(.duration)
            guard soundDuration.isValid, CMTimeCompare(soundDuration, .zero) > 0 else {
                throw VideoAudioExportError.invalidSoundDuration
            }

            let startSeconds: Double
            switch clip.start {
            case .at(let seconds):
                startSeconds = max(0, seconds)
            case .afterPrevious(let overlap):
                if let previousStartSeconds, let previousFullDurationSeconds {
                    startSeconds = max(previousStartSeconds, previousStartSeconds + previousFullDurationSeconds - max(0, overlap))
                } else {
                    startSeconds = 0
                }
            }
            // 以「完整」長度計算下一段的接續點，即使這段被影片長度截斷。
            previousStartSeconds = startSeconds
            previousFullDurationSeconds = CMTimeGetSeconds(soundDuration)

            let start = CMTime(seconds: startSeconds, preferredTimescale: timescale)
            let availableDuration = CMTimeSubtract(videoDuration, start)
            // 開始時間已超過影片長度：略過這段。
            guard CMTimeCompare(availableDuration, .zero) > 0 else { continue }

            // 循環：重複插入直到補滿剩餘的影片長度。
            let coveredDuration = clip.loops ? availableDuration : soundDuration
            let insertedDuration = CMTimeMinimum(coveredDuration, availableDuration)
            guard CMTimeCompare(insertedDuration, .zero) > 0 else { continue }

            guard let compositionSoundTrack = composition.addMutableTrack(
                withMediaType: .audio,
                preferredTrackID: kCMPersistentTrackID_Invalid
            ) else {
                throw VideoAudioExportError.couldNotCreateCompositionTrack
            }
            var cursor = CMTime.zero
            while CMTimeCompare(cursor, insertedDuration) < 0 {
                let piece = CMTimeMinimum(soundDuration, CMTimeSubtract(insertedDuration, cursor))
                try compositionSoundTrack.insertTimeRange(
                    CMTimeRange(start: .zero, duration: piece),
                    of: sourceSoundTrack,
                    at: CMTimeAdd(start, cursor)
                )
                cursor = CMTimeAdd(cursor, piece)
            }

            placed.append(
                PlacedClip(
                    track: compositionSoundTrack,
                    start: start,
                    duration: insertedDuration,
                    volume: max(0, clip.volume),
                    fadeInDuration: max(0, clip.fadeInDuration),
                    // 循環播放到影片結尾也視為截斷，結尾淡出。
                    isTruncated: clip.loops || CMTimeCompare(insertedDuration, soundDuration) < 0,
                    peakLevel: await peakLevel(of: clip.url)
                )
            )
        }
        return placed
    }

    /// 音量曲線的取樣間隔（秒）。
    private static let gainStep = 0.02
    /// 壓低前後預留的時間（秒），讓音量提前平滑地降下來。
    private static let gainLookAround = 0.06

    /// 每 20ms 估算「所有軌道同時播放」的峰值（音量 × 淡入／淡出曲線 × 音檔峰值；原音峰值保守視為 1），
    /// 只有超過上限的時段才壓低（前後 60ms 平滑過渡）。以前是整支影片共用一個縮放值，
    /// 短短 0.3 秒的重疊就會讓整支片小聲 30% 以上。
    private static func gainCurve(
        originalGain: Float,
        clips: [PlacedClip],
        maxTotalGain: Float?,
        durationSeconds: Double
    ) -> [Float] {
        guard durationSeconds.isFinite, durationSeconds > 0 else { return [1] }
        let count = Int((durationSeconds / gainStep).rounded(.up)) + 1
        guard let maxTotalGain, maxTotalGain > 0 else { return [Float](repeating: 1, count: count) }

        let raw = (0..<count).map { index -> Float in
            let time = Double(index) * gainStep
            let peak = originalGain + clips.reduce(Float(0)) { $0 + envelope(of: $1, at: time) * $1.peakLevel }
            return peak > maxTotalGain ? maxTotalGain / peak : 1
        }
        // 取前後 lookAround 內的最小值，確保音量在峰值到來前就已經降好。
        let radius = Int((gainLookAround / gainStep).rounded())
        return raw.indices.map { index in
            raw[max(0, index - radius)...min(raw.count - 1, index + radius)].min() ?? 1
        }
    }

    /// 某一時間點的軌道音量（含淡入與截斷淡出）。
    private static func envelope(of clip: PlacedClip, at time: Double) -> Float {
        guard time >= clip.startSeconds, time < clip.endSeconds else { return 0 }
        var level = clip.volume
        if clip.fadeInDuration > 0.01 {
            level *= Float(min(1, (time - clip.startSeconds) / clip.fadeInDuration))
        }
        if clip.isTruncated {
            let remaining = clip.endSeconds - time
            level *= Float(min(1, max(0, remaining / truncationFadeOutSeconds)))
        }
        return level
    }

    /// 讀取音檔的峰值（0...1）。讀不到時回傳 1，代表以最保守的方式控制音量。
    private static func peakLevel(of url: URL) async -> Float {
        await Task.detached(priority: .userInitiated) {
            AudioPeakMeter.peak(of: url)
        }.value
    }

    /// 依「軌道本身的音量曲線 × 防爆音壓低曲線」逐段設定音量：數值改變的區段用線性 ramp，持平的區段只設一次。
    private static func mixParameters(
        track: AVMutableCompositionTrack,
        gainCurve: [Float],
        volume: (Double) -> Float
    ) -> AVMutableAudioMixInputParameters {
        let parameters = AVMutableAudioMixInputParameters(track: track)
        func value(_ index: Int) -> Float {
            volume(Double(index) * gainStep) * gainCurve[min(index, gainCurve.count - 1)]
        }
        func time(_ index: Int) -> CMTime {
            CMTime(seconds: Double(index) * gainStep, preferredTimescale: timescale)
        }

        // 全部用首尾相接、互不重疊的 ramp：持平的區段合併成一段（起訖音量相同），變化的區段逐格 ramp。
        let last = max(gainCurve.count - 1, 1)
        var segmentStart = 0
        var segmentValue = value(0)
        for index in 1...last {
            let current = value(index)
            let previous = value(index - 1)
            let isFlat = abs(current - previous) <= 0.0005
            if isFlat && abs(current - segmentValue) <= 0.0005 && index < last { continue }
            if isFlat {
                // 最後一格：把持平區段收尾。
                parameters.setVolumeRamp(fromStartVolume: segmentValue, toEndVolume: segmentValue, timeRange: CMTimeRange(start: time(segmentStart), end: time(index)))
            } else {
                if index - 1 > segmentStart {
                    parameters.setVolumeRamp(fromStartVolume: segmentValue, toEndVolume: segmentValue, timeRange: CMTimeRange(start: time(segmentStart), end: time(index - 1)))
                }
                parameters.setVolumeRamp(fromStartVolume: previous, toEndVolume: current, timeRange: CMTimeRange(start: time(index - 1), end: time(index)))
            }
            segmentStart = index
            segmentValue = current
        }
        return parameters
    }

    // MARK: - 畫面特效

    private static func makeVideoComposition(
        for effect: VideoOverlayEffect,
        asset: AVAsset,
        sourceURL: URL
    ) async throws -> AVMutableVideoComposition {
        switch effect {
        case .romanticLove:
            // 先取得整段影片的臉部時間軸（預覽時若已分析過會直接沿用快取）。
            let processor = RomanticLoveFrameProcessor(timeline: await FaceTrackCache.timeline(for: sourceURL))
            // sourceImage 已套用 preferredTransform（直式影片已轉正），與預覽畫面方向一致。
            return try await AVMutableVideoComposition.videoComposition(
                with: asset,
                applyingCIFiltersWithHandler: { request in
                    let time = CMTimeGetSeconds(request.compositionTime)
                    let output = processor.process(request.sourceImage, time: time.isFinite ? time : 0)
                    request.finish(with: output, context: nil)
                }
            )
        case .hussHussHuss:
            let processor = HussHussHussFrameProcessor()
            // 同樣使用已轉正的 sourceImage，晃動與文字框的相對位置都與預覽一致。
            return try await AVMutableVideoComposition.videoComposition(
                with: asset,
                applyingCIFiltersWithHandler: { request in
                    let time = CMTimeGetSeconds(request.compositionTime)
                    let output = processor.process(request.sourceImage, time: time.isFinite ? time : 0)
                    request.finish(with: output, context: nil)
                }
            )
        case .explosion:
            let duration = try await asset.load(.duration).seconds
            let processor = ExplosionFrameProcessor(
                duration: duration,
                footage: await ExplosionFootage.shared(),
                faceTimeline: await FaceTrackCache.timeline(for: sourceURL)
            )
            return try await AVMutableVideoComposition.videoComposition(
                with: asset,
                applyingCIFiltersWithHandler: { request in
                    let time = CMTimeGetSeconds(request.compositionTime)
                    let output = processor.process(request.sourceImage, time: time.isFinite ? time : 0)
                    request.finish(with: output, context: nil)
                }
            )
        case .faceWarp(let kind):
            // 臉部時間軸提供平滑後的下巴／嘴巴／鼻子位置，預覽時若已分析過會直接沿用快取。
            let processor = FaceWarpFrameProcessor(kind: kind, timeline: await FaceTrackCache.timeline(for: sourceURL))
            return try await AVMutableVideoComposition.videoComposition(
                with: asset,
                applyingCIFiltersWithHandler: { request in
                    let time = CMTimeGetSeconds(request.compositionTime)
                    let output = processor.process(request.sourceImage, time: time.isFinite ? time : 0)
                    request.finish(with: output, context: nil)
                }
            )
        case .eyes(let kind):
            let processor = EyeEffectFrameProcessor(kind: kind, timeline: await FaceTrackCache.timeline(for: sourceURL))
            // sourceImage 已套用 preferredTransform，眼睛偵測與繪製都以轉正後的畫面為準，與預覽一致。
            return try await AVMutableVideoComposition.videoComposition(
                with: asset,
                applyingCIFiltersWithHandler: { request in
                    let time = CMTimeGetSeconds(request.compositionTime)
                    let output = processor.process(request.sourceImage, time: time.isFinite ? time : 0)
                    request.finish(with: output, context: nil)
                }
            )
        }
    }

    /// 每次匯出約 20MB；成功後刪除 tmp 內先前的匯出檔，只保留這次的結果（回放與存相簿都用這個檔）。
    private static func removeOldExports(keeping currentURL: URL) {
        let fileManager = FileManager.default
        let directory = fileManager.temporaryDirectory
        guard let files = try? fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else { return }
        for file in files
        where file.lastPathComponent.hasPrefix("sound-overlay-")
            && file.pathExtension == "mp4"
            && file.lastPathComponent != currentURL.lastPathComponent {
            try? fileManager.removeItem(at: file)
        }
    }

    static func saveToPhotoLibrary(videoURL: URL) async throws {
        let accessStatus = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard accessStatus == .authorized || accessStatus == .limited else {
            throw VideoAudioExportError.photoLibraryAccessDenied
        }

        try await withCheckedThrowingContinuation { continuation in
            PHPhotoLibrary.shared().performChanges {
                PHAssetCreationRequest.forAsset().addResource(with: .video, fileURL: videoURL, options: nil)
            } completionHandler: { success, error in
                if success {
                    continuation.resume()
                } else {
                    continuation.resume(throwing: error ?? VideoAudioExportError.photoLibrarySaveFailed)
                }
            }
        }
    }
}

/// 逐段讀取音檔計算峰值，記憶體用量固定。
nonisolated enum AudioPeakMeter {
    private static let chunkFrames: AVAudioFrameCount = 32_768

    static func peak(of url: URL) -> Float {
        guard let file = try? AVAudioFile(forReading: url),
              let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: chunkFrames) else {
            return 1
        }

        var peak: Float = 0
        while file.framePosition < file.length {
            do {
                try file.read(into: buffer, frameCount: chunkFrames)
            } catch {
                return 1
            }
            guard buffer.frameLength > 0, let channels = buffer.floatChannelData else { break }
            let frameCount = Int(buffer.frameLength)
            for channel in 0..<Int(buffer.format.channelCount) {
                let samples = channels[channel]
                for index in 0..<frameCount {
                    peak = max(peak, abs(samples[index]))
                }
            }
        }
        return peak > 0 ? min(peak, 1) : 1
    }
}

/// 以檔名規則在 bundle 內尋找音效：依候選順序，先找完全相同的檔名、再找開頭相符的檔名。
/// 找不到時回傳 nil，由呼叫端決定 fallback，不會 crash。
nonisolated enum BundledSound {
    private static let audioExtensions = ["mp3", "m4a", "wav", "aac", "caf", "aiff"]

    static func url(matching candidates: [String]) -> URL? {
        let available = audioExtensions
            .flatMap { Bundle.main.urls(forResourcesWithExtension: $0, subdirectory: nil) ?? [] }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }

        func baseName(_ url: URL) -> String {
            url.deletingPathExtension().lastPathComponent.lowercased()
        }

        for candidate in candidates.map({ $0.lowercased() }) {
            if let exact = available.first(where: { baseName($0) == candidate }) {
                return exact
            }
            if let prefixed = available.first(where: { baseName($0).hasPrefix(candidate) }) {
                return prefixed
            }
        }
        return nil
    }
}

private enum VideoAudioExportError: LocalizedError {
    case invalidVideoDuration
    case missingVideoTrack
    case missingSoundTrack
    case invalidSoundDuration
    case videoTooShort
    case couldNotCreateCompositionTrack
    case couldNotCreateExportSession
    case unsupportedMP4Export
    case exportFailed
    case photoLibraryAccessDenied
    case photoLibrarySaveFailed

    var errorDescription: String? {
        switch self {
        case .invalidVideoDuration:
            "影片長度無效。"
        case .missingVideoTrack:
            "找不到影片影像軌。"
        case .missingSoundTrack:
            "找不到音效的音訊軌。"
        case .invalidSoundDuration:
            "音效長度無效。"
        case .videoTooShort:
            "影片長度不足，無法在指定時間加入音效。"
        case .couldNotCreateCompositionTrack:
            "無法建立合成軌。"
        case .couldNotCreateExportSession:
            "無法建立影片匯出工作。"
        case .unsupportedMP4Export:
            "此影片無法匯出為 MP4。"
        case .exportFailed:
            "影片匯出失敗。"
        case .photoLibraryAccessDenied:
            "沒有儲存到相簿的權限。"
        case .photoLibrarySaveFailed:
            "無法儲存影片到相簿。"
        }
    }
}
