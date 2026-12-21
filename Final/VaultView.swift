//
//  VaultView.swift
//  Final
//
//  MY B-MOVIE VAULT 介面：錄影帶架式作品列表＋作品詳情（播放、海報、分享、刪除）。
//

import AVKit
import SwiftUI

struct VaultView: View {
    @Environment(VaultStore.self) private var vault
    @Environment(\.dismiss) private var dismiss

    @State private var pendingDeletion: VaultEntry?
    @State private var errorMessage: String?

    private let columns = [GridItem(.adaptive(minimum: 150, maximum: 220), spacing: BMovie.Spacing.l)]

    var body: some View {
        NavigationStack {
            ZStack {
                PosterBackdrop()

                ScrollView {
                    VStack(alignment: .leading, spacing: BMovie.Spacing.l) {
                        header

                        if !vault.hasLoaded {
                            ProgressView()
                                .tint(BMovie.Palette.explosionYellow)
                                .frame(maxWidth: .infinity, minHeight: 200)
                        } else if vault.entries.isEmpty {
                            VaultEmptyState { dismiss() }
                        } else {
                            LazyVGrid(columns: columns, spacing: BMovie.Spacing.xl) {
                                ForEach(vault.entries) { entry in
                                    NavigationLink(value: entry) {
                                        VaultCassetteCard(entry: entry, thumbnail: vault.thumbnail(for: entry))
                                    }
                                    .buttonStyle(PressableButtonStyle(pressedScale: 0.96))
                                    .contextMenu {
                                        if let videoURL = vault.videoURL(for: entry) {
                                            ShareLink(item: videoURL) {
                                                Label("分享影片", systemImage: "film")
                                            }
                                        }
                                        if let posterURL = vault.posterURL(for: entry) {
                                            ShareLink(item: posterURL) {
                                                Label("分享海報", systemImage: "photo")
                                            }
                                        }
                                        Button(role: .destructive) {
                                            pendingDeletion = entry
                                        } label: {
                                            Label("刪除收藏", systemImage: "trash")
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .frame(maxWidth: 720)
                    .padding(.horizontal, BMovie.Spacing.screenEdge)
                    .padding(.bottom, BMovie.Spacing.xl)
                    .frame(maxWidth: .infinity)
                }
                .scrollIndicators(.hidden)
            }
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(BMovie.Palette.coal, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("關閉") { dismiss() }
                        .font(.headline.weight(.heavy))
                        .tint(BMovie.Palette.explosionYellow)
                }
            }
            .navigationDestination(for: VaultEntry.self) { entry in
                VaultDetailView(entry: entry)
            }
            .confirmationDialog(
                "要把《\(pendingDeletion?.title ?? "")》丟進碎片機嗎？",
                isPresented: deletionDialogPresented,
                titleVisibility: .visible
            ) {
                Button("刪除影片與海報", role: .destructive) {
                    if let entry = pendingDeletion { delete(entry) }
                }
                Button("留著，我還想看", role: .cancel) {}
            } message: {
                Text("刪除後無法復原（已存到相簿的影片不受影響）。")
            }
            .alert("片庫出包了", isPresented: errorPresented) {
                Button("好", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
        }
        .preferredColorScheme(.dark)
        .task { await vault.load() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(vault.entries.count) TAPES IN STOCK")
                .font(BMovie.Typography.tagline)
                .foregroundStyle(BMovie.Palette.explosionYellow)
            PosterText(
                text: "MY B-MOVIE VAULT",
                font: BMovie.Typography.posterLatin(44),
                fill: BMovie.Palette.explosionYellow,
                strokeWidth: 2.5,
                nearShadow: BMovie.Palette.fireRed,
                shadowDepth: 3,
                slant: -0.14
            )
            .padding(.leading, -8)
            .padding(.vertical, -6)
            Text("我的 B 級片庫・每一部都是年度爛片")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(BMovie.Palette.mutedText)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private func delete(_ entry: VaultEntry) {
        do {
            try vault.delete(entry)
        } catch {
            errorMessage = "刪不掉這部片：\(error.localizedDescription)"
        }
        pendingDeletion = nil
    }

    private var deletionDialogPresented: Binding<Bool> {
        Binding(
            get: { pendingDeletion != nil },
            set: { if !$0 { pendingDeletion = nil } }
        )
    }

    private var errorPresented: Binding<Bool> {
        Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )
    }
}

// MARK: - 錄影帶卡片

private struct VaultCassetteCard: View {
    let entry: VaultEntry
    let thumbnail: UIImage?

    var body: some View {
        VStack(alignment: .leading, spacing: BMovie.Spacing.s) {
            ZStack(alignment: .topLeading) {
                Group {
                    if let thumbnail {
                        Image(uiImage: thumbnail)
                            .resizable()
                            .scaledToFill()
                    } else {
                        ZStack {
                            BMovie.Palette.card
                            Image(systemName: "film")
                                .font(.largeTitle)
                                .foregroundStyle(BMovie.Palette.mutedText)
                        }
                    }
                }
                .aspectRatio(2.0 / 3.0, contentMode: .fit)
                .clipped()
                .overlay(Rectangle().strokeBorder(.black, lineWidth: 3))
                .background(Rectangle().fill(entry.style?.accentColor ?? BMovie.Palette.fireRed).offset(x: 5, y: 5))

                if let style = entry.style {
                    Image(systemName: style.symbolName)
                        .font(.caption.weight(.black))
                        .foregroundStyle(BMovie.Palette.coal)
                        .frame(width: 26, height: 26)
                        .background(style.accentColor, in: Circle())
                        .overlay(Circle().strokeBorder(.black, lineWidth: 2))
                        .offset(x: -6, y: -6)
                }
            }

            Text("《\(entry.title)》")
                .font(.subheadline.weight(.black))
                .foregroundStyle(BMovie.Palette.paper)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)

            Text(entry.createdAt, format: .dateTime.year().month().day().hour().minute())
                .font(.caption2.weight(.semibold).monospacedDigit())
                .foregroundStyle(BMovie.Palette.mutedText)
        }
        .accessibilityElement(children: .combine)
        .accessibilityHint("開啟作品詳情")
    }
}

// MARK: - 空狀態

private struct VaultEmptyState: View {
    let onGoShoot: () -> Void

    var body: some View {
        VStack(spacing: BMovie.Spacing.l) {
            PinkLegendSays(quip: .emptyVault, mascotSize: 120, randomizes: false)

            Text("片庫空空如也")
                .font(BMovie.Typography.posterCJK(22))
                .foregroundStyle(BMovie.Palette.paper)
            Text("做完迷因後，在首映工作室按「收藏到片庫」，作品就會出現在這裡。")
                .font(.subheadline)
                .foregroundStyle(BMovie.Palette.mutedText)
                .multilineTextAlignment(.center)

            Button(action: onGoShoot) {
                Label("去拍第一部爛片", systemImage: "video.fill")
                    .font(BMovie.Typography.buttonTitle)
                    .frame(minHeight: 50)
            }
            .buttonStyle(PosterButtonStyle(kind: .primary))
        }
        .padding(.top, BMovie.Spacing.xl)
        .frame(maxWidth: .infinity)
    }
}

// MARK: - 作品詳情

struct VaultDetailView: View {
    let entry: VaultEntry

    @Environment(VaultStore.self) private var vault
    @Environment(\.dismiss) private var dismiss

    private enum Mode: String, CaseIterable {
        case video = "影片"
        case poster = "海報"
    }

    @State private var mode: Mode = .video
    @State private var player: AVPlayer?
    @State private var posterImage: UIImage?
    @State private var isConfirmingDelete = false
    @State private var errorMessage: String?

    var body: some View {
        ZStack {
            PosterBackdrop()

            ScrollView {
                VStack(alignment: .leading, spacing: BMovie.Spacing.l) {
                    VStack(alignment: .leading, spacing: 4) {
                        PosterText(
                            text: "《\(entry.title)》",
                            font: BMovie.Typography.posterCJK(30),
                            fill: BMovie.Palette.explosionYellow,
                            strokeWidth: 2.5,
                            nearShadow: BMovie.Palette.fireRed,
                            shadowDepth: 2.5,
                            slant: -0.12,
                            maxLines: 2
                        )
                        .padding(.leading, -8)
                        HStack(spacing: BMovie.Spacing.s) {
                            if let style = entry.style {
                                PosterTag(text: style.title, fill: style.accentColor)
                            }
                            Text(entry.createdAt, format: .dateTime.year().month().day().hour().minute())
                                .font(.caption.weight(.semibold).monospacedDigit())
                                .foregroundStyle(BMovie.Palette.mutedText)
                        }
                    }

                    Picker("顯示", selection: $mode) {
                        ForEach(Mode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)

                    Group {
                        switch mode {
                        case .video:
                            VideoPlayer(player: player)
                                .aspectRatio(9.0 / 16.0, contentMode: .fit)
                                .frame(maxHeight: 520)
                        case .poster:
                            if let posterImage {
                                Image(uiImage: posterImage)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(maxHeight: 560)
                                    .accessibilityLabel("《\(entry.title)》電影海報")
                            } else {
                                ProgressView().frame(height: 300)
                            }
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(.black, lineWidth: 3))
                    .frame(maxWidth: .infinity)

                    HStack(spacing: BMovie.Spacing.m) {
                        if let videoURL = vault.videoURL(for: entry) {
                            ShareLink(item: videoURL, preview: SharePreview("《\(entry.title)》")) {
                                Label("分享影片", systemImage: "film")
                                    .font(BMovie.Typography.buttonTitle)
                                    .frame(minHeight: 50)
                            }
                            .buttonStyle(PosterButtonStyle(kind: .primary))
                        }
                        if let posterURL = vault.posterURL(for: entry) {
                            ShareLink(item: posterURL, preview: SharePreview("《\(entry.title)》電影海報")) {
                                Label("分享海報", systemImage: "photo")
                                    .font(BMovie.Typography.buttonTitle)
                                    .frame(minHeight: 50)
                            }
                            .buttonStyle(PosterButtonStyle(kind: .secondary))
                        }
                    }

                    Button(role: .destructive) {
                        isConfirmingDelete = true
                    } label: {
                        Label("刪除這部收藏", systemImage: "trash")
                    }
                    .buttonStyle(LowKeyButtonStyle())
                }
                .frame(maxWidth: 560)
                .padding(.horizontal, BMovie.Spacing.screenEdge)
                .padding(.bottom, BMovie.Spacing.xl)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
        }
        .toolbarBackground(BMovie.Palette.coal, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .onAppear {
            if player == nil, let url = vault.videoURL(for: entry) {
                player = AVPlayer(url: url)
            }
            if posterImage == nil {
                posterImage = vault.poster(for: entry)
            }
        }
        .onDisappear {
            player?.pause()
        }
        .onChange(of: mode) { _, newMode in
            if newMode == .poster { player?.pause() }
        }
        .confirmationDialog("要刪除《\(entry.title)》嗎？", isPresented: $isConfirmingDelete, titleVisibility: .visible) {
            Button("刪除影片與海報", role: .destructive) {
                player?.pause()
                player = nil
                do {
                    try vault.delete(entry)
                    dismiss()
                } catch {
                    errorMessage = "刪不掉這部片：\(error.localizedDescription)"
                }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("刪除後無法復原（已存到相簿的影片不受影響）。")
        }
        .alert("片庫出包了", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("好", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }
}

// MARK: - 首頁入口

/// 首頁的片庫入口：錄影帶架樣式的橫條按鈕，顯示目前收藏數量。
struct VaultHomeButton: View {
    let count: Int
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: BMovie.Spacing.m) {
                Image(systemName: "film.stack.fill")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(BMovie.Palette.explosionYellow)
                    .frame(width: 44, height: 44)
                    .background(BMovie.Palette.cultPurple, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(.black, lineWidth: 2))

                VStack(alignment: .leading, spacing: 2) {
                    Text("MY B-MOVIE VAULT")
                        .font(BMovie.Typography.posterLatin(22))
                        .modifier(SlantEffect(amount: -0.12))
                    Text(count == 0 ? "我的 B 級片庫・還沒有作品" : "我的 B 級片庫・\(count) 部爛片")
                        .font(BMovie.Typography.buttonCaption)
                        .opacity(0.75)
                }

                Spacer(minLength: 0)

                Image(systemName: "chevron.right")
                    .font(.system(size: 15, weight: .black))
                    .opacity(0.6)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(minHeight: 62)
            .contentShape(Rectangle())
        }
        .buttonStyle(PosterButtonStyle(kind: .secondary))
        .accessibilityLabel("我的 B 級片庫，\(count) 部作品")
    }
}
