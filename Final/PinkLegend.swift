//
//  PinkLegend.swift
//  Final
//
//  品牌角色「THE PINK LEGEND」：粉紅夾克大肌肉男。
//
//  替換正式素材：
//  把角色圖片（建議透明背景 PNG、半身像、正方形或略直的比例）拖進
//  Assets.xcassets › PinkLegend 的 1x/2x/3x 欄位即可，全 App 會自動改用正式圖片；
//  沒有素材時才使用下方以 SwiftUI 繪製的佔位插畫。
//

import SwiftUI
import UIKit

// MARK: - 角色文案

/// 角色出場情境與台詞。每個情境的第一句是主要台詞，其餘為隨機變化。
enum PinkLegendQuip {
    case emptyVault
    case exportDone
    case titleMaker
    case noFootage
    case poster

    var lines: [String] {
        switch self {
        case .emptyVault:
            ["蛤？你的片庫竟然一部電影都沒有？", "空到我都可以在這裡練腿了。"]
        case .exportDone:
            ["GOOD JOB！這簡直是年度爛片！", "這部片，影評人看了會連夜搬家。"]
        case .titleMaker:
            ["這種劇情，連我都不敢演。", "好片名！票房一定慘到破紀錄。"]
        case .noFootage:
            ["沒有素材？快去拍一段！", "鏡頭在等你，我的二頭肌也在等你。"]
        case .poster:
            ["這張海報，我要貼在健身房。", "印刷廠老闆看完直接退休。"]
        }
    }

    var primaryLine: String { lines.first ?? "" }

    func randomLine() -> String { lines.randomElement() ?? primaryLine }
}

// MARK: - 角色圖片

/// 角色本體：有正式素材就用素材，沒有就畫佔位插畫。
struct PinkLegendMascot: View {
    /// Assets 中的圖片名稱
    static let assetName = "PinkLegend"

    /// 正式素材是否已放入 Assets
    static var hasArtwork: Bool { UIImage(named: assetName) != nil }

    var body: some View {
        Group {
            if let artwork = UIImage(named: Self.assetName) {
                Image(uiImage: artwork)
                    .resizable()
                    .scaledToFit()
            } else {
                PinkLegendPlaceholderArt()
                    .aspectRatio(100.0 / 110.0, contentMode: .fit)
            }
        }
        .accessibilityLabel("THE PINK LEGEND，穿粉紅夾克、雙手交叉的肌肉男")
    }
}

/// 內建角色插畫（原創）：80 年代動作片英雄——敞開的洋紅運動夾克、雙手交叉纏藍色繃帶、
/// 粉紅框藍鏡片墨鏡、後梳棕髮與自信壞笑，背後一塊藍色方形色塊。
/// 以 100×110 的座標繪製後等比縮放；純 Canvas 繪製，ImageRenderer（海報）也能正確輸出。
private struct PinkLegendPlaceholderArt: View {
    private let jacket = Color(hex: 0xD94FB0)
    private let jacketShade = Color(hex: 0xA8338C)
    private let shoulderYellow = Color(hex: 0xF4C72E)
    private let skin = Color(hex: 0xF6CFA0)
    private let skinShade = Color(hex: 0xE4A877)
    private let hair = Color(hex: 0x6B3A1E)
    private let wrapBlue = Color(hex: 0x5BC6E6)
    private let panelBlue = Color(hex: 0x56C1E0)
    private let panelShade = Color(hex: 0x2F8EC2)
    private let frameBlue = Color(hex: 0x2B4FD0)

