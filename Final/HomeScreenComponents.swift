import AVFoundation
import PhotosUI
import SwiftUI

// MARK: - 首頁元件
//
// 這些元件只負責外觀，所有動作都透過 closure / Binding 交回 CameraRecordingScreen，
// 錄影、相簿載入、範例影片等功能仍完全由原本的 CameraRecorder 處理。

// MARK: A. 頂部品牌區

struct HomeBrandHeader: View {
    let isReady: Bool
    let isRecording: Bool
    let remainingSeconds: Int

    var body: some View {
        HStack(spacing: BMovie.Spacing.m) {
            // Logo：小爆炸裡面放一卷底片
            ZStack {
                ComicExplosion(spikes: 10)
                Image(systemName: "film.fill")
                    .font(.system(size: 13, weight: .black))
                    .foregroundStyle(BMovie.Palette.coal)
            }
            .frame(width: 46, height: 46)

            VStack(alignment: .leading, spacing: 0) {
                Text("B-MOVIE MEME LAB.")
                    .font(BMovie.Typography.tagline)
                    .foregroundStyle(BMovie.Palette.explosionYellow)
                Text("生活印刷廠")
                    .font(BMovie.Typography.posterCJK(24))
                    .foregroundStyle(BMovie.Palette.paper)
                    .shadow(color: BMovie.Palette.fireRed, radius: 0, x: 2, y: 2)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .accessibilityElement(children: .combine)

            Spacer(minLength: BMovie.Spacing.s)

            // 專案沒有設定頁，右上角改放相機狀態，讓使用者一眼知道能不能錄。
            CameraStatusChip(isReady: isReady, isRecording: isRecording, remainingSeconds: remainingSeconds)
        }
    }
}

struct CameraStatusChip: View {
    let isReady: Bool
    let isRecording: Bool
    let remainingSeconds: Int

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(dotColor)
                .frame(width: 8, height: 8)
            Text(label)
                .font(.caption.weight(.heavy).monospacedDigit())
                .lineLimit(1)
        }
        .foregroundStyle(BMovie.Palette.paper)
        .padding(.horizontal, 10)
        .frame(minHeight: 30)
        .background(chipColor, in: RoundedRectangle(cornerRadius: BMovie.Radius.chip, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: BMovie.Radius.chip, style: .continuous)
                .strokeBorder(.black, lineWidth: 1.5)
        )
        .accessibilityElement(children: .combine)
    }

    private var label: String {
        if isRecording { return "REC \(remainingSeconds)s" }
        return isReady ? "相機待命" : "相機未就緒"
    }

    private var dotColor: Color {
        if isRecording { return BMovie.Palette.paper }
        return isReady ? Color.green : BMovie.Palette.mutedText
    }

    private var chipColor: Color {
        isRecording ? BMovie.Palette.fireRed : BMovie.Palette.card
    }
}

// MARK: B. 首頁主視覺

/// 主標題＋背景爆炸＋即時取景器（像海報中央的「主演：你」）。
struct HomeHeroPoster: View {
    let isReady: Bool
    let isRecording: Bool
    let remainingSeconds: Int
    let statusMessage: String
    let style: MemeStyle

    @State private var hasAppeared = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: BMovie.Spacing.m) {
            titleBlock
            HomeViewfinder(
                isReady: isReady,
                isRecording: isRecording,
                remainingSeconds: remainingSeconds,
                statusMessage: statusMessage,
                style: style
            )
        }
        .onAppear {
            guard !hasAppeared else { return }
            if reduceMotion {
                hasAppeared = true
            } else {
                withAnimation(.spring(response: 0.55, dampingFraction: 0.55)) {
                    hasAppeared = true
                }
            }
        }
    }

    private var titleBlock: some View {
        ZStack {
            // 背景爆炸影片：放射狀遮罩讓邊緣融進煤黑背景，作為裝飾不搶字
            LoopingVideoBackground(resourceName: "explode_video", fileExtension: "mp4")
                .opacity(0.7)
                .mask {
                    RadialGradient(
                        colors: [.white, .white.opacity(0.5), .clear],
                        center: .center,
                        startRadius: 8,
                        endRadius: 170
                    )
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)

            SpeedLines(color: BMovie.Palette.explosionYellow.opacity(0.12), innerRadius: 0.35)

            // 靜態的漫畫爆炸與閃電，壓在標題後面的左右兩側
            ComicExplosion(spikes: 12)
                .frame(width: 74, height: 74)
                .rotationEffect(.degrees(-12))
                .offset(x: -150, y: -46)
                .opacity(0.9)
            ComicExplosion(spikes: 10)
                .frame(width: 58, height: 58)
                .offset(x: 152, y: 48)
                .opacity(0.9)
            decorativeBolt
                .frame(width: 26, height: 54)
                .rotationEffect(.degrees(16))
                .offset(x: 150, y: -40)
            decorativeBolt
                .frame(width: 22, height: 46)
                .rotationEffect(.degrees(-18))
                .offset(x: -148, y: 46)

            VStack(spacing: -4) {
                PosterText(
                    text: "你的影片，",
                    font: BMovie.Typography.posterCJK(40),
                    fill: BMovie.Palette.explosionYellow
                )
                PosterText(
                    text: "需要一場爆炸！",
                    font: BMovie.Typography.posterCJK(46),
                    fill: BMovie.Palette.fireRed,
                    nearShadow: BMovie.Palette.explosionYellow
                )
                Text("NO BUDGET. NO LOGIC. JUST EXPLOSIONS.")
                    .font(BMovie.Typography.tagline)
                    .foregroundStyle(BMovie.Palette.paper.opacity(0.85))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.black.opacity(0.7))
                    .padding(.top, 6)
            }
            .scaleEffect(hasAppeared ? 1 : 0.82)
            .opacity(hasAppeared ? 1 : 0)
        }
        .frame(height: 170)
        .frame(maxWidth: .infinity)
        .clipped()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("你的影片，需要一場爆炸！")
    }

    private var decorativeBolt: some View {
        LightningBoltShape()
            .fill(LinearGradient(colors: [BMovie.Palette.paper, BMovie.Palette.explosionYellow], startPoint: .top, endPoint: .bottom))
            .overlay(LightningBoltShape().stroke(Color.black, lineWidth: 2))
            .accessibilityHidden(true)
    }
}

