import AVFoundation
import CoreTransferable
import Observation
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers
import UIKit

@MainActor
@Observable
final class CameraRecorder: NSObject {
    let session = AVCaptureSession()

    private let movieOutput = AVCaptureMovieFileOutput()
    /// startRunning() 會阻塞數百毫秒，放到背景佇列執行，避免主執行緒卡住。
    private nonisolated let sessionQueue = DispatchQueue(label: "CameraRecorder.session")
    /// 目前接在 session 上的鏡頭輸入；切換前／後鏡頭時會替換它。
    private var videoInput: AVCaptureDeviceInput?
    private var maximumDurationTask: Task<Void, Never>?
    /// 監聽 session 中斷／錯誤通知的工作；只建立一次。
    private var sessionObserverTasks: [Task<Void, Never>] = []

    private(set) var isReady = false
    private(set) var isRecording = false
    private(set) var remainingSeconds = 15
    private(set) var recordedVideoURL: URL?
    private(set) var statusMessage = "正在準備鏡頭…"
    /// 目前使用的鏡頭位置（預設前鏡頭）。
    private(set) var cameraPosition: AVCaptureDevice.Position = .front

    /// 開發期給未來的辨識與特效流程使用；此檔案不會被加入 App Target。
    let developmentTestVideoURL: URL? = URL(
        fileURLWithPath: "/Users/115-1student06/Downloads/test.MOV"
    )

    func prepare() async {
        guard !isReady else { return }

        let hasCameraAccess = await requestAccess(for: .video)
        let hasMicrophoneAccess = await requestAccess(for: .audio)

        guard hasCameraAccess, hasMicrophoneAccess else {
            statusMessage = "請在「設定」允許相機與麥克風權限"
            return
        }

        do {
            try configureSession()
            observeSessionNotifications()
            await startSessionIfNeeded()
            isReady = session.isRunning
            statusMessage = isReady ? "按下按鈕開始錄影（最多 15 秒）" : "相機啟動失敗，請稍後再試"
        } catch {
            statusMessage = "無法啟動相機：\(error.localizedDescription)"
        }
    }