    var body: some View {
        Canvas { context, size in
            let scale = min(size.width / 100, size.height / 110)
            context.translateBy(x: (size.width - 100 * scale) / 2, y: (size.height - 110 * scale) / 2)
            context.scaleBy(x: scale, y: scale)

            let ink = GraphicsContext.Shading.color(.black)
            let line: CGFloat = 1.8

            func draw(_ path: Path, _ color: Color) {
                context.fill(path, with: .color(color))
                context.stroke(path, with: ink, style: StrokeStyle(lineWidth: line, lineJoin: .round))
            }
            func stroke(_ path: Path, _ color: Color = .black, width: CGFloat = 1.2) {
                context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
            }
            func poly(_ points: [CGPoint]) -> Path {
                var path = Path()
                path.addLines(points)
                path.closeSubpath()
                return path
            }
            func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
            /// 繞中心旋轉的圓角矩形（前臂）
            func forearm(center: CGPoint, width: CGFloat, height: CGFloat, degrees: Double) -> CGAffineTransform {
                CGAffineTransform(translationX: center.x, y: center.y)
                    .rotated(by: CGFloat(degrees * .pi / 180))
                    .translatedBy(x: -width / 2, y: -height / 2)
            }

            // 背後的藍色方形色塊（錯版陰影＋主色塊）
            context.fill(Path(CGRect(x: 15, y: 46, width: 66, height: 64)), with: .color(panelShade))
            draw(Path(CGRect(x: 19, y: 42, width: 66, height: 68)), panelBlue)

            // 脖子
            draw(Path(roundedRect: CGRect(x: 42, y: 38, width: 16, height: 18), cornerRadius: 3), skin)

            // 裸露的胸腹
            draw(poly([p(38, 52), p(62, 52), p(66, 110), p(34, 110)]), skin)
            var chest = Path()
            chest.move(to: p(41, 64)); chest.addQuadCurve(to: p(50, 66), control: p(45, 68))
            chest.move(to: p(59, 64)); chest.addQuadCurve(to: p(50, 66), control: p(55, 68))
            chest.move(to: p(50, 57)); chest.addLine(to: p(50, 63))
            chest.move(to: p(50, 96)); chest.addLine(to: p(50, 104))
            chest.move(to: p(43, 98)); chest.addQuadCurve(to: p(46, 103), control: p(43, 101))
            chest.move(to: p(57, 98)); chest.addQuadCurve(to: p(54, 103), control: p(57, 101))
            stroke(chest)

            // 褲頭：粉紅腰帶＋銀色皮帶扣
            draw(Path(CGRect(x: 34, y: 104, width: 32, height: 6)), Color(hex: 0xE84FA8))
            draw(Path(CGRect(x: 41, y: 104, width: 18, height: 6)),
                 Color(hex: 0xBFBFBF))

            // 夾克左右身片（敞開）
            let leftPanel = poly([p(24, 50), p(40, 47), p(42, 56), p(37, 110), p(14, 110), p(16, 70)])
            let rightPanel = poly([p(76, 50), p(60, 47), p(58, 56), p(63, 110), p(86, 110), p(84, 70)])
            draw(leftPanel, jacket)
            draw(rightPanel, jacket)
            // 白色滾邊（拉鍊邊）
            var piping = Path()
            piping.move(to: p(41, 50)); piping.addLine(to: p(39.5, 58)); piping.addLine(to: p(35.5, 108))
            piping.move(to: p(59, 50)); piping.addLine(to: p(60.5, 58)); piping.addLine(to: p(64.5, 108))
            stroke(piping, .white, width: 1.6)
            // 立領
            draw(poly([p(39, 47), p(44, 40), p(46, 52), p(42, 56)]), jacketShade)
            draw(poly([p(61, 47), p(56, 40), p(54, 52), p(58, 56)]), jacketShade)
            // 黃色肩章
            draw(poly([p(25, 50), p(37, 47.5), p(36, 52), p(23, 55)]), shoulderYellow)
            draw(poly([p(75, 50), p(63, 47.5), p(64, 52), p(77, 55)]), shoulderYellow)

            // 粗壯的上臂（袖子）
            let leftSleeve = poly([p(23, 52), p(10, 60), p(5, 76), p(8, 90), p(16, 96), p(28, 92), p(26, 72)])
            let rightSleeve = poly([p(77, 52), p(90, 60), p(95, 76), p(92, 90), p(84, 96), p(72, 92), p(74, 72)])
            draw(leftSleeve, jacket)
            draw(rightSleeve, jacket)
            // 袖子亮面與皺褶
            var shine = Path()
            shine.move(to: p(11, 66)); shine.addLine(to: p(9, 74))
            shine.move(to: p(89, 66)); shine.addLine(to: p(91, 74))
            stroke(shine, .white, width: 2)
            var folds = Path()
            folds.move(to: p(14, 82)); folds.addLine(to: p(20, 80))
            folds.move(to: p(86, 82)); folds.addLine(to: p(80, 80))
            stroke(folds, jacketShade, width: 1.2)

            // 雙手交叉：後方前臂（由右往左下）
            let backTransform = forearm(center: p(51, 90), width: 66, height: 15, degrees: 7)
            draw(Path(roundedRect: CGRect(x: 0, y: 0, width: 66, height: 15), cornerRadius: 7.5).applying(backTransform), skin)
            draw(Path(roundedRect: CGRect(x: 14, y: 0, width: 30, height: 15), cornerRadius: 2).applying(backTransform), wrapBlue)
            var backWrapLines = Path()
            for x in stride(from: CGFloat(20), through: 40, by: 5) {
                backWrapLines.move(to: p(x, 0)); backWrapLines.addLine(to: p(x - 3, 15))
            }
            stroke(backWrapLines.applying(backTransform), width: 0.8)

            // 前方前臂（由左往右下），壓在最上層
            let frontTransform = forearm(center: p(50, 78), width: 68, height: 16, degrees: -6)
            draw(Path(roundedRect: CGRect(x: 0, y: 0, width: 68, height: 16), cornerRadius: 8).applying(frontTransform), skin)
            draw(Path(roundedRect: CGRect(x: 18, y: 0, width: 34, height: 16), cornerRadius: 2).applying(frontTransform), wrapBlue)
            var frontWrapLines = Path()
            for x in stride(from: CGFloat(24), through: 48, by: 5) {
                frontWrapLines.move(to: p(x, 0)); frontWrapLines.addLine(to: p(x - 3, 16))
            }
            stroke(frontWrapLines.applying(frontTransform), width: 0.8)
            // 前臂肌肉線條（靠近手肘的隆起）
            var forearmShade = Path()
            forearmShade.move(to: p(55, 4)); forearmShade.addQuadCurve(to: p(64, 5), control: p(60, 2.5))
            stroke(forearmShade.applying(frontTransform), skinShade, width: 1.2)

            // 袖口（蓋住手肘兩端）
            draw(Path(roundedRect: CGRect(x: 6, y: 74, width: 14, height: 18), cornerRadius: 4), jacket)
            draw(Path(roundedRect: CGRect(x: 80, y: 81, width: 14, height: 18), cornerRadius: 4), jacket)

            // 耳朵
            draw(Path(ellipseIn: CGRect(x: 34, y: 23, width: 5, height: 9)), skin)
            draw(Path(ellipseIn: CGRect(x: 61, y: 23, width: 5, height: 9)), skin)

            // 臉（方下巴）
            var face = Path()
            face.move(to: p(37, 14))
            face.addLine(to: p(63, 14))
            face.addLine(to: p(63, 34))
            face.addQuadCurve(to: p(55, 45), control: p(62, 42))
            face.addLine(to: p(45, 45))
            face.addQuadCurve(to: p(37, 34), control: p(38, 42))
            face.closeSubpath()
            draw(face, skin)
            // 顴骨與下巴陰影
            var cheeks = Path()
            cheeks.move(to: p(39, 35)); cheeks.addLine(to: p(41, 39))
            cheeks.move(to: p(61, 35)); cheeks.addLine(to: p(59, 39))
            cheeks.move(to: p(48, 43.5)); cheeks.addLine(to: p(52, 43.5))
            stroke(cheeks, width: 0.9)

            // 後梳棕髮（右側往後掃）
            var hairPath = Path()
            hairPath.move(to: p(35.5, 25))
            hairPath.addQuadCurve(to: p(37, 7), control: p(32, 14))
            hairPath.addQuadCurve(to: p(54, 1), control: p(43, 0))
            hairPath.addQuadCurve(to: p(67, 12), control: p(66, 2))
            hairPath.addLine(to: p(64.5, 25))
            hairPath.addQuadCurve(to: p(61, 15), control: p(64, 17))
            hairPath.addQuadCurve(to: p(43, 14), control: p(52, 10))
            hairPath.addQuadCurve(to: p(35.5, 25), control: p(38, 16))
            hairPath.closeSubpath()
            draw(hairPath, hair)
            var hairLines = Path()
            hairLines.move(to: p(42, 9)); hairLines.addQuadCurve(to: p(60, 6), control: p(51, 4))
            hairLines.move(to: p(47, 11)); hairLines.addQuadCurve(to: p(63, 11), control: p(56, 7))
            hairLines.move(to: p(62, 15)); hairLines.addLine(to: p(64, 20))
            stroke(hairLines, Color(hex: 0x3A1E0E), width: 0.9)

            // 粉紅框貓眼墨鏡（藍色鏡片）
            let leftLens = poly([p(36, 23), p(49, 24.5), p(48, 30), p(43, 32), p(38, 30)])
            let rightLens = poly([p(64, 23), p(51, 24.5), p(52, 30), p(57, 32), p(62, 30)])
            let lensFill = GraphicsContext.Shading.linearGradient(
                Gradient(colors: [frameBlue, Color(hex: 0x7FD8FF)]),
                startPoint: p(50, 23), endPoint: p(50, 32)
            )
            for lens in [leftLens, rightLens] {
                context.fill(lens, with: lensFill)
                context.stroke(lens, with: .color(Color(hex: 0xE83D9C)), lineWidth: 2.2)
                context.stroke(lens, with: ink, lineWidth: 0.6)
            }
            var bridge = Path()
            bridge.move(to: p(48.5, 25.5)); bridge.addLine(to: p(51.5, 25.5))
            stroke(bridge, Color(hex: 0xE83D9C), width: 2)
            var glint = Path()
            glint.move(to: p(40, 29)); glint.addLine(to: p(43, 25.5))
            glint.move(to: p(54, 29)); glint.addLine(to: p(57, 25.5))
            stroke(glint, .white.opacity(0.85), width: 1)

            // 鼻子與自信壞笑（右嘴角上揚）
            var nose = Path()
            nose.move(to: p(50, 31)); nose.addLine(to: p(49, 35.5)); nose.addLine(to: p(51.5, 36))
            stroke(nose, width: 1)
            var smirk = Path()
            smirk.move(to: p(44, 39.5))
            smirk.addQuadCurve(to: p(57, 37), control: p(51, 41.5))
            stroke(smirk, width: 1.6)
            var smirkDimple = Path()
            smirkDimple.move(to: p(57, 37)); smirkDimple.addLine(to: p(58.5, 36))
            stroke(smirkDimple, width: 1)
        }
        .accessibilityHidden(true)
    }
}

