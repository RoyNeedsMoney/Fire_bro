//
//  PremiereStudioView.swift
//  Final
//
//  匯出完成後的「首映工作室」流程：片名製作 → 電影海報 → 完成。
//  與既有的影片處理核心完全分離：只接收已匯出的影片 URL 與迷因風格。
//

import SwiftUI
import UIKit

struct PremiereStudioView: View {
    /// 已匯出（燒錄特效與音效）的影片
    let videoURL: URL
    let style: MemeStyle
    /// 這次匯出是否已經收藏過（避免重複收藏同一支影片）
    let isAlreadySaved: Bool
    let onSaved: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(VaultStore.self) private var vault

    private enum Step: Int {
        case title
        case poster
        case done
    }

    @State private var step: Step = .title
    @State private var title: String
    @State private var tagline: String
    @State private var generator: MovieTitleGenerator
    /// 影片代表畫面（只擷取一次）
    @State private var frameImage: UIImage?
    @State private var hasLoadedFrame = false
    /// 已渲染完成的海報圖片（分享 / 收藏用）
    @State private var posterImage: UIImage?
    @State private var isPreparingPoster = false
    @State private var isSaving = false
    @State private var savedEntry: VaultEntry?
    @State private var saveErrorMessage: String?
    @State private var isVaultOpen = false

    private var posterContent: MoviePosterContent {
        MoviePosterContent(title: title, tagline: tagline, style: style, frame: frameImage)
    }

    init(videoURL: URL, style: MemeStyle, isAlreadySaved: Bool = false, onSaved: @escaping () -> Void = {}) {
        self.videoURL = videoURL
        self.style = style
        self.isAlreadySaved = isAlreadySaved
        self.onSaved = onSaved

        // 優先沿用使用者上次確認的片名；沒有的話先抽一個。
        var generator = MovieTitleGenerator()
        if let lastTitle = LastMovieTitleStore.title {
            _title = State(initialValue: lastTitle)
            _tagline = State(initialValue: LastMovieTitleStore.tagline ?? MovieTitleGenerator.taglineForCustomTitle())
        } else {
            let first = generator.next(for: style)
            _title = State(initialValue: first.title)
            _tagline = State(initialValue: first.tagline)
        }
        _generator = State(initialValue: generator)
    }

    var body: some View {
        ZStack {
            PosterBackdrop()

            VStack(spacing: 0) {
                topBar

                ScrollView {
                    Group {
                        switch step {
                        case .title:
                            TitleMakerStep(
                                style: style,
                                title: $title,
                                tagline: tagline,
                                onReroll: reroll,
                                onNext: confirmTitle
                            )
                        case .poster:
                            PosterStep(
                                content: posterContent,
                                posterImage: posterImage,
                                isPreparing: isPreparingPoster,
                                isSaving: isSaving,
                                isAlreadySaved: isAlreadySaved || savedEntry != nil,
                                onSave: saveToVault,
                                onEditTitle: { withAnimation(.snappy) { step = .title } }
                            )
                        case .done:
                            PremiereDoneStep(
                                title: title,
                                posterImage: posterImage,
                                videoURL: savedEntry.flatMap { vault.videoURL(for: $0) } ?? videoURL,
                                posterURL: savedEntry.flatMap { vault.posterURL(for: $0) },
                                onOpenVault: { isVaultOpen = true },
                                onFinish: { dismiss() }
                            )
                        }
                    }
                    .frame(maxWidth: 560)
                    .padding(.horizontal, BMovie.Spacing.screenEdge)
                    .padding(.vertical, BMovie.Spacing.l)
                    .frame(maxWidth: .infinity)
                }
                .scrollIndicators(.hidden)
                .scrollDismissesKeyboard(.interactively)
            }
        }
        .preferredColorScheme(.dark)
        .sheet(isPresented: $isVaultOpen) {
            VaultView()
                .environment(vault)
        }
        .alert("收藏失敗", isPresented: Binding(get: { saveErrorMessage != nil }, set: { if !$0 { saveErrorMessage = nil } })) {
            Button("好", role: .cancel) {}
        } message: {
            Text(saveErrorMessage ?? "")
        }
    }