/// 首頁取景器：顯示前鏡頭即時畫面，讓使用者按下 ROLL CAMERA 前就能看到自己。
/// 實際的相機畫面由 SharedCameraPreview 畫在取景器正下方，這裡只負責外框、標籤與位置回報。
struct HomeViewfinder: View {
    let isReady: Bool
    let isRecording: Bool
    let remainingSeconds: Int
    let statusMessage: String
    let style: MemeStyle

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: BMovie.Radius.card, style: .continuous)

        ZStack {
            // 透明洞：回報位置給 SharedCameraPreview，讓底下的共用預覽對齊到這裡
            Color.clear
                .anchorPreference(key: ViewfinderAnchorKey.self, value: .bounds) { $0 }

            if !isReady {
                // 權限尚未允許或相機啟動失敗：清楚告訴使用者怎麼辦
                ZStack {
                    BMovie.Palette.card
                    VStack(spacing: BMovie.Spacing.s) {
                        Image(systemName: "video.slash.fill")
                            .font(.title2)
                            .foregroundStyle(BMovie.Palette.explosionYellow)
                        Text("鏡頭還在後台化妝")
                            .font(.headline)
                            .foregroundStyle(BMovie.Palette.paper)
                        Text(statusMessage)
                            .font(.footnote)
                            .foregroundStyle(BMovie.Palette.mutedText)
                            .multilineTextAlignment(.center)
                    }
                    .padding()
                }
            }

            ViewfinderCorners()
                .stroke(BMovie.Palette.paper.opacity(0.85), lineWidth: 2.5)
                .padding(10)
                .allowsHitTesting(false)

            VStack {
                HStack {
                    recLabel
                    Spacer()
                    Label(style.title, systemImage: style.symbolName)
                        .font(.caption2.weight(.heavy))
                        .foregroundStyle(BMovie.Palette.paper)
                        .lineLimit(1)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(style.accentColor.opacity(0.85), in: Capsule())
                }
                Spacer()
                if isReady {
                    Text(statusMessage)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(BMovie.Palette.paper)
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Color.black.opacity(0.6), in: Capsule())
                }
            }
            .padding(18)
        }
        .frame(height: 168)
        .clipShape(shape)
        .overlay(shape.strokeBorder(isRecording ? BMovie.Palette.fireRed : Color.black, lineWidth: 3))
        // 硬陰影改由 SharedCameraPreview 繪製（放在這裡會蓋住底下的相機畫面）
        .accessibilityElement(children: .combine)
        .accessibilityLabel(isRecording ? "取景器，錄影中，剩餘 \(remainingSeconds) 秒" : "取景器，\(statusMessage)")
    }

    private var recLabel: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(isRecording ? BMovie.Palette.fireRed : BMovie.Palette.mutedText)
                .frame(width: 9, height: 9)
            Text(isRecording ? "REC 00:\(String(format: "%02d", remainingSeconds))" : "STANDBY")
                .font(.caption.weight(.black).monospacedDigit())
                .foregroundStyle(BMovie.Palette.paper)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Color.black.opacity(0.6), in: Capsule())
    }
}

/// 首頁取景器在畫面上的位置，供 SharedCameraPreview 對齊。
struct ViewfinderAnchorKey: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil

    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = value ?? nextValue()
    }
}

/// 全畫面唯一的相機預覽：首頁時對齊取景器（含圓角與硬陰影），錄影畫面時放大成全螢幕。
/// 預覽圖層從頭到尾不會被移除或重建，切換畫面時就不會觸發 AVCaptureSession 重新配置。
struct SharedCameraPreview: View {
    let session: AVCaptureSession
    let viewfinderAnchor: Anchor<CGRect>?
    let isFullScreen: Bool

