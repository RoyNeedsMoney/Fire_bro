import AVKit
import ImageIO
import CoreText
import PhotosUI
import SwiftUI
import UIKit

struct ContentView: View {
    @State private var recorder = CameraRecorder()
    @State private var selectedStyle: MemeStyle = .romanticLove
    /// 我的 B 級片庫（本機收藏），供首頁、首映工作室與片庫頁共用
    @State private var vault = VaultStore()

    var body: some View {
        Group {
            if let recordedVideoURL = recorder.recordedVideoURL {
                PlaybackScreen(
                    videoURL: recordedVideoURL,
                    style: selectedStyle,
                    onRecordAnother: recorder.resetForAnotherRecording
                )
            } else {
                CameraRecordingScreen(recorder: recorder, selectedStyle: $selectedStyle)
            }
        }
        .environment(vault)
        .task {
            await recorder.prepare()
        }
        .task {
            await vault.load()
        }
        // 全 App 使用深色外觀：狀態列文字、系統元件與煤黑背景一致
        .preferredColorScheme(.dark)
        .alert("這段影片不肯合作", isPresented: recorderAlertPresented) {
            Button("好，我再試一次", role: .cancel) {}
        } message: {
            Text(recorder.alertMessage ?? "")
        }
    }

    private var recorderAlertPresented: Binding<Bool> {
        Binding(
            get: { recorder.alertMessage != nil },
            set: { isPresented in
                if !isPresented {
                    recorder.alertMessage = nil
                }
            }
        )
    }
}

/// 首頁：B 級電影海報風格。
/// 資料流程與原本相同——錄影、相簿、範例影片全部交給 CameraRecorder；這裡只負責排版與「直接開啟相機」的全螢幕切換。
private struct CameraRecordingScreen: View {
    let recorder: CameraRecorder
    @Binding var selectedStyle: MemeStyle
    @Environment(VaultStore.self) private var vault
    /// MY B-MOVIE VAULT 全螢幕頁
    @State private var isVaultOpen = false
    @State private var pickedVideoItem: PhotosPickerItem?
    /// 「直接開啟相機」的全螢幕取景模式（純 UI 狀態）。
    /// 首頁取景器與全螢幕取景同一時間只會有一個 CameraPreview，避免同一個 session 掛兩個預覽圖層。
    @State private var isCameraStageOpen = false

    var body: some View {
        ZStack {
            PosterBackdrop()

            // 首頁永遠保持掛載（錄影畫面開啟時只是隱藏），切換時不需要拆掉再重建整個首頁與背景影片。
            home
                .opacity(isCameraStageOpen ? 0 : 1)
                .allowsHitTesting(!isCameraStageOpen)
                .accessibilityHidden(isCameraStageOpen)
                // 整個畫面只有這一個相機預覽，且不會被移除：首頁時對齊取景器，錄影畫面時放大成全螢幕。
                // 避免每次切換都新建 AVCaptureVideoPreviewLayer 造成 session 重新配置而卡頓。
                .backgroundPreferenceValue(ViewfinderAnchorKey.self) { anchor in
                    SharedCameraPreview(
                        session: recorder.session,
                        viewfinderAnchor: anchor,
                        isFullScreen: isCameraStageOpen
                    )
                }

            if isCameraStageOpen {
                CameraStageView(
                    isReady: recorder.isReady,
                    isRecording: recorder.isRecording,
                    remainingSeconds: recorder.remainingSeconds,
                    statusMessage: recorder.statusMessage,
                    style: selectedStyle,
                    cameraPosition: recorder.cameraPosition,
                    onClose: { isCameraStageOpen = false },
                    onToggleRecording: { recorder.toggleRecording() },
                    onSwitchCamera: { recorder.switchCamera() }
                )
                .transition(.opacity)
            }
        }
        .animation(.spring(response: 0.42, dampingFraction: 0.86), value: isCameraStageOpen)
        .background(BMovie.Palette.coal)
        .sensoryFeedback(.impact(weight: .heavy), trigger: recorder.isRecording)
        .fullScreenCover(isPresented: $isVaultOpen) {
            VaultView()
                .environment(vault)
        }
        .onChange(of: pickedVideoItem) { _, newItem in
            guard let newItem else { return }
            Task {
                await recorder.loadPickedVideo(newItem)
                pickedVideoItem = nil
            }
        }
    }

    private var home: some View {
        ZStack {
            // 靜態海報背景（PosterBackdrop）移到 body 最底層，讓共用相機預覽能夾在背景與內容之間。

            // 內容可捲動、錄影列固定在底部：小螢幕（如 iPhone SE）也不會把按鈕擠出畫面。
            ScrollView {
                VStack(spacing: 22) {
                    HomeBrandHeader(
                        isReady: recorder.isReady,
                        isRecording: recorder.isRecording,
                        remainingSeconds: recorder.remainingSeconds
                    )

                    // 品牌角色：THE PINK LEGEND（沒有素材時的提醒台詞）
                    PinkLegendBanner()

                    HomeHeroPoster(
                        isReady: recorder.isReady,
                        isRecording: recorder.isRecording,
                        remainingSeconds: recorder.remainingSeconds,
                        statusMessage: recorder.statusMessage,
                        style: selectedStyle
                    )

                    VaultHomeButton(count: vault.entries.count) {
                        isVaultOpen = true
                    }
                    .disabled(recorder.isRecording)

                    ChooseYourChaosSection(selectedStyle: $selectedStyle)
                        .disabled(recorder.isRecording)

                    VideoInputPanel(
                        pickedVideoItem: $pickedVideoItem,
                        isLoading: recorder.isLoadingTestVideo,
                        isRecording: recorder.isRecording,
                        onOpenCamera: { isCameraStageOpen = true },
                        onLoadSample: {
                            Task { await recorder.loadDevelopmentTestVideo() }
                        }
                    )
                }
                .frame(maxWidth: 560)
                .padding(.horizontal, BMovie.Spacing.screenEdge)
                .padding(.top, BMovie.Spacing.s)
                .padding(.bottom, BMovie.Spacing.xl)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                // 與「直接開啟相機」相同：只負責進入錄影畫面，在錄影畫面裡才真正開始錄影。
                RollCameraBar(
                    isRecording: recorder.isRecording,
                    isEnabled: true,
                    remainingSeconds: recorder.remainingSeconds,
                    statusMessage: recorder.statusMessage
                ) {
                    isCameraStageOpen = true
                }
            }
        }
    }
}

private struct PlaybackScreen: View {
    let style: MemeStyle
    let onRecordAnother: () -> Void