    private var topBar: some View {
        HStack {
            Button {
                dismiss()
            } label: {
                Label("關閉", systemImage: "xmark")
                    .font(.subheadline.weight(.heavy))
                    .padding(.horizontal, 12)
                    .frame(minHeight: BMovie.minimumTapSize)
            }
            .buttonStyle(PosterButtonStyle(kind: .secondary))
            .fixedSize()

            Spacer()

            Text("PREMIERE STUDIO")
                .font(BMovie.Typography.tagline)
                .foregroundStyle(BMovie.Palette.explosionYellow)
                .tracking(1.5)
        }
        .padding(.horizontal, BMovie.Spacing.screenEdge)
        .padding(.top, BMovie.Spacing.s)
    }

    // MARK: 動作

    private func reroll() {
        let suggestion = generator.next(for: style)
        title = suggestion.title
        tagline = suggestion.tagline
    }

    private func confirmTitle() {
        let cleaned = MovieTitleGenerator.sanitize(title)
        guard !cleaned.isEmpty else { return }
        title = cleaned
        LastMovieTitleStore.save(title: cleaned, tagline: tagline)
        posterImage = nil
        withAnimation(.snappy) {
            step = .poster
        }
        Task { await preparePoster() }
    }

    /// 擷取代表畫面（首次）並渲染海報圖片。
    private func preparePoster() async {
        isPreparingPoster = true
        defer { isPreparingPoster = false }
        if !hasLoadedFrame {
            frameImage = await VideoThumbnailer.representativeFrame(of: videoURL)
            hasLoadedFrame = true
        }
        posterImage = MoviePosterRenderer.render(posterContent)
    }

    /// 收藏到片庫：影片、海報與索引全部寫入成功才算完成；失敗不會留下任何紀錄。
    private func saveToVault() {
        guard !isSaving, let posterImage else { return }
        isSaving = true
        Task {
            defer { isSaving = false }
            do {
                savedEntry = try await vault.add(
                    title: title,
                    tagline: tagline,
                    style: style,
                    videoURL: videoURL,
                    poster: posterImage
                )
                onSaved()
                withAnimation(.snappy) { step = .done }
            } catch {
                saveErrorMessage = error.localizedDescription
            }
        }
    }
}

// MARK: - 海報步驟

private struct PosterStep: View {
    let content: MoviePosterContent
    let posterImage: UIImage?
    let isPreparing: Bool
    let isSaving: Bool
    let isAlreadySaved: Bool
    let onSave: () -> Void
    let onEditTitle: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: BMovie.Spacing.l) {
            VStack(alignment: .leading, spacing: 2) {
                Text("POSTER PRINTING PRESS")
                    .font(BMovie.Typography.tagline)
                    .foregroundStyle(BMovie.Palette.explosionYellow)
                PosterText(
                    text: "電影海報印好了",
                    font: BMovie.Typography.posterCJK(32),
                    fill: BMovie.Palette.paper,
                    strokeWidth: 2.5,
                    nearShadow: BMovie.Palette.fireRed,
                    shadowDepth: 2.5,
                    slant: -0.12
                )
                .padding(.leading, -8)
                .padding(.vertical, -6)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)

            PinkLegendSays(quip: .poster, mascotSize: 60)

            ScaledMoviePoster(content: content)
                .overlay {
                    if isPreparing {
                        ZStack {
                            Color.black.opacity(0.55)
                            ProgressView("印刷中……油墨還沒乾")
                                .tint(BMovie.Palette.explosionYellow)
                                .foregroundStyle(BMovie.Palette.paper)
                                .font(.subheadline.weight(.bold))
                        }
                    }
                }
                .background(Rectangle().fill(.black).offset(x: 6, y: 6))
                .frame(maxWidth: 420)
                .frame(maxWidth: .infinity)

            Button(action: onSave) {
                DisasterCTALabel(
                    title: isAlreadySaved ? "已經收進片庫了" : (isSaving ? "收藏中……" : "收藏到我的片庫！"),
                    symbol: isAlreadySaved ? "checkmark" : "tray.and.arrow.down.fill",
                    caption: "SAVE TO MY B-MOVIE VAULT"
                )
            }
            .buttonStyle(DisasterCTAButtonStyle())
            .disabled(posterImage == nil || isPreparing || isSaving || isAlreadySaved)

            if let posterImage {
                ShareLink(
                    item: Image(uiImage: posterImage),
                    preview: SharePreview("《\(content.title)》電影海報", image: Image(uiImage: posterImage))
                ) {
                    Label("分享海報", systemImage: "square.and.arrow.up")
                        .font(BMovie.Typography.buttonTitle)
                        .frame(minHeight: 50)
                }
                .buttonStyle(PosterButtonStyle(kind: .secondary))
            }

            Button(action: onEditTitle) {
                Label("改片名", systemImage: "pencil")
            }
            .buttonStyle(LowKeyButtonStyle())
        }
    }
}