    var body: some View {
        GeometryReader { proxy in
            let rect = isFullScreen
                ? CGRect(origin: .zero, size: proxy.size)
                : viewfinderAnchor.map { proxy[$0] } ?? .zero
            let shape = RoundedRectangle(cornerRadius: isFullScreen ? 0 : BMovie.Radius.card, style: .continuous)

            ZStack(alignment: .topLeading) {
                // 全螢幕時的黑底
                Color.black
                    .opacity(isFullScreen ? 1 : 0)

                // 首頁取景器的海報式硬陰影
                shape
                    .fill(Color.black)
                    .frame(width: rect.width, height: rect.height)
                    .offset(x: rect.minX + 5, y: rect.minY + 5)
                    .opacity(isFullScreen ? 0 : 1)

                CameraPreview(session: session)
                    .frame(width: rect.width, height: rect.height)
                    .clipShape(shape)
                    .offset(x: rect.minX, y: rect.minY)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// 取景器四角的對焦框。
struct ViewfinderCorners: Shape {
    var length: CGFloat = 18

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let corners: [(CGPoint, CGFloat, CGFloat)] = [
            (CGPoint(x: rect.minX, y: rect.minY), 1, 1),
            (CGPoint(x: rect.maxX, y: rect.minY), -1, 1),
            (CGPoint(x: rect.minX, y: rect.maxY), 1, -1),
            (CGPoint(x: rect.maxX, y: rect.maxY), -1, -1)
        ]
        for (point, dx, dy) in corners {
            path.move(to: CGPoint(x: point.x + dx * length, y: point.y))
            path.addLine(to: point)
            path.addLine(to: CGPoint(x: point.x, y: point.y + dy * length))
        }
        return path
    }
}

// MARK: 區塊標題

struct HomeSectionHeader: View {
    let step: Int
    let title: String
    let subtitle: String

    var body: some View {
        HStack(alignment: .center, spacing: BMovie.Spacing.s) {
            Text("\(step)")
                .font(BMovie.Typography.posterLatin(22))
                .foregroundStyle(BMovie.Palette.coal)
                .frame(width: 30, height: 30)
                .background(BMovie.Palette.explosionYellow, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(.black, lineWidth: 2))
                .rotationEffect(.degrees(-6))

            VStack(alignment: .leading, spacing: 0) {
                PosterText(
                    text: title,
                    font: BMovie.Typography.sectionTitle,
                    fill: BMovie.Palette.explosionYellow,
                    strokeWidth: 2,
                    shadowDepth: 2,
                    slant: -0.12
                )
                .padding(.leading, -6)
                .padding(.vertical, -6)
                Text(subtitle)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(BMovie.Palette.mutedText)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

// MARK: C. 迷因風格選擇

struct ChooseYourChaosSection: View {
    @Binding var selectedStyle: MemeStyle

    private let columns = [
        GridItem(.flexible(), spacing: BMovie.Spacing.m),
        GridItem(.flexible(), spacing: BMovie.Spacing.m)
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: BMovie.Spacing.m) {
            HomeSectionHeader(step: 1, title: "CHOOSE YOUR CHAOS!", subtitle: "選一種失控方式")

            LazyVGrid(columns: columns, spacing: BMovie.Spacing.m) {
                ForEach(MemeStyle.allCases) { style in
                    MemeStyleCard(style: style, isSelected: selectedStyle == style) {
                        selectedStyle = style
                    }
                }
                // 最後一張：隨機抽一個風格（不是真正的風格，不會存進片庫）
                RandomChaosCard(selectedStyle: $selectedStyle)
            }

            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "sparkles")
                    .foregroundStyle(selectedStyle.accentColor)
                Text("已選取：\(selectedStyle.title)（\(selectedStyle.effectSummary)）")
                    .foregroundStyle(BMovie.Palette.mutedText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .font(.caption)
        }
        .sensoryFeedback(.selection, trigger: selectedStyle)
    }
}

/// 單張迷因風格卡片：統一尺寸、各自主題視覺；選取時黃框＋勾選章＋彈跳＋狀聲詞爆炸。
struct MemeStyleCard: View {
    let style: MemeStyle
    let isSelected: Bool
    let action: () -> Void

    @State private var tapCount = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let cardHeight: CGFloat = 138

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: BMovie.Radius.card, style: .continuous)
        let disablesBounce = reduceMotion

        Button {
            tapCount += 1
            action()
        } label: {
            ZStack(alignment: .bottomLeading) {
                LinearGradient(colors: style.gradientColors, startPoint: .topTrailing, endPoint: .bottomLeading)

                HalftoneField(
                    color: Color.black.opacity(0.28),
                    spacing: 7,
                    maxDotRadius: 2.2,
                    focus: .bottomLeading,
                    reach: 0.9
                )

                StyleCardMotif(style: style)

                // 底部壓暗，確保文字在任何主題色上都清楚
                LinearGradient(colors: [.clear, .black.opacity(0.7)], startPoint: .center, endPoint: .bottom)

                VStack(alignment: .leading, spacing: 2) {
                    Text(style.posterTitle)
                        .font(titleFont)
                        .foregroundStyle(BMovie.Palette.paper)
                        .lineLimit(2)
                        .minimumScaleFactor(0.6)
                        .shadow(color: .black, radius: 0, x: 2, y: 2)
                        .modifier(SlantEffect(amount: -0.1))
                    Text(style.tagline)
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(BMovie.Palette.paper.opacity(0.85))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                .padding(10)
            }
            .frame(maxWidth: .infinity)
            .frame(height: cardHeight)
            .clipShape(shape)
            // 未選取：略降飽和與亮度，但保留原色，仍然一眼可辨
            .saturation(isSelected ? 1 : 0.7)
            .brightness(isSelected ? 0.03 : -0.1)
            .overlay(
                shape.strokeBorder(
                    isSelected ? BMovie.Palette.explosionYellow : Color.black,
                    lineWidth: isSelected ? 3.5 : 2
                )
            )
            .background(shape.fill(Color.black).offset(x: isSelected ? 5 : 3, y: isSelected ? 5 : 3))
            .overlay(alignment: .topLeading) {
                if isSelected {
                    SelectedStamp()
                        .offset(x: -6, y: -8)
                        .transition(.scale(scale: 0.3).combined(with: .opacity))
                }
            }
            .overlay(alignment: .topTrailing) {
                ImpactBurst(trigger: tapCount, word: style.impactWord, size: 70)
                    .offset(x: 16, y: -20)
            }
            .keyframeAnimator(initialValue: CGFloat(1), trigger: tapCount) { content, scale in
                content.scaleEffect(disablesBounce ? 1 : scale)
            } keyframes: { _ in
                KeyframeTrack {
                    LinearKeyframe(0.93, duration: 0.07)
                    SpringKeyframe(1.05, duration: 0.18, spring: .bouncy)
                    SpringKeyframe(1.0, duration: 0.25, spring: .smooth)
                }
            }
            .animation(.spring(response: 0.3, dampingFraction: 0.65), value: isSelected)
        }
        .buttonStyle(PressableButtonStyle(pressedScale: 0.96))
        .zIndex(tapCount > 0 && isSelected ? 1 : 0)
        .accessibilityLabel("\(style.title)，\(style.tagline)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var titleFont: Font {
        switch style {
        case .womenchi, .hussHussHuss: BMovie.Typography.posterLatin(28)
        case .romanticLove, .eyeLightning, .explosion, .pointyChin, .bigMouth, .pointyNose: BMovie.Typography.posterCJK(22)
        }
    }
}

/// 選取章：黃底黑框勾勾。
private struct SelectedStamp: View {
    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "checkmark")
                .font(.system(size: 11, weight: .black))
            Text("已選")
                .font(.caption2.weight(.black))
        }
        .foregroundStyle(BMovie.Palette.coal)
        .padding(.horizontal, 7)
        .padding(.vertical, 4)
        .background(BMovie.Palette.explosionYellow, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(.black, lineWidth: 2))
        .rotationEffect(.degrees(-8))
        .accessibilityHidden(true)
    }
}

/// 每張卡片右上角的主題插圖（靜態，不持續耗電）。
private struct StyleCardMotif: View {
    let style: MemeStyle

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.clear
            switch style {
            case .romanticLove:
                romance
            case .womenchi:
                womenchi
            case .hussHussHuss:
                huss
            case .eyeLightning:
                lightning
            case .explosion:
                explosion
            case .pointyChin:
                pointyChin
            case .bigMouth:
                bigMouth
            case .pointyNose:
                pointyNose
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var romance: some View {
        ZStack {
            heart(size: 46, color: BMovie.Palette.paper, rotation: 12).offset(x: -18, y: 18)
            heart(size: 28, color: Color(hex: 0xFFB3D1), rotation: -16).offset(x: -64, y: 10)
            heart(size: 20, color: BMovie.Palette.paper.opacity(0.8), rotation: 20).offset(x: -10, y: 62)
            Image(systemName: "sparkle")
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(BMovie.Palette.explosionYellow)
                .offset(x: -56, y: 44)
            Image(systemName: "sparkle")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(BMovie.Palette.paper)
                .offset(x: -82, y: 30)
        }
        .frame(width: 1, height: 1, alignment: .topTrailing)
        .padding(.top, 4)
    }

    private func heart(size: CGFloat, color: Color, rotation: Double) -> some View {
        ZStack {
            Image(systemName: "heart.fill")
                .font(.system(size: size + 4))
                .foregroundStyle(Color.black)
            Image(systemName: "heart.fill")
                .font(.system(size: size))
                .foregroundStyle(color)
        }
        .rotationEffect(.degrees(rotation))
    }

    private var womenchi: some View {
        ZStack(alignment: .topTrailing) {
            // 邪典氣場：同心圓光環
            ForEach(0..<3, id: \.self) { ring in
                Circle()
                    .stroke(Color(hex: 0xB07CFF).opacity(0.5 - Double(ring) * 0.13), lineWidth: 2)
                    .frame(width: 70 + CGFloat(ring) * 26, height: 70 + CGFloat(ring) * 26)
                    .offset(x: 14 + CGFloat(ring) * 13, y: -14 - CGFloat(ring) * 13)
            }
            // 既有素材：Sad Cry Sticker 動態貼圖
            AnimatedGIFView(resourceName: "Sad Cry Sticker")
                .frame(width: 62, height: 58)
                .padding(.top, 8)
                .padding(.trailing, 8)
            Image(systemName: "drop.fill")
                .font(.system(size: 13))
                .foregroundStyle(Color(hex: 0x9FD4FF))
                .offset(x: -74, y: 22)
            Image(systemName: "drop.fill")
                .font(.system(size: 9))
                .foregroundStyle(Color(hex: 0x9FD4FF).opacity(0.8))
                .offset(x: -64, y: 46)
        }
    }

    private var huss: some View {
        ZStack(alignment: .topTrailing) {
            ComicExplosion(spikes: 12)
                .frame(width: 92, height: 92)
                .offset(x: 18, y: -18)
            Image(systemName: "flame.fill")
                .font(.system(size: 26, weight: .black))
                .foregroundStyle(BMovie.Palette.coal)
                .offset(x: -16, y: 14)
            Text("!!")
                .font(BMovie.Typography.posterLatin(26))
                .foregroundStyle(BMovie.Palette.explosionYellow)
                .shadow(color: .black, radius: 0, x: 2, y: 2)
                .offset(x: -84, y: 8)
        }
    }

    private var lightning: some View {
        ZStack(alignment: .topTrailing) {
            bolt(width: 34, height: 70, rotation: 14).offset(x: -16, y: 6)
            bolt(width: 20, height: 42, rotation: -20).offset(x: -64, y: 16)
            bolt(width: 14, height: 28, rotation: 30).offset(x: -46, y: 62)
            Image(systemName: "eye.fill")
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(BMovie.Palette.paper)
                .shadow(color: .black, radius: 0, x: 1.5, y: 1.5)
                .offset(x: -92, y: 8)
        }
    }

    private func bolt(width: CGFloat, height: CGFloat, rotation: Double) -> some View {
        LightningBoltShape()
            .fill(LinearGradient(colors: [BMovie.Palette.paper, Color(hex: 0x9BE7FF)], startPoint: .top, endPoint: .bottom))
            .overlay(LightningBoltShape().stroke(Color.black, lineWidth: 2))
            .frame(width: width, height: height)
            .rotationEffect(.degrees(rotation))
    }

    private var explosion: some View {
        ZStack(alignment: .topTrailing) {
            ComicExplosion(spikes: 14)
                .frame(width: 96, height: 96)
                .offset(x: 18, y: -18)
            // 酷的人不回頭看爆炸
            Image(systemName: "sunglasses.fill")
                .font(.system(size: 30, weight: .black))
                .foregroundStyle(BMovie.Palette.coal)
                .rotationEffect(.degrees(-10))
                .offset(x: -12, y: 20)
            Text("3·2·1")
                .font(BMovie.Typography.posterLatin(20))
                .foregroundStyle(BMovie.Palette.paper)
                .shadow(color: .black, radius: 0, x: 2, y: 2)
                .offset(x: -86, y: 10)
        }
    }

    private var pointyChin: some View {
        ZStack(alignment: .topTrailing) {
            cartoonFace(PointyChinFaceShape(), width: 52, height: 86)
                .offset(x: -20, y: 4)
            Image(systemName: "sparkle")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(BMovie.Palette.explosionYellow)
                .offset(x: -14, y: 84)
            Text("!!")
                .font(BMovie.Typography.posterLatin(24))
                .foregroundStyle(BMovie.Palette.explosionYellow)
                .shadow(color: .black, radius: 0, x: 2, y: 2)
                .offset(x: -84, y: 8)
        }
    }

    private var bigMouth: some View {
        ZStack(alignment: .topTrailing) {
            ZStack {
                Image(systemName: "mouth.fill")
                    .font(.system(size: 62))
                    .foregroundStyle(Color.black)
                Image(systemName: "mouth.fill")
                    .font(.system(size: 56))
                    .foregroundStyle(BMovie.Palette.paper)
            }
            .rotationEffect(.degrees(-8))
            .offset(x: -10, y: 8)
            Text("300%")
                .font(BMovie.Typography.posterLatin(22))
                .foregroundStyle(BMovie.Palette.explosionYellow)
                .shadow(color: .black, radius: 0, x: 2, y: 2)
                .rotationEffect(.degrees(-10))
                .offset(x: -80, y: 12)
        }
    }

    private var pointyNose: some View {
        ZStack(alignment: .topTrailing) {
            // 鼻子從臉中間往左凸出去
            NoseSpikeShape()
                .fill(BMovie.Palette.paper)
                .overlay(NoseSpikeShape().stroke(Color.black, lineWidth: 2.5))
                .frame(width: 62, height: 18)
                .offset(x: -50, y: 40)
            cartoonFace(Circle(), width: 58, height: 58)
                .offset(x: -8, y: 14)
            Image(systemName: "sparkle")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(BMovie.Palette.explosionYellow)
                .offset(x: -108, y: 30)
        }
    }

    /// 白臉黑框＋兩顆眼睛的漫畫臉。
    private func cartoonFace(_ shape: some Shape, width: CGFloat, height: CGFloat) -> some View {
        ZStack(alignment: .top) {
            shape
                .fill(BMovie.Palette.paper)
                .overlay(shape.stroke(Color.black, lineWidth: 2.5))
            HStack(spacing: width * 0.22) {
                Circle().fill(Color.black).frame(width: 6, height: 6)
                Circle().fill(Color.black).frame(width: 6, height: 6)
            }
            .padding(.top, min(width, height) * 0.36)
        }
        .frame(width: width, height: height)
    }
}

/// 下巴拉成尖錐的臉型（上半圓弧、下半收成一個尖）。
private struct PointyChinFaceShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let top = rect.minY + rect.height * 0.32
        path.move(to: CGPoint(x: rect.minX, y: top))
        path.addCurve(
            to: CGPoint(x: rect.maxX, y: top),
            control1: CGPoint(x: rect.minX, y: rect.minY - rect.height * 0.08),
            control2: CGPoint(x: rect.maxX, y: rect.minY - rect.height * 0.08)
        )
        path.addQuadCurve(to: CGPoint(x: rect.midX, y: rect.maxY), control: CGPoint(x: rect.maxX - rect.width * 0.06, y: rect.minY + rect.height * 0.68))
        path.addQuadCurve(to: CGPoint(x: rect.minX, y: top), control: CGPoint(x: rect.minX + rect.width * 0.06, y: rect.minY + rect.height * 0.68))
        path.closeSubpath()
        return path
    }
}

/// 往左凸出的尖鼻子（右邊寬、左邊尖）。
private struct NoseSpikeShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.midY), control: CGPoint(x: rect.midX, y: rect.minY + rect.height * 0.2))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.maxY), control: CGPoint(x: rect.midX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

/// 隨機卡：點下去像拉霸一樣在各風格間快速跳動、越轉越慢，最後隨機停在一個與目前不同的風格並選取它。
/// 它本身不是 MemeStyle，不會存進片庫；選取結果就是一般的風格卡。
struct RandomChaosCard: View {
    @Binding var selectedStyle: MemeStyle

    @State private var isRolling = false
    @State private var tapCount = 0
    @State private var rollTask: Task<Void, Never>?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let cardHeight: CGFloat = 138
    /// 拉霸跳動次數與起始間隔（每一步間隔乘上 slowdown，越轉越慢）。
    private let rollSteps = 12
    private let firstStepSeconds = 0.06
    private let slowdown = 1.22

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: BMovie.Radius.card, style: .continuous)
        let accents = MemeStyle.allCases.map(\.accentColor)

        Button(action: roll) {
            ZStack(alignment: .bottomLeading) {
                // 所有風格主題色組成的轉盤漸層
                AngularGradient(colors: accents + [accents.first ?? .white], center: .topTrailing)

                HalftoneField(
                    color: Color.black.opacity(0.28),
                    spacing: 7,
                    maxDotRadius: 2.2,
                    focus: .bottomLeading,
                    reach: 0.9
                )

                ZStack(alignment: .topTrailing) {
                    Color.clear
                    dice
                }

                LinearGradient(colors: [.clear, .black.opacity(0.7)], startPoint: .center, endPoint: .bottom)

                VStack(alignment: .leading, spacing: 2) {
                    Text("RANDOM!")
                        .font(BMovie.Typography.posterLatin(28))
                        .foregroundStyle(BMovie.Palette.paper)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .shadow(color: .black, radius: 0, x: 2, y: 2)
                        .modifier(SlantEffect(amount: -0.1))
                    Text(isRolling ? "命運轉盤轉動中……" : "命運轉盤・隨機抽一個失控")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(BMovie.Palette.paper.opacity(0.85))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                .padding(10)
            }
            .frame(maxWidth: .infinity)
            .frame(height: cardHeight)
            .clipShape(shape)
            .overlay(
                shape.strokeBorder(
                    isRolling ? BMovie.Palette.explosionYellow : Color.black,
                    lineWidth: isRolling ? 3.5 : 2
                )
            )
            .background(shape.fill(Color.black).offset(x: 3, y: 3))
            .overlay(alignment: .topTrailing) {
                ImpactBurst(trigger: tapCount, word: "??!", size: 70)
                    .offset(x: 16, y: -20)
            }
            .animation(.spring(response: 0.3, dampingFraction: 0.65), value: isRolling)
        }
        .buttonStyle(PressableButtonStyle(pressedScale: 0.96))
        .disabled(isRolling)
        .onDisappear { rollTask?.cancel() }
        .accessibilityLabel("隨機風格，隨機抽一種失控方式")
        .accessibilityHint("點兩下後會隨機選取一種風格")
    }

    /// 兩顆骰子；拉霸每跳一步就彈一下。
    private var dice: some View {
        ZStack(alignment: .topTrailing) {
            Image(systemName: "die.face.5.fill")
                .font(.system(size: 44, weight: .bold))
                .foregroundStyle(BMovie.Palette.paper, BMovie.Palette.coal)
                .rotationEffect(.degrees(14))
                .offset(x: -14, y: 10)
            Image(systemName: "die.face.3.fill")
                .font(.system(size: 30, weight: .bold))
                .foregroundStyle(BMovie.Palette.paper, BMovie.Palette.coal)
                .rotationEffect(.degrees(-18))
                .offset(x: -64, y: 26)
        }
        .shadow(color: .black, radius: 0, x: 2, y: 2)
        .symbolEffect(.bounce, value: selectedStyle)
    }

    private func roll() {
        guard !isRolling else { return }
        tapCount += 1
        let finalStyle = MemeStyle.allCases.filter { $0 != selectedStyle }.randomElement() ?? selectedStyle
        guard !reduceMotion else {
            selectedStyle = finalStyle
            return
        }

        isRolling = true
        rollTask = Task { @MainActor in
            var delay = firstStepSeconds
            for _ in 0..<rollSteps {
                // 每一步跳到「與上一步不同」的風格，看起來像轉盤在跑。
                selectedStyle = MemeStyle.allCases.filter { $0 != selectedStyle }.randomElement() ?? finalStyle
                try? await Task.sleep(for: .seconds(delay))
                if Task.isCancelled { break }
                delay *= slowdown
            }
            selectedStyle = finalStyle
            isRolling = false
        }
    }
}