    /// 在背景佇列啟動 session（startRunning 會阻塞），已在執行中則不動作。
    private func startSessionIfNeeded() async {
        let session = self.session
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            sessionQueue.async {
                if !session.isRunning {
                    session.startRunning()
                }
                continuation.resume()
            }
        }
    }

    /// 相機服務被系統中斷或重置（來電、其他 App 搶用相機／麥克風、media services 重置）時，
    /// session 會停止；若不處理，之後每次錄影都會得到「Cannot Record」。這裡監聽相關通知並自動恢復。
    private func observeSessionNotifications() {
        guard sessionObserverTasks.isEmpty else { return }
        let center = NotificationCenter.default

        sessionObserverTasks.append(Task { [weak self] in
            for await _ in center.notifications(named: AVCaptureSession.runtimeErrorNotification) {
                await self?.recoverSession(message: "相機發生錯誤，正在重新連線…")
            }
        })

        sessionObserverTasks.append(Task { [weak self] in
            for await _ in center.notifications(named: AVCaptureSession.wasInterruptedNotification) {
                guard let self else { return }
                self.isReady = false
                self.statusMessage = "相機暫時被中斷，恢復後即可繼續錄影"
            }
        })

        sessionObserverTasks.append(Task { [weak self] in
            for await _ in center.notifications(named: AVCaptureSession.interruptionEndedNotification) {
                await self?.recoverSession(message: "相機恢復中…")
            }
        })
    }

    /// 重新啟動 session 並更新狀態。
    private func recoverSession(message: String) async {
        isReady = false
        statusMessage = message
        await startSessionIfNeeded()
        isReady = session.isRunning
        statusMessage = isReady ? "按下按鈕開始錄影（最多 15 秒）" : "相機無法重新啟動，請關閉 App 後再開啟"
    }

    func toggleRecording() {
        isRecording ? stopRecording() : startRecording()
    }

    /// 切換前／後鏡頭；錄影中或相機未就緒時不動作。切換失敗會還原成原本的鏡頭。
    func switchCamera() {
        guard isReady, !movieOutput.isRecording else { return }

        let newPosition: AVCaptureDevice.Position = cameraPosition == .front ? .back : .front
        let oldInput = videoInput

        session.beginConfiguration()
        defer { session.commitConfiguration() }

        if let oldInput {
            session.removeInput(oldInput)
        }

        do {
            try applyVideoInput(for: newPosition)
            cameraPosition = newPosition
        } catch {
            // 還原舊鏡頭，避免畫面變黑
            if let oldInput, session.canAddInput(oldInput) {
                session.addInput(oldInput)
                videoInput = oldInput
                configureVideoConnection(for: cameraPosition)
            }
            statusMessage = "無法切換鏡頭：\(error.localizedDescription)"
        }
    }

    func resetForAnotherRecording() {
        recordedVideoURL = nil
        remainingSeconds = 15
        statusMessage = "按下按鈕開始錄影（最多 15 秒）"
    }

    /// 顯示給使用者的錯誤訊息；非 nil 時 ContentView 會跳出 Alert。
    var alertMessage: String?
    private(set) var isLoadingTestVideo = false

    /// 依序嘗試：developmentTestVideoURL → App Documents/test.MOV → App tmp/test.MOV。
    /// iOS 沙盒通常無法讀取 Mac 的 Downloads，因此後兩者是模擬器／實機的替代位置。
    func loadDevelopmentTestVideo() async {
        let fileManager = FileManager.default
        let fileName = developmentTestVideoURL?.lastPathComponent ?? "test.MOV"
        var candidates: [URL] = []
        if let developmentTestVideoURL {
            candidates.append(developmentTestVideoURL)
        }
        if let documentsURL = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first {
            candidates.append(documentsURL.appendingPathComponent(fileName))
        }
        candidates.append(fileManager.temporaryDirectory.appendingPathComponent(fileName))

        guard let existingURL = candidates.first(where: { fileManager.fileExists(atPath: $0.path) }) else {
            let searched = candidates.map(\.path).joined(separator: "\n")
            alertMessage = "找不到開發測試影片。已搜尋：\n\(searched)\n\n請改用「從相簿選擇影片」。"
            statusMessage = "找不到開發測試影片"
            return
        }

        guard fileManager.isReadableFile(atPath: existingURL.path) else {
            alertMessage = "沒有權限讀取：\(existingURL.path)\n（iOS 沙盒無法讀取 Mac 的檔案，請改用相簿選擇）"
            statusMessage = "無權限讀取開發測試影片"
            return
        }

        await loadVideo(at: existingURL, sourceName: "開發測試影片")
    }

    /// 從 PhotosPicker 選取的影片載入（會先複製到 App tmp/）。
    func loadPickedVideo(_ item: PhotosPickerItem) async {
        isLoadingTestVideo = true
        defer { isLoadingTestVideo = false }
        statusMessage = "正在從相簿載入影片…"

        do {
            guard let movie = try await item.loadTransferable(type: PickedMovie.self) else {
                alertMessage = "無法從相簿取得影片檔案。"
                statusMessage = "相簿影片載入失敗"
                return
            }
            await loadVideo(at: movie.url, sourceName: "相簿測試影片")
        } catch {
            alertMessage = "從相簿載入影片失敗：\(error.localizedDescription)"
            statusMessage = "相簿影片載入失敗"
        }
    }

    /// 確認 AVAsset 可播放且含影像軌後才切換到回放畫面。
    private func loadVideo(at url: URL, sourceName: String) async {
        isLoadingTestVideo = true
        defer { isLoadingTestVideo = false }

        do {
            let asset = AVURLAsset(url: url)
            let isPlayable = try await asset.load(.isPlayable)
            let videoTracks = try await asset.loadTracks(withMediaType: .video)
            guard isPlayable, !videoTracks.isEmpty else {
                alertMessage = "\(sourceName)無法播放或沒有影像軌：\(url.lastPathComponent)"
                statusMessage = "\(sourceName)無法讀取"
                return
            }
        } catch {
            alertMessage = "AVAsset 無法讀取\(sourceName)：\(error.localizedDescription)"
            statusMessage = "\(sourceName)無法讀取"
            return
        }

        recordedVideoURL = url
        statusMessage = "已載入\(sourceName)"
    }

    private func configureSession() throws {
        guard session.inputs.isEmpty else { return }

        session.beginConfiguration()
        defer { session.commitConfiguration() }

        session.sessionPreset = .hd1280x720

        try applyVideoInput(for: cameraPosition)

        guard let microphone = AVCaptureDevice.default(for: .audio) else {
            throw CameraRecorderError.microphoneUnavailable
        }

        let microphoneInput = try AVCaptureDeviceInput(device: microphone)
        guard session.canAddInput(microphoneInput) else {
            throw CameraRecorderError.microphoneInputUnavailable
        }
        session.addInput(microphoneInput)

        guard session.canAddOutput(movieOutput) else {
            throw CameraRecorderError.movieOutputUnavailable
        }
        session.addOutput(movieOutput)
        configureVideoConnection(for: cameraPosition)
    }

    /// 依鏡頭位置建立並加入影像輸入（需在 begin/commitConfiguration 之間呼叫）。
    private func applyVideoInput(for position: AVCaptureDevice.Position) throws {
        guard let camera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position) else {
            throw position == .front ? CameraRecorderError.frontCameraUnavailable : CameraRecorderError.backCameraUnavailable
        }

        let input = try AVCaptureDeviceInput(device: camera)
        guard session.canAddInput(input) else {
            throw CameraRecorderError.cameraInputUnavailable
        }
        session.addInput(input)
        videoInput = input
        configureVideoConnection(for: position)
    }

    /// 設定錄影輸出的方向與鏡像：直式 90°，前鏡頭鏡像、後鏡頭不鏡像。
    /// 必須先關閉 automaticallyAdjustsVideoMirroring，否則設定 isVideoMirrored 會丟出例外而閃退。
    private func configureVideoConnection(for position: AVCaptureDevice.Position) {
        guard let connection = movieOutput.connection(with: .video) else { return }
        if connection.isVideoRotationAngleSupported(90) {
            connection.videoRotationAngle = 90
        }
        if connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = position == .front
        }
    }

    private func startRecording() {
        guard isReady, !movieOutput.isRecording else { return }

        // session 若已被系統停掉，直接錄影會得到「Cannot Record」，先重啟再錄。
        guard session.isRunning, movieOutput.connection(with: .video)?.isActive == true else {
            Task { [weak self] in
                guard let self else { return }
                await self.recoverSession(message: "相機重新連線中…")
                if self.isReady, self.movieOutput.connection(with: .video)?.isActive == true {
                    self.beginRecording()
                }
            }
            return
        }

        beginRecording()
    }

    private func beginRecording() {
        guard !movieOutput.isRecording else { return }

        let outputURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("mov")

        isRecording = true
        remainingSeconds = 15
        statusMessage = "錄影中"

        movieOutput.startRecording(to: outputURL, recordingDelegate: self)

        maximumDurationTask?.cancel()
        maximumDurationTask = Task { [weak self] in
            for second in stride(from: 14, through: 0, by: -1) {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, let self else { return }
                self.remainingSeconds = second
            }
            self?.stopRecording()
        }
    }

    private func stopRecording() {
        guard movieOutput.isRecording else { return }

        maximumDurationTask?.cancel()
        maximumDurationTask = nil
        movieOutput.stopRecording()
        statusMessage = "正在準備回放…"
    }

    private func requestAccess(for mediaType: AVMediaType) async -> Bool {
        await withCheckedContinuation { continuation in
            AVCaptureDevice.requestAccess(for: mediaType) { isGranted in
                continuation.resume(returning: isGranted)
            }
        }
    }
}