// MARK: - 片名製作步驟

private struct TitleMakerStep: View {
    let style: MemeStyle
    @Binding var title: String
    let tagline: String
    let onReroll: () -> Void
    let onNext: () -> Void

    @State private var rerollCount = 0
    @FocusState private var isEditing: Bool

    private var trimmedTitle: String {
        MovieTitleGenerator.sanitize(title)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: BMovie.Spacing.l) {
            header

            PinkLegendSays(quip: .titleMaker, mascotSize: 68)

            marquee

            rerollButton

            customTitleField

            Button {
                isEditing = false
                onNext()
            } label: {
                DisasterCTALabel(
                    title: "就決定是這部了！",
                    symbol: "film.fill",
                    caption: "NEXT · 印成電影海報"
                )
            }
            .buttonStyle(DisasterCTAButtonStyle())
            .disabled(trimmedTitle.isEmpty)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("TITLE-O-MATIC 3000")
                .font(BMovie.Typography.tagline)
                .foregroundStyle(BMovie.Palette.explosionYellow)
            PosterText(
                text: "荒謬片名製造機",
                font: BMovie.Typography.posterCJK(34),
                fill: BMovie.Palette.paper,
                strokeWidth: 2.5,
                nearShadow: BMovie.Palette.fireRed,
                shadowDepth: 2.5,
                slant: -0.12
            )
            .padding(.leading, -8)
            .padding(.vertical, -6)
            Text("每部爛片都需要一個更爛的名字。")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(BMovie.Palette.mutedText)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    /// 戲院招牌式片名預覽。
    private var marquee: some View {
        let shape = RoundedRectangle(cornerRadius: BMovie.Radius.card, style: .continuous)
        return VStack(spacing: BMovie.Spacing.s) {
            HStack {
                PosterTag(text: "COMING SOON", fill: BMovie.Palette.explosionYellow)
                Spacer()
                PosterTag(text: style.title, fill: style.accentColor)
            }

            PosterText(
                text: trimmedTitle.isEmpty ? "（片名待定）" : "《\(trimmedTitle)》",
                font: BMovie.Typography.posterCJK(36),
                fill: LinearGradient(
                    colors: [BMovie.Palette.explosionYellow, BMovie.Palette.lavaOrange],
                    startPoint: .top,
                    endPoint: .bottom
                ),
                strokeWidth: 3,
                nearShadow: BMovie.Palette.fireRed,
                shadowDepth: 3,
                slant: -0.14,
                maxLines: 2
            )
            .frame(maxWidth: .infinity, minHeight: 110)
            // 只在「再來一個」時播放彈出動畫；手動輸入時即時更新、不閃動
            .id(rerollCount)
            .transition(.scale(scale: 0.7).combined(with: .opacity))

            Text(tagline)
                .font(.footnote.weight(.bold))
                .foregroundStyle(BMovie.Palette.paper.opacity(0.85))
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
        }
        .padding(BMovie.Spacing.m)
        .background {
            ZStack {
                BMovie.Palette.card
                SpeedLines(color: BMovie.Palette.explosionYellow.opacity(0.07), innerRadius: 0.4)
                HalftoneField(color: BMovie.Palette.fireRed.opacity(0.25), spacing: 8, maxDotRadius: 2, focus: .bottomTrailing, reach: 0.5)
            }
        }
        .clipShape(shape)
        .overlay(shape.strokeBorder(.black, lineWidth: 3))
        .background(shape.fill(BMovie.Palette.fireRed).offset(x: 5, y: 5))
        .overlay(alignment: .topTrailing) {
            ImpactBurst(trigger: rerollCount, word: "NEW!", size: 76)
                .offset(x: 14, y: -26)
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.6), value: rerollCount)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("片名預覽：\(trimmedTitle)。\(tagline)")
    }