// MARK: D. 影片輸入區

struct VideoInputPanel: View {
    @Binding var pickedVideoItem: PhotosPickerItem?
    let isLoading: Bool
    let isRecording: Bool
    let onOpenCamera: () -> Void
    let onLoadSample: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: BMovie.Spacing.m) {
            HomeSectionHeader(step: 2, title: "INSERT FOOTAGE!", subtitle: "丟一段影片進來，剩下交給爆炸")

            // 主要入口：從相簿選擇影片
            PhotosPicker(selection: $pickedVideoItem, matching: .videos) {
                InputButtonLabel(
                    title: "從相簿選擇影片",
                    caption: "挑一段影片，準備讓它失控",
                    systemImage: "photo.on.rectangle.angled",
                    iconBackground: BMovie.Palette.coal,
                    iconColor: BMovie.Palette.explosionYellow
                )
            }
            .buttonStyle(PosterButtonStyle(kind: .primary))
            .disabled(isLoading || isRecording)

            // 次要入口：直接開啟相機（全螢幕取景）
            Button(action: onOpenCamera) {
                InputButtonLabel(
                    title: "直接開啟相機",
                    caption: "全螢幕取景・最多 15 秒",
                    systemImage: "video.fill",
                    iconBackground: BMovie.Palette.fireRed,
                    iconColor: BMovie.Palette.paper
                )
            }
            .buttonStyle(PosterButtonStyle(kind: .secondary))
            .disabled(isLoading)

            // 原本的「載入開發測試影片」功能
            Button(action: onLoadSample) {
                Label("試玩範例影片", systemImage: "film.stack")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(BMovie.Palette.mutedText)
                    .frame(maxWidth: .infinity, minHeight: BMovie.minimumTapSize)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressableButtonStyle())
            .disabled(isLoading || isRecording)
            .opacity(isLoading || isRecording ? 0.45 : 1)

            if isLoading {
                HStack(spacing: BMovie.Spacing.s) {
                    ProgressView()
                        .tint(BMovie.Palette.explosionYellow)
                    Text("正在施展不必要的魔法……")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(BMovie.Palette.paper)
                }
                .frame(maxWidth: .infinity)
                .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: isLoading)
    }
}

