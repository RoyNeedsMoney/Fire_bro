//
//  MoviePoster.swift
//  Final
//
//  80、90 年代 B 級電影／老錄影帶封面風格的電影海報。
//  海報以固定設計尺寸（600×900，2:3）繪製，畫面上等比縮放顯示；匯出時用 ImageRenderer 輸出原生圖片。
//  注意：海報內只能使用純 SwiftUI 元件（不可放 UIViewRepresentable），ImageRenderer 才能正確繪製。
//

import AVFoundation
import SwiftUI
import UIKit

// MARK: - 海報資料

struct MoviePosterContent {
    var title: String
    var tagline: String
    var style: MemeStyle
    /// 影片代表畫面
    var frame: UIImage?
}

// MARK: - 影片代表畫面

enum VideoThumbnailer {
    /// 取影片約 45% 位置的畫面（通常特效最熱鬧的時候），已依影片方向轉正。
    static func representativeFrame(of url: URL, maxDimension: CGFloat = 1200) async -> UIImage? {
        let asset = AVURLAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: maxDimension, height: maxDimension)
        generator.requestedTimeToleranceBefore = CMTime(seconds: 0.5, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.5, preferredTimescale: 600)

        do {
            let duration = try await asset.load(.duration)
            let seconds = CMTimeGetSeconds(duration)
            let target = seconds.isFinite && seconds > 0 ? seconds * 0.45 : 0
            let (image, _) = try await generator.image(at: CMTime(seconds: target, preferredTimescale: 600))
            return UIImage(cgImage: image)
        } catch {
            print("擷取影片代表畫面失敗：\(error.localizedDescription)")
            return nil
        }
    }
}

// MARK: - 海報渲染

enum MoviePosterRenderer {
    /// 將海報渲染成圖片（預設 2 倍 → 1200×1800）。
    static func render(_ content: MoviePosterContent, scale: CGFloat = 2) -> UIImage? {
        let renderer = ImageRenderer(
            content: MoviePosterView(content: content)
                .environment(\.colorScheme, .dark)
        )
        renderer.scale = scale
        renderer.isOpaque = true
        return renderer.uiImage
    }

    /// 縮小版（片庫縮圖用）。
    static func thumbnail(from poster: UIImage, width: CGFloat = 360) -> UIImage {
        let ratio = width / max(poster.size.width, 1)
        let size = CGSize(width: width, height: (poster.size.height * ratio).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            poster.draw(in: CGRect(origin: .zero, size: size))
        }
    }
}

// MARK: - 等比縮放顯示

/// 依可用寬度等比縮放海報（各種 iPhone 尺寸都完整顯示）。
struct ScaledMoviePoster: View {
    let content: MoviePosterContent

    var body: some View {
        GeometryReader { proxy in
            let scale = proxy.size.width / MoviePosterView.designSize.width
            MoviePosterView(content: content)
                .scaleEffect(scale, anchor: .topLeading)
                .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
        }
        .aspectRatio(MoviePosterView.designSize.width / MoviePosterView.designSize.height, contentMode: .fit)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("電影海報：\(content.title)。\(content.tagline)")
    }
}

// MARK: - 海報本體

struct MoviePosterView: View {
    static let designSize = CGSize(width: 600, height: 900)

    let content: MoviePosterContent

    var body: some View {
        ZStack {
            background

            // 中央大爆炸，壓在劇照後方
            ComicExplosion(spikes: 16)
                .frame(width: 560, height: 560)
                .rotationEffect(.degrees(8))
                .position(x: 300, y: 370)

            bolts

            stillFrame
                .position(x: 300, y: 372)

            VStack(spacing: 0) {
                header
                Spacer()
                titleBlock
                billingBlock
            }
            .padding(.horizontal, 34)
            .padding(.top, 30)
            .padding(.bottom, 28)

            guaranteeSticker
                .position(x: 505, y: 168)

            legendSeal
                .position(x: 96, y: 178)

            agingOverlay
        }
        .frame(width: Self.designSize.width, height: Self.designSize.height)
        // 老錄影帶外盒：米白窄邊＋紅色細線
        .overlay(Rectangle().strokeBorder(BMovie.Palette.paper.opacity(0.9), lineWidth: 10))
        .overlay(Rectangle().strokeBorder(BMovie.Palette.fireRed, lineWidth: 3).padding(13))
        .clipped()
    }

    // MARK: 背景