extension CameraRecorder: AVCaptureFileOutputRecordingDelegate {
    nonisolated func fileOutput(
        _ output: AVCaptureFileOutput,
        didFinishRecordingTo outputFileURL: URL,
        from connections: [AVCaptureConnection],
        error: Error?
    ) {
        // 有些錯誤（例如達到長度上限、被中斷）發生時檔案其實已完整寫入，需檢查這個 key。
        let finishedSuccessfully: Bool
        if let error {
            finishedSuccessfully = ((error as NSError).userInfo[AVErrorRecordingSuccessfullyFinishedKey] as? Bool) ?? false
        } else {
            finishedSuccessfully = true
        }
        let errorDescription = error?.localizedDescription

        Task { @MainActor [weak self] in
            guard let self else { return }

            self.maximumDurationTask?.cancel()
            self.maximumDurationTask = nil
            self.isRecording = false
            self.remainingSeconds = 15

            guard finishedSuccessfully else {
                try? FileManager.default.removeItem(at: outputFileURL)
                // 錄影失敗多半是 session 被中斷；嘗試自動恢復，讓使用者可以直接再錄一次。
                await self.recoverSession(message: "相機重新連線中…")
                self.statusMessage = "錄影失敗：\(errorDescription ?? "未知錯誤")，請再按一次錄影"
                return
            }

            self.recordedVideoURL = outputFileURL
        }
    }
}