    /// 原始錄影；每次匯出都以它為來源，避免重複匯出時音效疊加在已合成的影片上。
    private let sourceVideoURL: URL
    @State private var playbackURL: URL
    @State private var exportedVideoURL: URL?
    @State private var isExporting = false
    @State private var isSavingToPhotoLibrary = false
    @State private var alertMessage: String?
    @State private var isDebugInfoExpanded = false
    /// Debug 狀態入口：預設隱藏，只有明確開啟開發者模式才顯示。
    private let showsDeveloperTools = DeveloperMode.isEnabled
    /// 影片轉正後的寬 / 高；載入前先用直式 9:16。
    @State private var videoAspectRatio: CGFloat = 9.0 / 16.0
    /// 原始影片長度（秒）；爆炸版用來決定中段爆炸的時間點，載入前為 0。
    @State private var videoDuration: Double = 0
    /// 選到「浪漫戀愛」時預設套用的雙音效組合，可在回放頁微調。
    @State private var romanticMix = RomanticLoveMix()
    /// 片名 / 海報 / 收藏流程（首映工作室）
    @State private var isPremiereStudioOpen = false
    /// 已收藏到片庫的匯出檔（避免同一次匯出被重複收藏）
    @State private var savedToVaultURL: URL?
    @Environment(VaultStore.self) private var vault

    init(videoURL: URL, style: MemeStyle, onRecordAnother: @escaping () -> Void) {
        self.style = style
        self.onRecordAnother = onRecordAnother
        sourceVideoURL = videoURL
        _playbackURL = State(initialValue: videoURL)
    }