    private var background: some View {
        ZStack {
            BMovie.Palette.coal
            RadialGradient(
                colors: [BMovie.Palette.lavaOrange.opacity(0.85), BMovie.Palette.fireRed.opacity(0.55), BMovie.Palette.coal],
                center: UnitPoint(x: 0.5, y: 0.4),
                startRadius: 20,
                endRadius: 520
            )
            LinearGradient(
                colors: [.clear, .clear, BMovie.Palette.coal.opacity(0.95), BMovie.Palette.coal],
                startPoint: .top,
                endPoint: .bottom
            )
            SpeedLines(color: BMovie.Palette.explosionYellow.opacity(0.18), center: UnitPoint(x: 0.5, y: 0.41), count: 60, innerRadius: 0.25)
            HalftoneField(color: BMovie.Palette.cultPurple.opacity(0.45), spacing: 12, maxDotRadius: 3.6, focus: .topLeading, reach: 0.45)
        }
    }

    // MARK: 頂部

    private var header: some View {
        VStack(spacing: 4) {
            Text("THE PINK LEGEND PRESENTS")
                .font(.system(size: 17, weight: .black).width(.expanded))
                .foregroundStyle(BMovie.Palette.explosionYellow)
                .tracking(2)
            Text("BAD MOVIES. GOOD MEMES. ABSOLUTE CHAOS.")
                .font(.system(size: 12, weight: .heavy).width(.expanded))
                .foregroundStyle(BMovie.Palette.paper.opacity(0.85))
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Color.black.opacity(0.65))
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
    }

    // MARK: 劇照