// MARK: - 角色＋對話框

/// 角色搭配漫畫對話框。台詞在出場時抽一次，之後不會因為畫面重繪而跳動。
struct PinkLegendSays: View {
    let quip: PinkLegendQuip
    var mascotSize: CGFloat = 72
    /// true：每次出場隨機一句；false：固定主要台詞
    var randomizes = true

    @State private var line: String?

    var body: some View {
        HStack(alignment: .bottom, spacing: 4) {
            ZStack {
                StarburstShape(spikes: 12, innerRatio: 0.7)
                    .fill(BMovie.Palette.lavaOrange.opacity(0.85))
                    .overlay(StarburstShape(spikes: 12, innerRatio: 0.7).stroke(.black, lineWidth: 2))
                    .scaleEffect(0.95)
                PinkLegendMascot()
                    .padding(mascotSize * 0.06)
            }
            .frame(width: mascotSize, height: mascotSize)
            .accessibilityHidden(true)

            SpeechBubble(text: line ?? quip.primaryLine)
                .padding(.bottom, mascotSize * 0.25)
        }
        .onAppear {
            if line == nil {
                line = randomizes ? quip.randomLine() : quip.primaryLine
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("THE PINK LEGEND 說：\(line ?? quip.primaryLine)")
    }
}

/// 漫畫對話框：白底粗黑框，左下角尖角指向角色。
private struct SpeechBubble: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.subheadline.weight(.heavy))
            .foregroundStyle(BMovie.Palette.coal)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(BubbleShape().fill(BMovie.Palette.paper))
            .overlay(BubbleShape().stroke(.black, lineWidth: 2.5))
            .background(BubbleShape().fill(.black).offset(x: 3, y: 3))
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct BubbleShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path(roundedRect: rect, cornerRadius: 10)
        // 左下尖角
        path.move(to: CGPoint(x: rect.minX + 4, y: rect.maxY - 18))
        path.addLine(to: CGPoint(x: rect.minX - 12, y: rect.maxY + 2))
        path.addLine(to: CGPoint(x: rect.minX + 18, y: rect.maxY - 1))
        return path
    }
}