    var body: some View {
        ZStack {
            PosterBackdrop()

            GeometryReader { proxy in
                ScrollView {
                    VStack(spacing: BMovie.Spacing.l) {
                        StudioHeader(style: style)

                        let videoSize = videoFrameSize(in: proxy.size)
                        PosterVideoFrame(style: style) {
                            EyeTrackingVideoPlayer(
                                videoURL: playbackURL,
                                // 未開啟開發者模式時，永遠不顯示診斷資訊。
                                showsDebugInfo: showsDeveloperTools && isDebugInfoExpanded,
                                // 匯出後的影片已燒錄特效，只在播放原始影片時即時疊加。
                                effect: playbackURL == sourceVideoURL ? style.playbackEffect : .none
                            )
                            .frame(width: videoSize.width, height: videoSize.height)
                        }
                        .frame(maxWidth: .infinity)

                        stylePanel

                        Button {
                            exportSelectedStyle()
                        } label: {
                            DisasterCTALabel(title: exportButtonTitle, symbol: exportButtonSymbol)
                        }
                        .buttonStyle(DisasterCTAButtonStyle())
                        .disabled(isExporting || isSavingToPhotoLibrary)
                        .padding(.top, BMovie.Spacing.xs)
                        .accessibilityHint("套用效果並匯出影片")

                        // 匯出成功後：進入片名＋海報＋收藏流程
                        if exportedVideoURL != nil, !isExporting {
                            PremiereReadyCard {
                                isPremiereStudioOpen = true
                            }
                            .transition(.scale(scale: 0.9).combined(with: .opacity))
                        }

                        if isExporting {
                            ProgressView("正在施展不必要的魔法……")
                                .tint(BMovie.Palette.explosionYellow)
                                .foregroundStyle(BMovie.Palette.paper)
                                .font(.subheadline.weight(.bold))
                        }

                        VStack(spacing: BMovie.Spacing.m) {
                            if exportedVideoURL != nil {
                                Button {
                                    saveExportedVideoToPhotoLibrary()
                                } label: {
                                    Label(
                                        isSavingToPhotoLibrary ? "儲存中…" : "儲存到相簿",
                                        systemImage: "square.and.arrow.down"
                                    )
                                    .font(BMovie.Typography.buttonTitle)
                                    .lineLimit(1)
                                }
                                .buttonStyle(PosterButtonStyle(kind: .secondary))
                            }

                            Button {
                                onRecordAnother()
                            } label: {
                                Label("再錄一段", systemImage: "arrow.counterclockwise")
                                    .lineLimit(1)
                            }
                            .buttonStyle(LowKeyButtonStyle())
                        }
                        .disabled(isExporting || isSavingToPhotoLibrary)

                        if showsDeveloperTools {
                            // Debug 預設收合；展開才顯示診斷文字與眼睛紅圈，平常不和特效重疊。
                            // 預設隱藏，只有明確開啟開發者模式（-developerModeEnabled YES）時才出現。
                            DisclosureGroup("Debug 狀態", isExpanded: $isDebugInfoExpanded) {
                                Text("展開後會在影片左上角顯示追蹤診斷資訊，並以紅圈標出 Vision 偵測到的眼睛（紅圈不會出現在匯出影片中）。")
                                    .font(.caption)
                                    .foregroundStyle(.white.opacity(0.7))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.top, 4)
                            }
                            .tint(.red.opacity(0.85))
                            .foregroundStyle(.white)
                            .padding(12)
                            .background(.black.opacity(0.48), in: RoundedRectangle(cornerRadius: 12))
                        }
                    }
                    .padding(.horizontal, BMovie.Spacing.l)
                    .padding(.vertical, BMovie.Spacing.l)
                    .padding(.bottom, BMovie.Spacing.xl)
                }
                .scrollIndicators(.hidden)
            }
        }
        .task(id: sourceVideoURL) {
            await loadVideoAspectRatio()
        }
        .fullScreenCover(isPresented: $isPremiereStudioOpen) {
            if let exportedVideoURL {
                PremiereStudioView(
                    videoURL: exportedVideoURL,
                    style: style,
                    isAlreadySaved: savedToVaultURL == exportedVideoURL,
                    onSaved: { savedToVaultURL = exportedVideoURL }
                )
                .environment(vault)
            }
        }
        .alert("片場快報", isPresented: alertPresented) {
            Button("好", role: .cancel) {}
        } message: {
            Text(alertMessage ?? "")
        }
    }

    @ViewBuilder
    private var stylePanel: some View {
        switch style {
        case .romanticLove:
            RomanticLoveMixPanel(mix: $romanticMix)
                .disabled(isExporting)
        case .hussHussHuss:
            HussHussHussMixPanel()
        case .eyeLightning:
            EyeLightningMixPanel()
        case .womenchi:
            WomenchiMixPanel()
        case .explosion:
            ExplosionMixPanel(schedule: ExplosionTimeline(duration: videoDuration))
        case .pointyChin, .bigMouth, .pointyNose:
            if let kind = style.faceWarpKind {
                FaceWarpMixPanel(style: style, mix: FaceWarpMix(kind: kind))
            }
        }
    }

    private func exportSelectedStyle() {
        switch style {
        case .romanticLove:
            exportRomanticLoveVideo()
        case .hussHussHuss:
            exportHussHussHussVideo()
        case .eyeLightning:
            exportEyeLightningVideo()
        case .womenchi:
            exportWomenchiVideo()
        case .explosion:
            exportExplosionVideo()
        case .pointyChin, .bigMouth, .pointyNose:
            if let kind = style.faceWarpKind {
                exportFaceWarpVideo(kind)
            }
        }
    }

    /// 影片框依影片實際長寬比（已套用 preferredTransform）調整，避免直式／橫式影片出現大片黑邊；
    /// 高度最多佔畫面約 60%，小螢幕上下方的按鈕不會被擠出去。
    /// 寬度扣除左右邊距 32pt、海報框 12pt 與硬邊陰影 6pt。
    private func videoFrameSize(in container: CGSize) -> CGSize {
        let availableWidth = max(container.width - 32 - 18, 1)
        let maxHeight = max(container.height * 0.6, 240)
        let aspect = max(videoAspectRatio, 0.1)
        var width = availableWidth
        var height = width / aspect
        if height > maxHeight {
            height = maxHeight
            width = height * aspect
        }
        return CGSize(width: width.rounded(), height: height.rounded())
    }

    /// 讀取影片轉正後的寬高比；讀不到時維持預設的 9:16。
    private func loadVideoAspectRatio() async {
        do {
            let asset = AVURLAsset(url: sourceVideoURL)
            if let duration = try? await asset.load(.duration).seconds, duration.isFinite {
                videoDuration = duration
            }
            guard let track = try await asset.loadTracks(withMediaType: .video).first else { return }
            let (naturalSize, transform) = try await track.load(.naturalSize, .preferredTransform)
            let oriented = CGRect(origin: .zero, size: naturalSize).applying(transform)
            guard oriented.width > 0, oriented.height > 0 else { return }
            videoAspectRatio = abs(oriented.width) / abs(oriented.height)
        } catch {
            print("讀取影片長寬比失敗：\(error.localizedDescription)")
        }
    }

    private var alertPresented: Binding<Bool> {
        Binding(
            get: { alertMessage != nil },
            set: { isPresented in
                if !isPresented {
                    alertMessage = nil
                }
            }
        )
    }

    private var isRomanticLove: Bool { style == .romanticLove }

    private var exportButtonTitle: String {
        // 改為 B 級電影宣傳式標題；按鈕副標仍標示「套用效果並匯出」。
        style.disasterTitle
    }

    private var exportButtonSymbol: String {
        switch style {
        case .romanticLove: "heart.circle.fill"
        case .hussHussHuss: "flame.circle.fill"
        case .eyeLightning: "bolt.circle.fill"
        case .womenchi: "drop.circle.fill"
        case .explosion: "burst.fill"
        case .pointyChin: "arrowtriangle.down.circle.fill"
        case .bigMouth: "mouth.fill"
        case .pointyNose: "arrowtriangle.right.circle.fill"
        }
    }

    /// 所有風格共用的匯出流程：以原始影片為來源混音＋燒錄特效，成功後載入匯出影片。
    /// missingSounds 非空時（找不到指定音檔）仍會用找得到的音效匯出，並在結果訊息中提醒。
    private func runExport(
        originalVolume: Float,
        clips: [AudioMixClip],
        videoEffect: VideoOverlayEffect?,
        styleName: String,
        missingSounds: [String] = []
    ) {
        isExporting = true
        Task { @MainActor in
            do {
                let outputURL = try await VideoAudioExporter.export(
                    videoURL: sourceVideoURL,
                    originalVolume: originalVolume,
                    clips: clips,
                    // 所有軌道同時播放時的峰值壓在 100% 以內，避免爆音。
                    maxTotalGain: 1.0,
                    videoEffect: videoEffect
                )
                withAnimation(.spring(response: 0.4, dampingFraction: 0.7)) {
                    exportedVideoURL = outputURL
                }
                playbackURL = outputURL
                // 成功訊息改由下方的 PremiereReadyCard 呈現；只有缺音效時才跳出提醒。
                if !missingSounds.isEmpty {
                    alertMessage = "已載入\(styleName)影片。\n（找不到音效：\(missingSounds.joined(separator: "、"))，已略過）"
                }
            } catch {
                alertMessage = "爆炸失敗了，迷因沒做成。\n原因：\(error.localizedDescription)\n請再按一次匯出，或換一段影片試試。"
            }
            isExporting = false
        }
    }

    /// huss huss huss：faaah 0.0s 破題 → 0.4s 接上 huss-huss-huss-phonk 背景節奏，
    /// 並燒錄畫面晃動與 POV 白底黑字文字框（不套用浪漫戀愛特效）。
    private func exportHussHussHussVideo() {
        let mix = HussHussHussMix()
        var clips: [AudioMixClip] = []
        var missing: [String] = []

        if let faaahURL = HussHussHussSounds.faaahURL {
            clips.append(AudioMixClip(url: faaahURL, start: .at(mix.faaahStart), volume: mix.faaahVolume, fadeInDuration: 0.02))
        } else {
            missing.append("faaah")
        }
        if let phonkURL = HussHussHussSounds.phonkURL {
            clips.append(AudioMixClip(url: phonkURL, start: .at(mix.phonkStart), volume: mix.phonkVolume, fadeInDuration: mix.phonkFadeIn))
        } else {
            missing.append("huss-huss-huss-phonk")
        }

        runExport(
            originalVolume: mix.originalVolume,
            clips: clips,
            videoEffect: .hussHussHuss,
            styleName: " huss huss huss ",
            missingSounds: missing
        )
    }

    /// 我的眼睛有閃電：g-toilet-lasers 從 0.0s 開始＋Vision 鎖定雙眼放出閃電。
    private func exportEyeLightningVideo() {
        let mix = EyeLightningMix()
        var clips: [AudioMixClip] = []
        var missing: [String] = []

        if let lasersURL = EyeLightningSounds.lasersURL {
            // 雷射音效（8.4 秒）比影片短時循環補滿，結尾淡出。
            clips.append(AudioMixClip(url: lasersURL, start: .at(mix.lasersStart), volume: mix.lasersVolume, fadeInDuration: 0.05, loops: true))
        } else {
            missing.append("g-toilet-lasers")
        }

        runExport(
            originalVolume: mix.originalVolume,
            clips: clips,
            videoEffect: .eyes(.lightning),
            styleName: "眼睛閃電",
            missingSounds: missing
        )
    }

    /// womenchi：wo-men-chi 從 0.0s 淡入＋憂鬱色調／雨／眼淚／Sad Cry Sticker 燒錄。
    private func exportWomenchiVideo() {
        let mix = WomenchiMix()
        var clips: [AudioMixClip] = []
        var missing: [String] = []

        if let songURL = WomenchiSounds.songURL {
            clips.append(AudioMixClip(url: songURL, start: .at(mix.songStart), volume: mix.songVolume, fadeInDuration: mix.songFadeIn))
        } else {
            missing.append("wo-men-chi")
        }

        runExport(
            originalVolume: mix.originalVolume,
            clips: clips,
            videoEffect: .eyes(.womenchiTears),
            styleName: " womenchi ",
            missingSounds: missing
        )
    }

    /// 爆炸版：dun-dun-dun 倒數（最後一下重音後 0.5 秒爆炸）→ 影片中段 short-explotion＋minecraft-explosion，
    /// 並燒錄推近、火球煙霧、閃白狂震、焦黑與墨鏡。爆炸時間點由影片長度決定，與畫面共用 ExplosionTimeline。
    private func exportExplosionVideo() {
        let mix = ExplosionMix()
        let knownDuration = videoDuration
        let sourceVideoURL = sourceVideoURL
        isExporting = true
        Task { @MainActor in
            var duration = knownDuration
            if duration <= 0 {
                duration = (try? await AVURLAsset(url: sourceVideoURL).load(.duration).seconds) ?? 0
            }
            let schedule = ExplosionTimeline(duration: duration)
            var clips: [AudioMixClip] = []
            var missing: [String] = []

            if let dunURL = ExplosionSounds.dunDunDunURL {
                clips.append(AudioMixClip(url: dunURL, start: .at(schedule.dunStart), volume: mix.dunVolume, fadeInDuration: 0.02))
            } else {
                missing.append("dun-dun-dun")
            }
            if let shortURL = ExplosionSounds.shortExplosionURL {
                clips.append(AudioMixClip(url: shortURL, start: .at(schedule.boomTime), volume: mix.shortBoomVolume))
            } else {
                missing.append("short-explotion")
            }
            if let minecraftURL = ExplosionSounds.minecraftExplosionURL {
                clips.append(AudioMixClip(url: minecraftURL, start: .at(schedule.boomTime), volume: mix.minecraftVolume))
            } else {
                missing.append("minecraft-explosion")
            }

            runExport(
                originalVolume: mix.originalVolume,
                clips: clips,
                videoEffect: .explosion,
                styleName: "爆炸版",
                missingSounds: missing
            )
        }
    }

    /// 尖下巴／大嘴巴／尖鼻子：vine-boom 0.0s 破題（與變形「啵」出來同步）→ 接上各自的主題音效，
    /// 並以 shader 局部座標偏移燒錄臉部變形。
    private func exportFaceWarpVideo(_ kind: FaceWarpKind) {
        let mix = FaceWarpMix(kind: kind)
        var clips: [AudioMixClip] = []
        var missing: [String] = []

        if let vineBoomURL = FaceWarpSounds.vineBoomURL {
            clips.append(AudioMixClip(url: vineBoomURL, start: .at(mix.vineBoomStart), volume: mix.vineBoomVolume))
        } else {
            missing.append("vine-boom")
        }
        if let themeURL = kind.themeSoundURL {
            clips.append(AudioMixClip(url: themeURL, start: .at(mix.themeStart), volume: mix.themeVolume, fadeInDuration: 0.03))
        } else {
            missing.append(kind.themeSoundFallbackName)
        }

        runExport(
            originalVolume: mix.originalVolume,
            clips: clips,
            videoEffect: .faceWarp(kind),
            styleName: style.title,
            missingSounds: missing
        )
    }

    /// 浪漫戀愛：anime-ahh → careless（重疊淡入）＋粉紅泡泡／腮紅／玻璃紙特效燒錄。
    private func exportRomanticLoveVideo() {
        let mix = romanticMix
        var clips: [AudioMixClip] = []
        var missing: [String] = []

        if let animeAhhURL = RomanticLoveSounds.animeAhhURL {
            clips.append(AudioMixClip(
                url: animeAhhURL,
                start: .at(mix.animeAhhStart),
                volume: Float(mix.animeAhhVolume),
                fadeInDuration: 0.03
            ))
        } else {
            missing.append("anime-ahh")
        }
        if let carelessURL = RomanticLoveSounds.carelessURL {
            // 找不到 anime-ahh 時，careless 改為從 anime-ahh 原本的開始時間播放。
            clips.append(AudioMixClip(
                url: carelessURL,
                start: clips.isEmpty ? .at(mix.animeAhhStart) : .afterPrevious(overlap: mix.carelessOverlap),
                volume: Float(mix.carelessVolume),
                fadeInDuration: mix.carelessFadeIn
            ))
        } else {
            missing.append("careless*")
        }

        runExport(
            originalVolume: Float(mix.originalVolume),
            clips: clips,
            videoEffect: .romanticLove,
            styleName: "浪漫戀愛特效",
            missingSounds: missing
        )
    }

    private func saveExportedVideoToPhotoLibrary() {
        guard let exportedVideoURL else {
            alertMessage = "還沒有可以儲存的迷因，請先按上方按鈕套用特效並匯出。"
            return
        }

        isSavingToPhotoLibrary = true
        Task { @MainActor in
            do {
                try await VideoAudioExporter.saveToPhotoLibrary(videoURL: exportedVideoURL)
                alertMessage = "已儲存到相簿，快去炫耀吧！"
            } catch {
                alertMessage = "存不進相簿……\n原因：\(error.localizedDescription)\n請到「設定 › 隱私權與安全性 › 照片」允許本 App 加入照片後再試一次。"
            }
            isSavingToPhotoLibrary = false
        }
    }
}