    private var stillFrame: some View {
        ZStack {
            if let frame = content.frame {
                Image(uiImage: frame)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 330, height: 390)
                    .clipped()
                    // 印刷感：略增對比與飽和
                    .contrast(1.12)
                    .saturation(1.2)
            } else {
                ZStack {
                    BMovie.Palette.card
                    Image(systemName: "film.fill")
                        .font(.system(size: 80, weight: .black))
                        .foregroundStyle(BMovie.Palette.mutedText)
                }
                .frame(width: 330, height: 390)
            }
            HalftoneField(color: .black.opacity(0.25), spacing: 6, maxDotRadius: 1.6, focus: .bottomTrailing, reach: 0.6)
                .frame(width: 330, height: 390)
        }
        .overlay(Rectangle().strokeBorder(.black, lineWidth: 4))
        .padding(10)
        .background(BMovie.Palette.paper)
        .overlay(Rectangle().strokeBorder(.black, lineWidth: 4))
        .background(Rectangle().fill(.black).offset(x: 10, y: 10))
        .rotationEffect(.degrees(-3))
    }

    private var bolts: some View {
        ZStack {
            posterBolt(width: 70, height: 150)
                .rotationEffect(.degrees(-18))
                .position(x: 82, y: 300)
            posterBolt(width: 56, height: 120)
                .rotationEffect(.degrees(20))
                .position(x: 528, y: 470)
        }
    }

    private func posterBolt(width: CGFloat, height: CGFloat) -> some View {
        LightningBoltShape()
            .fill(LinearGradient(colors: [BMovie.Palette.paper, BMovie.Palette.explosionYellow], startPoint: .top, endPoint: .bottom))
            .overlay(LightningBoltShape().stroke(.black, lineWidth: 4))
            .frame(width: width, height: height)
    }

    private var guaranteeSticker: some View {
        ZStack {
            StarburstShape(spikes: 14, innerRatio: 0.78)
                .fill(.black)
                .scaleEffect(1.08)
            StarburstShape(spikes: 14, innerRatio: 0.78)
                .fill(BMovie.Palette.explosionYellow)
            VStack(spacing: -2) {
                Text("100%")
                    .font(.system(size: 30, weight: .black).width(.compressed))
                Text("爛片保證")
                    .font(.system(size: 17, weight: .black))
            }
            .foregroundStyle(BMovie.Palette.fireRed)
        }
        .frame(width: 124, height: 124)
        .rotationEffect(.degrees(14))
    }

    /// 品牌角色認證章（THE PINK LEGEND APPROVED）
    private var legendSeal: some View {
        VStack(spacing: 2) {
            PinkLegendMascot()
                .frame(width: 84, height: 84)
                .background(Circle().fill(BMovie.Palette.romancePink))
                .clipShape(Circle())
                .overlay(Circle().strokeBorder(.black, lineWidth: 4))
            Text("PINK LEGEND\nAPPROVED")
                .font(.system(size: 12, weight: .black).width(.condensed))
                .multilineTextAlignment(.center)
                .foregroundStyle(BMovie.Palette.coal)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(BMovie.Palette.explosionYellow)
                .overlay(Rectangle().strokeBorder(.black, lineWidth: 2))
        }
        .rotationEffect(.degrees(-10))
    }

    // MARK: 片名

    private var titleBlock: some View {
        VStack(spacing: 8) {
            PosterText(
                text: content.title,
                font: .system(size: 70, weight: .black),
                fill: LinearGradient(
                    colors: [BMovie.Palette.explosionYellow, BMovie.Palette.lavaOrange, BMovie.Palette.fireRed],
                    startPoint: .top,
                    endPoint: .bottom
                ),
                strokeWidth: 5,
                nearShadow: BMovie.Palette.fireRed,
                farShadow: .black,
                shadowDepth: 5,
                slant: -0.16,
                maxLines: 2
            )
            .frame(maxWidth: .infinity, maxHeight: 190)

            Text(content.tagline)
                .font(.system(size: 21, weight: .heavy))
                .foregroundStyle(BMovie.Palette.paper)
                .lineLimit(2)
                .minimumScaleFactor(0.6)
                .multilineTextAlignment(.center)
                .modifier(SlantEffect(amount: -0.12))

            HStack(spacing: 8) {
                Image(systemName: content.style.symbolName)
                Text("迷因風格：\(content.style.title)")
            }
            .font(.system(size: 17, weight: .black))
            .foregroundStyle(BMovie.Palette.coal)
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .background(content.style.accentColor, in: RoundedRectangle(cornerRadius: 5))
            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(.black, lineWidth: 3))
            .background(RoundedRectangle(cornerRadius: 5).fill(.black).offset(x: 4, y: 4))
            .rotationEffect(.degrees(-2))
            .padding(.top, 4)
        }
    }

    // MARK: 片尾演職員表

    private var billingBlock: some View {
        VStack(spacing: 10) {
            Text("STARRING YOU · DIRECTED BY CHAOS · SCREENPLAY BY NOBODY\nSPECIAL EFFECTS BY TOO MANY EXPLOSIONS · BUDGET $87")
                .font(.system(size: 11, weight: .bold).width(.condensed))
                .foregroundStyle(BMovie.Palette.paper.opacity(0.6))
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.6)

            HStack(spacing: 10) {
                Text("RATED B")
                    .font(.system(size: 16, weight: .black).width(.compressed))
                    .foregroundStyle(BMovie.Palette.paper)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .overlay(Rectangle().strokeBorder(BMovie.Palette.paper, lineWidth: 2))
                Spacer(minLength: 0)
                Text("NOW ON VIDEOCASSETTE")
                    .font(.system(size: 14, weight: .black).width(.expanded))
                    .foregroundStyle(BMovie.Palette.explosionYellow)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Spacer(minLength: 0)
                Text("VHS")
                    .font(.system(size: 18, weight: .black).width(.expanded))
                    .foregroundStyle(BMovie.Palette.coal)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(BMovie.Palette.paper)
            }
        }
        .padding(.top, 14)
    }

    // MARK: 做舊印刷質感

    private var agingOverlay: some View {
        ZStack {
            // 泛黃紙質
            Color(hex: 0xE8C98F).opacity(0.18)
                .blendMode(.multiply)
            // 刮痕
            Canvas { context, size in
                var scratches = Path()
                for index in 0..<14 {
                    let x = Self.noise(index, 1) * size.width
                    let y = Self.noise(index, 2) * size.height
                    let length = 30 + Self.noise(index, 3) * 160
                    scratches.move(to: CGPoint(x: x, y: y))
                    scratches.addLine(to: CGPoint(x: x + (Self.noise(index, 4) - 0.5) * 18, y: y + length))
                }
                context.stroke(scratches, with: .color(BMovie.Palette.paper.opacity(0.18)), lineWidth: 1)
            }
            FilmGrain(density: 0.006, opacity: 0.14)
            // 四角磨損暗角
            RadialGradient(colors: [.clear, .clear, .black.opacity(0.55)], center: .center, startRadius: 200, endRadius: 560)
        }
        .allowsHitTesting(false)
    }

    /// 可重現的雜湊亂數（0...1），讓每次渲染的刮痕位置一致。
    private static func noise(_ a: Int, _ b: Int) -> CGFloat {
        var x = UInt64(truncatingIfNeeded: a &* 2_654_435_761 ^ b &* 40_503)
        x ^= x >> 29
        x &*= 0xbf58_476d_1ce4_e5b9
        x ^= x >> 32
        return CGFloat(x % 10_000) / 10_000
    }
}

#Preview("Movie Poster") {
    ScaledMoviePoster(
        content: MoviePosterContent(
            title: "我的眼睛會噴火",
            tagline: "今年夏天，沒有人是安全的。",
            style: .eyeLightning,
            frame: nil
        )
    )
    .padding()
    .background(BMovie.Palette.coal)
}