private struct InputButtonLabel: View {
    let title: String
    let caption: String
    let systemImage: String
    let iconBackground: Color
    let iconColor: Color

    var body: some View {
        HStack(spacing: BMovie.Spacing.m) {
            Image(systemName: systemImage)
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(iconColor)
                .frame(width: 44, height: 44)
                .background(iconBackground, in: RoundedRectangle(cornerRadius: 9, style: .continuous))

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(BMovie.Typography.buttonTitle)
                Text(caption)
                    .font(BMovie.Typography.buttonCaption)
                    .opacity(0.75)
            }
            .multilineTextAlignment(.leading)

            Spacer(minLength: 0)

            Image(systemName: "chevron.right")
                .font(.system(size: 15, weight: .black))
                .opacity(0.6)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(minHeight: 66)
        .contentShape(Rectangle())
    }
}

// MARK: E. 底部操作區（錄影鍵）

/// 電影場記板風格的錄影列。功能與原本的錄影鍵相同：開始／停止錄影。
struct RollCameraBar: View {
    let isRecording: Bool
    let isEnabled: Bool
    let remainingSeconds: Int
    let statusMessage: String
    let action: () -> Void

    @State private var tapCount = 0
    /// 按下當下決定狀聲詞：開始錄影 ACTION!、停止錄影 CUT!
    @State private var burstWord = "ACTION!"