/// 「浪漫戀愛」雙音效的可調參數；預設值即為選到此風格時自動套用的組合。
private struct RomanticLoveMix {
    var originalVolume = 0.45
    var animeAhhVolume = 0.85
    var carelessVolume = 0.75
    /// anime-ahh 開始時間：0.0 或 0.5 秒。
    var animeAhhStart = 0.0
    /// careless 與 anime-ahh 結尾重疊的秒數（0 = 緊接著播放）。
    var carelessOverlap = 0.3
    var carelessFadeIn = 1.0
}

/// 「huss huss huss」雙音效的固定組合（切換到此風格時自動套用）。
private struct HussHussHussMix {
    let originalVolume: Float = 0.35
    let faaahVolume: Float = 0.80
    let phonkVolume: Float = 0.75
    /// faaah 開場破題。
    let faaahStart = 0.0
    /// phonk 稍微錯開，接在 faaah 之後作為背景節奏；畫面節奏晃動也從這裡開始。
    let phonkStart = HussScreenShake.phonkStart
    let phonkFadeIn = 0.25
}

/// womenchi 的固定音效組合。wo-men-chi 峰值約 -2.6 dBFS，與原音相加接近但不超過 100%。
private struct WomenchiMix {
    let originalVolume: Float = 0.35
    let songVolume: Float = 0.80
    let songStart = 0.0
    let songFadeIn = 0.3
}

private struct WomenchiMixPanel: View {
    private let mix = WomenchiMix()
    private let songURL = WomenchiSounds.songURL
    private let accent = MemeStyle.womenchi.studioAccent