    private var rerollButton: some View {
        Button {
            rerollCount += 1
            isEditing = false
            onReroll()
        } label: {
            Label("再來一個爛片名！", systemImage: "dice.fill")
                .font(BMovie.Typography.buttonTitle)
                .frame(minHeight: 52)
        }
        .buttonStyle(PosterButtonStyle(kind: .primary))
        .sensoryFeedback(.impact(weight: .medium), trigger: rerollCount)
    }

    private var customTitleField: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("或者自己取片名")
                .font(.subheadline.weight(.heavy))
                .foregroundStyle(BMovie.Palette.paper)
            HStack(spacing: BMovie.Spacing.s) {
                Image(systemName: "pencil")
                    .foregroundStyle(BMovie.Palette.explosionYellow)
                TextField("例如：我的眼睛會噴火", text: $title)
                    .font(.headline)
                    .foregroundStyle(BMovie.Palette.paper)
                    .submitLabel(.done)
                    .focused($isEditing)
                    .onChange(of: title) { _, newValue in
                        // 即時限制長度，避免海報標題排不下
                        if newValue.count > MovieTitleGenerator.maxTitleLength {
                            title = String(newValue.prefix(MovieTitleGenerator.maxTitleLength))
                        }
                    }
                if !title.isEmpty {
                    Button {
                        title = ""
                        isEditing = true
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(BMovie.Palette.mutedText)
                            .frame(width: 32, height: 32)
                    }
                    .accessibilityLabel("清除片名")
                }
            }
            .padding(.horizontal, BMovie.Spacing.m)
            .frame(minHeight: 50)
            .background(Color.black.opacity(0.5), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(isEditing ? BMovie.Palette.explosionYellow : BMovie.Palette.cardEdge, lineWidth: 2)
            )
            Text("最多 \(MovieTitleGenerator.maxTitleLength) 個字・\(title.count)/\(MovieTitleGenerator.maxTitleLength)")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(BMovie.Palette.mutedText)
        }
    }
}

// MARK: - 匯出完成卡片（回放頁）