/// PhotosPicker 傳回的影片；系統提供的暫存檔在 closure 結束後會被刪除，因此複製到 App tmp/。
struct PickedMovie: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { movie in
            SentTransferredFile(movie.url)
        } importing: { received in
            let destination = FileManager.default.temporaryDirectory
                .appendingPathComponent("picked-\(UUID().uuidString)")
                .appendingPathExtension(received.file.pathExtension.isEmpty ? "mov" : received.file.pathExtension)
            try FileManager.default.copyItem(at: received.file, to: destination)
            return PickedMovie(url: destination)
        }
    }
}

private enum CameraRecorderError: LocalizedError {
    case frontCameraUnavailable
    case backCameraUnavailable
    case microphoneUnavailable
    case cameraInputUnavailable
    case microphoneInputUnavailable
    case movieOutputUnavailable

    var errorDescription: String? {
        switch self {
        case .frontCameraUnavailable:
            "找不到前鏡頭"
        case .backCameraUnavailable:
            "找不到後鏡頭"
        case .microphoneUnavailable:
            "找不到麥克風"
        case .cameraInputUnavailable:
            "無法加入相機輸入"
        case .microphoneInputUnavailable:
            "無法加入麥克風輸入"
        case .movieOutputUnavailable:
            "無法加入影片輸出"
        }
    }
}

struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession

    func makeUIView(context: Context) -> PreviewView {
        let previewView = PreviewView()
        previewView.previewLayer.session = session
        return previewView
    }

    func updateUIView(_ uiView: PreviewView, context: Context) {
        uiView.previewLayer.session = session
    }
}

final class PreviewView: UIView {
    override class var layerClass: AnyClass {
        AVCaptureVideoPreviewLayer.self
    }

    var previewLayer: AVCaptureVideoPreviewLayer {
        guard let previewLayer = layer as? AVCaptureVideoPreviewLayer else {
            fatalError("PreviewView must use AVCaptureVideoPreviewLayer.")
        }
        return previewLayer
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        // 鏡像交給預覽層的自動鏡像處理：前鏡頭自動鏡像、後鏡頭不鏡像。
        previewLayer.videoGravity = .resizeAspectFill
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}