    var body: some View {
        MixerConsole(
            style: .womenchi,
            advancedSummary: String(format: "開始 %.1fs・淡入 %.1fs", mix.songStart, mix.songFadeIn),
            footnote: "藍灰憂鬱色調＋雨絲＋右下角 Sad Cry Sticker；Vision 鎖定雙眼後會流下眼淚。"
        ) {
            FixedMixerChannel(name: "原音", symbol: "waveform", accent: BMovie.Palette.paper, level: Double(mix.originalVolume))
            FixedMixerChannel(
                name: SoundDisplayName.name(for: songURL, fallback: "Wo Men Chi"),
                symbol: "cloud.rain.fill",
                accent: accent,
                level: Double(mix.songVolume),
                warning: songURL == nil ? "找不到音檔，將只保留原音" : nil
            )
        } advanced: {
            AdvancedParameterRow(title: "音效開始時間", caption: "從影片第幾秒開始", accent: accent, valueText: String(format: "%.1f 秒", mix.songStart))
            AdvancedParameterRow(title: "音效淡入時間", caption: "音量由小漸大的長度", accent: accent, valueText: String(format: "%.1f 秒", mix.songFadeIn))
        }
    }
}

/// 「我的眼睛有閃電」的固定音效組合。g-toilet-lasers 峰值約 -4 dBFS，與原音相加不會超過 100%。
private struct EyeLightningMix {
    let originalVolume: Float = 0.40
    let lasersVolume: Float = 0.75
    let lasersStart = 0.0
}

private struct EyeLightningMixPanel: View {
    private let mix = EyeLightningMix()
    private let lasersURL = EyeLightningSounds.lasersURL
    private let accent = MemeStyle.eyeLightning.studioAccent

    var body: some View {
        MixerConsole(
            style: .eyeLightning,
            advancedSummary: String(format: "開始 %.1fs", mix.lasersStart),
            footnote: "Vision 鎖定雙眼後，鏡片與眼睛塗滿白光、沿臉朝向射出帶滋滋電弧的螢光柱並劈出閃電；沒偵測到臉時會淡出。"
        ) {
            FixedMixerChannel(name: "原音", symbol: "waveform", accent: BMovie.Palette.paper, level: Double(mix.originalVolume))
            FixedMixerChannel(
                name: SoundDisplayName.name(for: lasersURL, fallback: "Toilet Lasers"),
                symbol: "bolt.fill",
                accent: accent,
                level: Double(mix.lasersVolume),
                warning: lasersURL == nil ? "找不到雷射音效，將只保留原音" : nil
            )
        } advanced: {
            AdvancedParameterRow(title: "音效開始時間", caption: "從影片第幾秒開始", accent: accent, valueText: String(format: "%.1f 秒", mix.lasersStart))
        }
    }
}

private struct HussHussHussMixPanel: View {
    private let mix = HussHussHussMix()
    private let faaahURL = HussHussHussSounds.faaahURL
    private let phonkURL = HussHussHussSounds.phonkURL
    private let accent = MemeStyle.hussHussHuss.studioAccent

    var body: some View {
        MixerConsole(
            style: .hussHussHuss,
            advancedSummary: String(format: "開始 %.1fs / %.1fs・淡入 %.2fs", mix.faaahStart, mix.phonkStart, mix.phonkFadeIn),
            footnote: "畫面會隨 faaah 衝擊與 phonk 節奏晃動，中上方疊加固定的 POV 文字框：「\(HussPOVCaptionRenderer.caption)」。音量總和自動壓在 100% 以內，超過影片長度會截斷並淡出。"
        ) {
            FixedMixerChannel(name: "原音", symbol: "waveform", accent: BMovie.Palette.paper, level: Double(mix.originalVolume))
            FixedMixerChannel(
                name: SoundDisplayName.name(for: faaahURL, fallback: "FAAAH!"),
                symbol: "megaphone.fill",
                accent: BMovie.Palette.explosionYellow,
                level: Double(mix.faaahVolume),
                warning: faaahURL == nil ? "找不到 faaah 音檔" : nil
            )
            FixedMixerChannel(
                name: SoundDisplayName.name(for: phonkURL, fallback: "Huss Huss Phonk"),
                symbol: "flame.fill",
                accent: accent,
                level: Double(mix.phonkVolume),
                warning: phonkURL == nil ? "找不到 phonk 音檔" : nil
            )
        } advanced: {
            AdvancedParameterRow(title: "FAAAH! 開始時間", caption: "開場破題", accent: accent, valueText: String(format: "%.1f 秒", mix.faaahStart))
            AdvancedParameterRow(title: "Phonk 開始時間", caption: "接在 FAAAH! 之後，畫面晃動同步開始", accent: accent, valueText: String(format: "%.1f 秒", mix.phonkStart))
            AdvancedParameterRow(title: "Phonk 淡入時間", caption: "音量由小漸大的長度", accent: accent, valueText: String(format: "%.2f 秒", mix.phonkFadeIn))
        }
    }
}

/// 爆炸版的固定音效組合；三軌與原音同時播放時的峰值由匯出端自動壓在 100% 以內。
private struct ExplosionMix {
    let originalVolume: Float = 0.35
    let dunVolume: Float = 0.7
    let shortBoomVolume: Float = 0.7
    let minecraftVolume: Float = 0.8
}

private struct ExplosionMixPanel: View {
    let schedule: ExplosionTimeline

    private let mix = ExplosionMix()
    private let dunURL = ExplosionSounds.dunDunDunURL
    private let shortURL = ExplosionSounds.shortExplosionURL
    private let minecraftURL = ExplosionSounds.minecraftExplosionURL
    private let accent = MemeStyle.explosion.studioAccent

    var body: some View {
        MixerConsole(
            style: .explosion,
            advancedSummary: String(format: "倒數 %.1fs・爆炸 %.1fs・墨鏡 %.1fs", schedule.dunStart, schedule.boomTime, schedule.sunglassesTime),
            footnote: "dun-dun-dun 每一下重音畫面往臉推近一階，影片中段爆炸：閃白、狂震、火球煙霧與 KABOOM! 字卡；之後畫面焦黑、臉上沾滿煤灰，墨鏡從天而降戴到眼睛上。"
        ) {
            FixedMixerChannel(name: "原音", symbol: "waveform", accent: BMovie.Palette.paper, level: Double(mix.originalVolume))
            FixedMixerChannel(
                name: SoundDisplayName.name(for: dunURL, fallback: "Dun Dun Dun"),
                symbol: "music.note",
                accent: BMovie.Palette.fireRed,
                level: Double(mix.dunVolume),
                warning: dunURL == nil ? "找不到 dun-dun-dun 音檔" : nil
            )
            FixedMixerChannel(
                name: SoundDisplayName.name(for: shortURL, fallback: "Short Explosion"),
                symbol: "burst.fill",
                accent: BMovie.Palette.explosionYellow,
                level: Double(mix.shortBoomVolume),
                warning: shortURL == nil ? "找不到 short-explotion 音檔" : nil
            )
            FixedMixerChannel(
                name: SoundDisplayName.name(for: minecraftURL, fallback: "Blocky Explosion"),
                symbol: "flame.fill",
                accent: accent,
                level: Double(mix.minecraftVolume),
                warning: minecraftURL == nil ? "找不到 minecraft-explosion 音檔" : nil
            )
        } advanced: {
            AdvancedParameterRow(title: "倒數開始時間", caption: "dun-dun-dun 三下重音、畫面逐步推近", accent: accent, valueText: String(format: "%.1f 秒", schedule.dunStart))
            AdvancedParameterRow(title: "爆炸時間", caption: "影片中段，兩種爆炸音效同時引爆", accent: accent, valueText: String(format: "%.1f 秒", schedule.boomTime))
            AdvancedParameterRow(title: "墨鏡登場", caption: "爆炸後 1.3 秒從天而降", accent: accent, valueText: String(format: "%.1f 秒", schedule.sunglassesTime))
        }
    }
}