/// 回放頁匯出成功後出現的卡片：恭喜＋進入片名／海報／收藏流程。
struct PremiereReadyCard: View {
    let onOpen: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: BMovie.Radius.card, style: .continuous)
        VStack(alignment: .leading, spacing: BMovie.Spacing.m) {
            PinkLegendSays(quip: .exportDone, mascotSize: 76, randomizes: false)

            VStack(alignment: .leading, spacing: 2) {
                Text("WORLD PREMIERE READY")
                    .font(BMovie.Typography.tagline)
                    .foregroundStyle(BMovie.Palette.explosionYellow)
                Text("你的迷因誕生了！")
                    .font(BMovie.Typography.posterCJK(22))
                    .foregroundStyle(BMovie.Palette.paper)
                Text("幫它取個荒謬片名、印成電影海報，再收進你的 B 級片庫。")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(BMovie.Palette.mutedText)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Button(action: onOpen) {
                Label("製作片名與海報", systemImage: "film.stack.fill")
                    .font(BMovie.Typography.buttonTitle)
                    .frame(minHeight: 50)
            }
            .buttonStyle(PosterButtonStyle(kind: .primary))
        }
        .padding(BMovie.Spacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            ZStack {
                BMovie.Palette.card
                HalftoneField(color: BMovie.Palette.lavaOrange.opacity(0.25), spacing: 8, maxDotRadius: 2, focus: .topTrailing, reach: 0.45)
            }
        }
        .clipShape(shape)
        .overlay(shape.strokeBorder(.black, lineWidth: 3))
        .background(shape.fill(BMovie.Palette.lavaOrange).offset(x: 5, y: 5))
    }
}


// MARK: - 完成步驟

/// 收藏完成：恭喜畫面＋分享影片／海報＋前往片庫。
private struct PremiereDoneStep: View {
    let title: String
    let posterImage: UIImage?
    let videoURL: URL
    let posterURL: URL?
    let onOpenVault: () -> Void
    let onFinish: () -> Void

    @State private var celebrate = 0

    var body: some View {
        VStack(spacing: BMovie.Spacing.l) {
            PosterText(
                text: "GOOD JOB!",
                font: BMovie.Typography.posterLatin(64),
                fill: BMovie.Palette.explosionYellow,
                strokeWidth: 3,
                nearShadow: BMovie.Palette.fireRed,
                shadowDepth: 4
            )
            .overlay(alignment: .topTrailing) {
                ImpactBurst(trigger: celebrate, word: "WOW!", size: 90)
                    .offset(x: 30, y: -30)
            }

            PinkLegendSays(quip: .exportDone, mascotSize: 96)

            Text("《\(title)》已收進 MY B-MOVIE VAULT")
                .font(.headline.weight(.heavy))
                .foregroundStyle(BMovie.Palette.paper)
                .multilineTextAlignment(.center)

            if let posterImage {
                Image(uiImage: posterImage)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: 220)
                    .overlay(Rectangle().strokeBorder(.black, lineWidth: 3))
                    .background(Rectangle().fill(BMovie.Palette.fireRed).offset(x: 6, y: 6))
                    .rotationEffect(.degrees(-2))
                    .accessibilityLabel("《\(title)》電影海報")
            }

            HStack(spacing: BMovie.Spacing.m) {
                ShareLink(item: videoURL, preview: SharePreview("《\(title)》")) {
                    Label("分享影片", systemImage: "film")
                        .font(BMovie.Typography.buttonTitle)
                        .frame(minHeight: 50)
                }
                .buttonStyle(PosterButtonStyle(kind: .primary))

                if let posterURL {
                    ShareLink(item: posterURL, preview: SharePreview("《\(title)》電影海報")) {
                        Label("分享海報", systemImage: "photo")
                            .font(BMovie.Typography.buttonTitle)
                            .frame(minHeight: 50)
                    }
                    .buttonStyle(PosterButtonStyle(kind: .secondary))
                }
            }

            Button(action: onOpenVault) {
                Label("打開我的 B 級片庫", systemImage: "film.stack")
                    .font(BMovie.Typography.buttonTitle)
                    .frame(minHeight: 50)
            }
            .buttonStyle(PosterButtonStyle(kind: .secondary))

            Button("完成", action: onFinish)
                .buttonStyle(LowKeyButtonStyle())
        }
        .frame(maxWidth: .infinity)
        .sensoryFeedback(.success, trigger: celebrate)
        .onAppear { celebrate += 1 }
    }
}