// MARK: - 首頁品牌橫幅

/// 首頁主視覺上方的品牌橫幅：角色＋品牌標語＋「沒有素材」台詞。
struct PinkLegendBanner: View {
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: BMovie.Radius.card, style: .continuous)
        HStack(alignment: .center, spacing: BMovie.Spacing.m) {
            ZStack {
                ComicExplosion(spikes: 14)
                    .scaleEffect(1.1)
                PinkLegendMascot()
                    .padding(6)
            }
            .frame(width: 92, height: 92)

            VStack(alignment: .leading, spacing: 4) {
                Text("THE PINK LEGEND PRESENTS")
                    .font(.caption2.weight(.black).width(.expanded))
                    .foregroundStyle(BMovie.Palette.romancePink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text("BAD MOVIES. GOOD MEMES.\nABSOLUTE CHAOS.")
                    .font(BMovie.Typography.posterLatin(22))
                    .foregroundStyle(BMovie.Palette.explosionYellow)
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                    .modifier(SlantEffect(amount: -0.12))
                Text("「\(PinkLegendQuip.noFootage.primaryLine)」")
                    .font(.caption.weight(.heavy))
                    .foregroundStyle(BMovie.Palette.paper)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
            }
            Spacer(minLength: 0)
        }
        .padding(.trailing, BMovie.Spacing.m)
        .padding(.vertical, BMovie.Spacing.s)
        .padding(.leading, BMovie.Spacing.xs)
        .background {
            ZStack {
                BMovie.Palette.card
                SpeedLines(color: BMovie.Palette.explosionYellow.opacity(0.07), center: UnitPoint(x: 0.1, y: 0.5), count: 30, innerRadius: 0.4)
                HalftoneField(color: BMovie.Palette.cultPurple.opacity(0.4), spacing: 8, maxDotRadius: 2, focus: .bottomTrailing, reach: 0.5)
            }
        }
        .clipShape(shape)
        .overlay(shape.strokeBorder(.black, lineWidth: 2.5))
        .background(shape.fill(BMovie.Palette.cultPurple).offset(x: 4, y: 4))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("THE PINK LEGEND 呈獻。BAD MOVIES. GOOD MEMES. ABSOLUTE CHAOS. \(PinkLegendQuip.noFootage.primaryLine)")
    }
}

#Preview("Pink Legend") {
    VStack(spacing: 24) {
        PinkLegendBanner()
        PinkLegendSays(quip: .titleMaker)
        PinkLegendMascot().frame(width: 200)
    }
    .padding()
    .background(BMovie.Palette.coal)
}