/// 臉部變形三種模式共用的音效組合：vine-boom 破題＋主題音效。
private struct FaceWarpMix {
    let kind: FaceWarpKind
    let originalVolume: Float = 0.4
    let vineBoomVolume: Float = 0.8
    let vineBoomStart = 0.0
    let themeVolume: Float = 0.75
    /// 主題音效接在 vine-boom 衝擊之後。
    let themeStart = 0.35
}

private struct FaceWarpMixPanel: View {
    let style: MemeStyle
    let mix: FaceWarpMix

    private let vineBoomURL = FaceWarpSounds.vineBoomURL

    var body: some View {
        let accent = style.studioAccent
        let themeURL = mix.kind.themeSoundURL
        MixerConsole(
            style: style,
            advancedSummary: String(format: "開始 %.1fs / %.2fs", mix.vineBoomStart, mix.themeStart),
            footnote: mix.kind.footnote
        ) {
            FixedMixerChannel(name: "原音", symbol: "waveform", accent: BMovie.Palette.paper, level: Double(mix.originalVolume))
            FixedMixerChannel(
                name: SoundDisplayName.name(for: vineBoomURL, fallback: "Vine Boom"),
                symbol: "speaker.wave.3.fill",
                accent: BMovie.Palette.explosionYellow,
                level: Double(mix.vineBoomVolume),
                warning: vineBoomURL == nil ? "找不到 vine-boom 音檔" : nil
            )
            FixedMixerChannel(
                name: SoundDisplayName.name(for: themeURL, fallback: mix.kind.themeSoundFallbackName),
                symbol: mix.kind.themeSoundSymbol,
                accent: accent,
                level: Double(mix.themeVolume),
                warning: themeURL == nil ? "找不到主題音檔，將只保留 vine-boom" : nil
            )
        } advanced: {
            AdvancedParameterRow(title: "Vine Boom 開始時間", caption: "與臉部變形「啵」出來同步", accent: accent, valueText: String(format: "%.1f 秒", mix.vineBoomStart))
            AdvancedParameterRow(title: "主題音效開始時間", caption: "接在 Vine Boom 衝擊之後", accent: accent, valueText: String(format: "%.2f 秒", mix.themeStart))
        }
    }
}

private struct RomanticLoveMixPanel: View {
    @Binding var mix: RomanticLoveMix

    private let animeAhhURL = RomanticLoveSounds.animeAhhURL
    private let carelessURL = RomanticLoveSounds.carelessURL
    private let accent = MemeStyle.romanticLove.studioAccent

    var body: some View {
        MixerConsole(
            style: .romanticLove,
            advancedSummary: String(
                format: "開始 %.1fs・重疊 %.1fs・淡入 %.1fs",
                mix.animeAhhStart, mix.carelessOverlap, mix.carelessFadeIn
            ),
            footnote: "三軌同時播放的音量總和會自動壓在 100% 以內；超過影片長度的部分會截斷並淡出。"
        ) {
            // 簡易控制：三軌音量（Binding、範圍與顯示倍率與改版前相同）。
            MixerChannelStrip(
                name: "原音",
                symbol: "waveform",
                accent: BMovie.Palette.pearlPink,
                value: $mix.originalVolume,
                range: 0...1
            )
            MixerChannelStrip(
                name: SoundDisplayName.name(for: animeAhhURL, fallback: "Anime AHH"),
                symbol: "sparkles",
                accent: accent,
                value: $mix.animeAhhVolume,
                range: 0...1,
                warning: animeAhhURL == nil ? "找不到 anime-ahh 音檔" : nil
            )
            MixerChannelStrip(
                name: SoundDisplayName.name(for: carelessURL, fallback: "Careless Whisper"),
                symbol: "heart.fill",
                accent: BMovie.Palette.roseRed,
                value: $mix.carelessVolume,
                range: 0...1,
                warning: carelessURL == nil ? "找不到 careless 音檔" : nil
            )
        } advanced: {
            VStack(alignment: .leading, spacing: 6) {
                Text("音效開始時間")
                    .font(.subheadline.weight(.heavy))
                    .foregroundStyle(BMovie.Palette.paper)
                Text("Anime AHH 從影片第幾秒開始")
                    .font(.caption2)
                    .foregroundStyle(BMovie.Palette.mutedText)
                Picker("anime-ahh 開始", selection: $mix.animeAhhStart) {
                    Text("0.0 秒開始").tag(0.0)
                    Text("0.5 秒開始").tag(0.5)
                }
                .pickerStyle(.segmented)
            }
            AdvancedParameterSlider(
                title: "音效重疊時間",
                caption: "Careless Whisper 提早切入、與 Anime AHH 重疊",
                accent: accent,
                value: $mix.carelessOverlap,
                range: 0...1.5
            )
            AdvancedParameterSlider(
                title: "音效淡入時間",
                caption: "Careless Whisper 音量由小漸大的長度",
                accent: accent,
                value: $mix.carelessFadeIn,
                range: 0...3
            )
        }
    }
}

/// 迷因風格。識別名稱（rawValue / title）維持不變（片庫以 rawValue 儲存），新風格一律加在最後。
/// 首頁卡片的視覺資訊放在下方的 extension。
enum MemeStyle: String, CaseIterable, Identifiable {
    case romanticLove
    case womenchi
    case hussHussHuss
    case eyeLightning
    case explosion
    case pointyChin
    case bigMouth
    case pointyNose

    var id: Self { self }

    var title: String {
        switch self {
        case .romanticLove:
            "浪漫戀愛"
        case .womenchi:
            "womenchi"
        case .hussHussHuss:
            "huss huss huss"
        case .eyeLightning:
            "我的眼睛有閃電"
        case .explosion:
            "爆炸版"
        case .pointyChin:
            "尖下巴"
        case .bigMouth:
            "大嘴巴"
        case .pointyNose:
            "尖鼻子"
        }
    }

    /// 臉部變形類風格對應的變形種類；其他風格為 nil。
    var faceWarpKind: FaceWarpKind? {
        switch self {
        case .pointyChin: .pointyChin
        case .bigMouth: .bigMouth
        case .pointyNose: .pointyNose
        case .romanticLove, .womenchi, .hussHussHuss, .eyeLightning, .explosion: nil
        }
    }
}