    var body: some View {
        VStack(spacing: 0) {
            ClapperStripes()
                .frame(height: 10)
                .overlay(alignment: .bottom) {
                    Rectangle().fill(Color.black).frame(height: 2)
                }

            VStack(spacing: BMovie.Spacing.s) {
                if !isEnabled {
                    Label(statusMessage, systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(BMovie.Palette.explosionYellow)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                }

                Button {
                    burstWord = isRecording ? "CUT!" : "ACTION!"
                    tapCount += 1
                    action()
                } label: {
                    HStack(spacing: BMovie.Spacing.m) {
                        RecordGlyph(isRecording: isRecording, size: 46)

                        VStack(alignment: .leading, spacing: 0) {
                            Text(isRecording ? "CUT!" : "ROLL CAMERA!")
                                .font(BMovie.Typography.posterLatin(28))
                                .lineLimit(1)
                                .modifier(SlantEffect(amount: -0.12))
                            Text(isRecording ? "剩餘 \(remainingSeconds) 秒・再按一次停止" : "進入錄影畫面・最多 15 秒")
                                .font(BMovie.Typography.buttonCaption.monospacedDigit())
                                .opacity(0.85)
                        }

                        Spacer(minLength: 0)

                        Image(systemName: isRecording ? "stop.fill" : "movieclapper.fill")
                            .font(.system(size: 22, weight: .bold))
                            .opacity(0.8)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .frame(minHeight: 64)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PosterButtonStyle(kind: .record))
                .disabled(!isEnabled)
                .overlay(alignment: .topTrailing) {
                    ImpactBurst(trigger: tapCount, word: burstWord, size: 84)
                        .offset(x: 6, y: -34)
                }
                .accessibilityLabel(isRecording ? "停止錄影" : "開啟錄影畫面")
                .accessibilityHint(isRecording ? "剩餘 \(remainingSeconds) 秒" : "最多錄 15 秒")
            }
            .frame(maxWidth: 560)
            .padding(.horizontal, BMovie.Spacing.screenEdge)
            .padding(.top, BMovie.Spacing.m)
            .padding(.bottom, BMovie.Spacing.s)
            .frame(maxWidth: .infinity)
        }
        // 實色底並延伸到底部安全區域，捲動內容不會從錄影列下方透出來
        .background(BMovie.Palette.coal.ignoresSafeArea(.container, edges: .bottom))
    }
}

/// 錄影圖示：白圈紅點；錄影中變成方形停止鍵。
struct RecordGlyph: View {
    let isRecording: Bool
    var size: CGFloat = 46

    var body: some View {
        ZStack {
            Circle()
                .fill(BMovie.Palette.paper)
            Circle()
                .strokeBorder(Color.black, lineWidth: 2.5)
            RoundedRectangle(cornerRadius: isRecording ? size * 0.1 : size * 0.4, style: .continuous)
                .fill(BMovie.Palette.fireRed)
                .frame(width: isRecording ? size * 0.38 : size * 0.72, height: isRecording ? size * 0.38 : size * 0.72)
        }
        .frame(width: size, height: size)
        .animation(.spring(response: 0.3, dampingFraction: 0.6), value: isRecording)
        .accessibilityHidden(true)
    }
}

// MARK: 全螢幕相機（「直接開啟相機」）

/// 相機畫面本身由 SharedCameraPreview 提供（放大成全螢幕），這裡只疊控制介面。
struct CameraStageView: View {
    let isReady: Bool
    let isRecording: Bool
    let remainingSeconds: Int
    let statusMessage: String
    let style: MemeStyle
    let cameraPosition: AVCaptureDevice.Position
    let onClose: () -> Void
    let onToggleRecording: () -> Void
    let onSwitchCamera: () -> Void

    @State private var tapCount = 0
    @State private var burstWord = "ACTION!"
    /// ROLL CAMERA! 進場時從底部往上浮的動畫狀態。
    @State private var isRollButtonRaised = false

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [.black.opacity(0.65), .clear, .clear, .black.opacity(0.7)],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()
            .allowsHitTesting(false)

            ViewfinderCorners(length: 28)
                .stroke(BMovie.Palette.paper.opacity(0.8), lineWidth: 3)
                .padding(.horizontal, 22)
                .padding(.vertical, 90)
                .allowsHitTesting(false)
                .accessibilityHidden(true)

            VStack(spacing: BMovie.Spacing.m) {
                HStack {
                    Button(action: onClose) {
                        Label("返回", systemImage: "chevron.left")
                            .font(.headline.weight(.heavy))
                            .padding(.horizontal, 14)
                            .frame(minHeight: BMovie.minimumTapSize)
                    }
                    .buttonStyle(PosterButtonStyle(kind: .secondary))
                    .fixedSize()
                    // 錄影中不能離開，避免使用者以為錄影被取消
                    .disabled(isRecording)

                    Spacer()

                    Label(style.title, systemImage: style.symbolName)
                        .font(.subheadline.weight(.heavy))
                        .foregroundStyle(BMovie.Palette.paper)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 36)
                        .background(style.accentColor, in: Capsule())
                        .overlay(Capsule().strokeBorder(.black, lineWidth: 2))

                    switchCameraButton
                }

                CameraStatusChip(isReady: isReady, isRecording: isRecording, remainingSeconds: remainingSeconds)

                Spacer()

                Text(isRecording ? "剩餘 \(remainingSeconds) 秒" : statusMessage)
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(BMovie.Palette.paper)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Color.black.opacity(0.6), in: Capsule())

                Button {
                    burstWord = isRecording ? "CUT!" : "ACTION!"
                    tapCount += 1
                    onToggleRecording()
                } label: {
                    VStack(spacing: 6) {
                        RecordGlyph(isRecording: isRecording, size: 82)
                            .padding(5)
                            .background(Circle().fill(BMovie.Palette.explosionYellow))
                            .overlay(Circle().strokeBorder(.black, lineWidth: 3))
                        Text(isRecording ? "CUT!" : "ROLL CAMERA!")
                            .font(BMovie.Typography.posterLatin(26))
                            .foregroundStyle(BMovie.Palette.explosionYellow)
                            .shadow(color: .black, radius: 0, x: 2, y: 2)
                            .modifier(SlantEffect(amount: -0.12))
                    }
                }
                .buttonStyle(PressableButtonStyle(pressedScale: 0.9))
                .disabled(!isReady)
                .opacity(isReady ? 1 : 0.45)
                .overlay(alignment: .topTrailing) {
                    ImpactBurst(trigger: tapCount, word: burstWord, size: 90)
                        .offset(x: 50, y: -24)
                }
                .accessibilityLabel(isRecording ? "停止錄影" : "開始錄影")
                // 進場時從底部那一格往上浮出來
                .offset(y: isRollButtonRaised ? 0 : 260)
                .opacity(isRollButtonRaised ? 1 : 0)
            }
            .padding(.horizontal, BMovie.Spacing.screenEdge)
            .padding(.top, BMovie.Spacing.s)
            .padding(.bottom, BMovie.Spacing.l)
        }
        .onAppear {
            withAnimation(.spring(response: 0.55, dampingFraction: 0.62).delay(0.1)) {
                isRollButtonRaised = true
            }
        }
    }

    /// 前／後鏡頭切換鈕；錄影中或相機未就緒時停用。
    private var switchCameraButton: some View {
        Button(action: onSwitchCamera) {
            VStack(spacing: 2) {
                Image(systemName: "arrow.triangle.2.circlepath.camera.fill")
                    .font(.system(size: 18, weight: .bold))
                Text(cameraPosition == .front ? "前鏡頭" : "後鏡頭")
                    .font(.caption2.weight(.heavy))
            }
            .foregroundStyle(BMovie.Palette.paper)
            .frame(width: 56, height: 56)
            .background(Color.black.opacity(0.6), in: Circle())
            .overlay(Circle().strokeBorder(BMovie.Palette.paper.opacity(0.8), lineWidth: 2))
        }
        .buttonStyle(PressableButtonStyle(pressedScale: 0.9))
        .disabled(isRecording || !isReady)
        .opacity(isRecording || !isReady ? 0.45 : 1)
        .accessibilityLabel("切換前後鏡頭")
        .accessibilityValue(cameraPosition == .front ? "目前為前鏡頭" : "目前為後鏡頭")
    }
}