// MARK: - 迷因風格的視覺資訊

extension MemeStyle {
    /// 回放原始影片時即時疊加的特效（與匯出燒錄的特效一致）。
    var playbackEffect: PlaybackEffect {
        switch self {
        case .romanticLove: .romanticLove
        case .hussHussHuss: .hussHussHuss
        case .eyeLightning: .eyes(.lightning)
        case .womenchi: .eyes(.womenchiTears)
        case .explosion: .explosion
        case .pointyChin: .faceWarp(.pointyChin)
        case .bigMouth: .faceWarp(.bigMouth)
        case .pointyNose: .faceWarp(.pointyNose)
        }
    }

    /// 卡片上顯示的海報標題（英文名稱以大寫呈現，名稱本身不變）。
    var posterTitle: String {
        switch self {
        case .romanticLove, .eyeLightning, .explosion, .pointyChin, .bigMouth, .pointyNose: title
        case .womenchi, .hussHussHuss: title.uppercased()
        }
    }

    /// 卡片副標：一句話說明會發生什麼事。
    var tagline: String {
        switch self {
        case .romanticLove: "粉紅泡泡・腮紅・濾鏡戀愛腦"
        case .womenchi: "邪典氣場・大雨・眼淚潰堤"
        case .hussHussHuss: "畫面狂震・POV・失控 phonk"
        case .eyeLightning: "雙眼放電・雷射光柱・超能力"
        case .explosion: "倒數推近・中段爆炸・墨鏡登場"
        case .pointyChin: "下巴尖到可以戳人"
        case .bigMouth: "嘴巴放大 300%・吞掉整張臉"
        case .pointyNose: "說謊鼻・鼻子尖到凸出來"
        }
    }

    /// 選取後的說明文字（列出實際會套用的音效與特效）。
    var effectSummary: String {
        switch self {
        case .romanticLove:
            "雙音效＋粉紅泡泡＋腮紅＋粉紅玻璃紙"
        case .hussHussHuss:
            "faaah＋phonk 雙音效＋畫面晃動＋POV 文字框"
        case .womenchi:
            "wo-men-chi＋憂鬱色調＋雨＋眼淚＋Sad Cry Sticker"
        case .eyeLightning:
            "g-toilet-lasers＋白色鏡片＋螢光柱＋閃電"
        case .explosion:
            "dun-dun-dun＋雙爆炸音效＋推近＋火球煙霧＋焦黑＋墨鏡"
        case .pointyChin:
            "vine-boom＋rizz＋下巴尖錐變形"
        case .bigMouth:
            "vine-boom＋gang-guan-luo-di＋嘴巴放大 300%"
        case .pointyNose:
            "vine-boom＋dun-dun-dun＋鼻子凸出變形"
        }
    }

    /// 選取時跳出的狀聲詞。
    var impactWord: String {
        switch self {
        case .romanticLove: "KYAA!"
        case .womenchi: "QQ!"
        case .hussHussHuss: "HUSS!"
        case .eyeLightning: "ZAP!"
        case .explosion: "KABOOM!"
        case .pointyChin: "SHARP!"
        case .bigMouth: "AHHH!"
        case .pointyNose: "BOING!"
        }
    }

    var symbolName: String {
        switch self {
        case .romanticLove: "heart.fill"
        case .womenchi: "cloud.rain.fill"
        case .hussHussHuss: "flame.fill"
        case .eyeLightning: "bolt.fill"
        case .explosion: "burst.fill"
        case .pointyChin: "arrowtriangle.down.fill"
        case .bigMouth: "mouth.fill"
        case .pointyNose: "nose.fill"
        }
    }

    /// 卡片底色漸層（上 → 下）
    var gradientColors: [Color] {
        switch self {
        case .romanticLove:
            [BMovie.Palette.romancePink, Color(hex: 0x7A1442)]
        case .womenchi:
            [BMovie.Palette.cultPurple, Color(hex: 0x1A0A2E)]
        case .hussHussHuss:
            [BMovie.Palette.lavaOrange, BMovie.Palette.fireRed, Color(hex: 0x3A0A02)]
        case .eyeLightning:
            [BMovie.Palette.electricBlue, Color(hex: 0x0A1F4A)]
        case .explosion:
            [BMovie.Palette.explosionYellow, BMovie.Palette.lavaOrange, Color(hex: 0x2A0A00)]
        case .pointyChin:
            [Color(hex: 0x2EE6D6), Color(hex: 0x063E44)]
        case .bigMouth:
            [Color(hex: 0xFF4D6D), Color(hex: 0x4A0716)]
        case .pointyNose:
            [Color(hex: 0xB8F03C), Color(hex: 0x223A00)]
        }
    }

    /// 風格主題色（描邊、網點、強調）
    var accentColor: Color {
        switch self {
        case .romanticLove: BMovie.Palette.romancePink
        case .womenchi: Color(hex: 0xB07CFF)
        case .hussHussHuss: BMovie.Palette.lavaOrange
        case .eyeLightning: BMovie.Palette.electricBlue
        case .explosion: BMovie.Palette.explosionYellow
        case .pointyChin: Color(hex: 0x2EE6D6)
        case .bigMouth: Color(hex: 0xFF4D6D)
        case .pointyNose: Color(hex: 0xB8F03C)
        }
    }
}

/// 以 UIImageView 播放 bundle 內的動態 GIF。
struct AnimatedGIFView: UIViewRepresentable {
    let resourceName: String

    func makeUIView(context: Context) -> UIImageView {
        let imageView = UIImageView()
        imageView.contentMode = .scaleAspectFit
        imageView.setContentHuggingPriority(.defaultLow, for: .horizontal)
        imageView.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        imageView.image = Self.loadAnimatedImage(named: resourceName)
        return imageView
    }

    func updateUIView(_ uiView: UIImageView, context: Context) {}

    private static func loadAnimatedImage(named name: String) -> UIImage? {
        guard
            let url = Bundle.main.url(forResource: name, withExtension: "gif"),
            let data = try? Data(contentsOf: url),
            let source = CGImageSourceCreateWithData(data as CFData, nil)
        else { return nil }

        let count = CGImageSourceGetCount(source)
        var frames: [UIImage] = []
        var duration: TimeInterval = 0

        for index in 0..<count {
            guard let cgImage = CGImageSourceCreateImageAtIndex(source, index, nil) else { continue }
            frames.append(UIImage(cgImage: cgImage))

            let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
            let gif = properties?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
            let delay = (gif?[kCGImagePropertyGIFUnclampedDelayTime] as? Double)
                ?? (gif?[kCGImagePropertyGIFDelayTime] as? Double)
                ?? 0.1
            duration += max(delay, 0.02)
        }

        return UIImage.animatedImage(with: frames, duration: duration)
    }
}

private struct InkScrollHeader: View {
    @State private var brushDrift: CGFloat = -18

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 20)
                .fill(
                    LinearGradient(
                        colors: [Color(red: 0.08, green: 0.09, blue: 0.10), .black],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )

            Circle()
                .fill(.white.opacity(0.06))
                .frame(width: 108, height: 108)
                .blur(radius: 10)
                .offset(x: brushDrift + 94, y: -26)

            Capsule()
                .fill(.white.opacity(0.08))
                .frame(width: 200, height: 18)
                .rotationEffect(.degrees(-8))
                .offset(x: brushDrift, y: 22)
                .blur(radius: 2)

            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 5)
                        .fill(Color(red: 0.55, green: 0.06, blue: 0.05))
                        .frame(width: 38, height: 38)
                    Text("印")
                        .font(BrushTitleFont.make(size: 22))
                        .foregroundStyle(.white.opacity(0.92))
                }

                ZStack {
                    Text("生活印刷廠")
                        .font(BrushTitleFont.make(size: 38))
                        .foregroundStyle(.black)
                        .offset(x: 2, y: 3)
                    Text("生活印刷廠")
                        .font(BrushTitleFont.make(size: 38))
                        .foregroundStyle(.white)
                        .shadow(color: .white.opacity(0.32), radius: 1, x: -1, y: 0)
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
        }
        .frame(height: 76)
        .overlay {
            RoundedRectangle(cornerRadius: 20)
                .stroke(.white.opacity(0.14), lineWidth: 1)
        }
        .onAppear {
            BrushFontLoader.shared.loadIfNeeded()
            withAnimation(.easeInOut(duration: 2.6).repeatForever(autoreverses: true)) {
                brushDrift = 18
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("生活印刷廠")
    }
}

/// 靜音、無限循環播放 App 內的影片，鋪滿畫面（aspect fill）。
struct LoopingVideoBackground: UIViewRepresentable {
    let resourceName: String
    let fileExtension: String

    func makeUIView(context: Context) -> LoopingPlayerView {
        LoopingPlayerView(url: Bundle.main.url(forResource: resourceName, withExtension: fileExtension))
    }

    func updateUIView(_ uiView: LoopingPlayerView, context: Context) {}

    static func dismantleUIView(_ uiView: LoopingPlayerView, coordinator: ()) {
        uiView.stop()
    }
}

final class LoopingPlayerView: UIView {
    override class var layerClass: AnyClass {
        AVPlayerLayer.self
    }

    private let player = AVQueuePlayer()
    private var looper: AVPlayerLooper?

    init(url: URL?) {
        super.init(frame: .zero)
        backgroundColor = .black
        isUserInteractionEnabled = false

        guard let url else {
            print("LoopingPlayerView: 找不到影片資源，背景將維持黑色")
            return
        }

        let item = AVPlayerItem(url: url)
        // 原片為 4K，橫幅只需要小尺寸，限制解碼解析度以節省效能與電量
        item.preferredMaximumResolution = CGSize(width: 1280, height: 720)
        player.isMuted = true
        player.preventsDisplaySleepDuringVideoPlayback = false
        looper = AVPlayerLooper(player: player, templateItem: item)

        if let playerLayer = layer as? AVPlayerLayer {
            playerLayer.player = player
            playerLayer.videoGravity = .resizeAspectFill
        }
        player.play()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func stop() {
        player.pause()
        looper?.disableLooping()
        looper = nil
    }
}

/// iOS 沒有內建 `DFKai-SB`，但 Apple 提供可下載的系統中文書法字型。
/// 依序偏好：行楷粗體（毛筆感最強）→ 標楷體 → 楷體 Black；皆已確認含「生活印刷廠印」字形。
/// 首次啟動需網路下載（之後系統會快取）；下載完成前暫用粗襯線字。
@MainActor
@Observable
final class BrushFontLoader {
    static let shared = BrushFontLoader()

    private static let candidateNames = [
        "STXingkaiTC-Bold",   // 華文行楷（繁）粗
        "BiauKaiTC-Regular",  // 標楷體（繁）
        "STKaitiTC-Black"     // 華文楷體（繁）Black
    ]

    /// 首頁潮流按鈕固定使用標楷體
    private static let kaiFontName = "BiauKaiTC-Regular"

    private(set) var fontName: String?
    private(set) var isKaiInstalled: Bool
    private var hasRequestedDownload = false

    private init() {
        fontName = Self.firstInstalledCandidate()
        isKaiInstalled = UIFont(name: Self.kaiFontName, size: 12) != nil
    }

    func font(size: CGFloat) -> Font {
        if let fontName {
            return .custom(fontName, fixedSize: size)
        }
        return .system(size: size, weight: .black, design: .serif)
    }

    /// 標楷體；下載完成前暫用粗襯線字。
    func kaiFont(size: CGFloat) -> Font {
        if isKaiInstalled {
            return .custom(Self.kaiFontName, fixedSize: size)
        }
        return .system(size: size, weight: .bold, design: .serif)
    }

    /// 若最偏好的字型或標楷體尚未安裝，向系統請求下載。
    func loadIfNeeded() {
        guard fontName != Self.candidateNames.first || !isKaiInstalled, !hasRequestedDownload else { return }
        hasRequestedDownload = true

        let descriptors = Self.candidateNames.map { name in
            CTFontDescriptorCreateWithAttributes([kCTFontNameAttribute: name] as CFDictionary)
        }

        CTFontDescriptorMatchFontDescriptorsWithProgressHandler(descriptors as CFArray, nil) { state, progress in
            switch state {
            case .didFinish:
                Task { @MainActor in
                    BrushFontLoader.shared.fontName = BrushFontLoader.firstInstalledCandidate()
                    BrushFontLoader.shared.isKaiInstalled = UIFont(name: BrushFontLoader.kaiFontName, size: 12) != nil
                    print("Brush font ready: \(BrushFontLoader.shared.fontName ?? "none (fallback)")")
                }
            case .didFailWithError:
                let error = (progress as NSDictionary)[kCTFontDescriptorMatchingError] as? NSError
                print("Brush font download failed: \(error?.localizedDescription ?? "unknown error")")
            default:
                break
            }
            return true
        }
    }

    private static func firstInstalledCandidate() -> String? {
        candidateNames.first { UIFont(name: $0, size: 12) != nil }
    }
}

private enum BrushTitleFont {
    static func make(size: CGFloat) -> Font {
        BrushFontLoader.shared.font(size: size)
    }
}

private struct InkBackdrop: View {
    var body: some View {
        ZStack {
            Color(red: 0.035, green: 0.04, blue: 0.045)

            Circle()
                .fill(.white.opacity(0.025))
                .frame(width: 280, height: 280)
                .blur(radius: 26)
                .offset(x: 130, y: -280)

            Capsule()
                .fill(.white.opacity(0.025))
                .frame(width: 430, height: 34)
                .rotationEffect(.degrees(-18))
                .offset(x: -80, y: 280)
                .blur(radius: 4)
        }
        .ignoresSafeArea()
    }
}

#Preview {
    ContentView()
}
