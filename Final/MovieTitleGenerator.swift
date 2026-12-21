//
//  MovieTitleGenerator.swift
//  Final
//
//  荒謬片名製造機的資料與隨機組合邏輯（純本機，不需要網路或 AI API）。
//
//  擴充方式：
//  1. 新增片名類型：在 MovieTitleGenre 加一個 case，並在 MovieTitleCatalog 補上 curated / taglines。
//  2. 新增句型：在 MovieTitleCatalog.formulas 加一筆 MovieTitleFormula，以 {slot} 引用詞庫。
//  3. 新增詞彙：在 MovieTitleCatalog.words 對應的 slot 陣列中追加即可。
//

import Foundation

// MARK: - 資料結構

/// 片名類型。rawValue 會被存檔，請勿改名既有的 case。
enum MovieTitleGenre: String, CaseIterable, Codable {
    case disaster
    case romance
    case tragedy
    case sciFi
    case office
    case food

    var label: String {
        switch self {
        case .disaster: "災難動作"
        case .romance: "純愛邪典"
        case .tragedy: "悲情大片"
        case .sciFi: "超能科幻"
        case .office: "社畜驚悚"
        case .food: "美食恐怖"
        }
    }
}

/// 一個產生出來的片名建議。
struct MovieTitleSuggestion: Equatable {
    let title: String
    let genre: MovieTitleGenre
    /// 海報上的宣傳標語
    let tagline: String
}

/// 片名句型：pattern 內以 {slot} 表示要從詞庫隨機抽詞的位置。
struct MovieTitleFormula {
    let genre: MovieTitleGenre
    let pattern: String
}

// MARK: - 片名資料庫

enum MovieTitleCatalog {
    /// 精選完整片名（直接使用）。
    static let curated: [MovieTitleGenre: [String]] = [
        .disaster: [
            "我的眼睛會噴火",
            "星期一：人類末日",
            "泡泡帝國的逆襲",
            "便利商店大逃殺",
            "颱風假之戰",
            "爆炸吧！補班日",
            "全面崩壞：機車停車格"
        ],
        .romance: [
            "這個男人太油了",
            "愛在鹹酥雞冷掉之前",
            "我的戀愛腦會發光",
            "前任四：已讀不回",
            "心動到心臟爆炸",
            "粉紅泡泡吞噬世界"
        ],
        .tragedy: [
            "眼淚淹沒了台北",
            "我們吃，我們哭",
            "最後一塊雞排",
            "雨一直下，我一直哭",
            "悲傷到 Wi-Fi 斷線"
        ],
        .sciFi: [
            "我的眼睛有雷射",
            "外星人只想喝珍奶",
            "超能社畜：雙眼放電",
            "星際阿嬤大進擊",
            "時空錯亂的早餐店"
        ],
        .office: [
            "老闆，我不幹了！",
            "會議室裡沒有人聽得見你",
            "報告明天要交",
            "加班到世界末日",
            "茶水間的怪物"
        ],
        .food: [
            "殭屍珍奶大爆發",
            "臭豆腐的復仇",
            "滷肉飯不會說謊",
            "吃到飽的詛咒"
        ]
    ]

    /// 隨機組合句型。
    static let formulas: [MovieTitleFormula] = [
        MovieTitleFormula(genre: .disaster, pattern: "{hero}{power}"),
        MovieTitleFormula(genre: .disaster, pattern: "{day}：{doom}"),
        MovieTitleFormula(genre: .disaster, pattern: "{enemy}的{strike}"),
        MovieTitleFormula(genre: .disaster, pattern: "{place}{strike}"),
        MovieTitleFormula(genre: .sciFi, pattern: "{hero}{power} {sequel}"),
        MovieTitleFormula(genre: .sciFi, pattern: "超能{hero}：{strike}"),
        MovieTitleFormula(genre: .romance, pattern: "愛在{place}{doom}時"),
        MovieTitleFormula(genre: .romance, pattern: "我在{place}愛上了{hero}"),
        MovieTitleFormula(genre: .romance, pattern: "{hero}太油了 {sequel}"),
        MovieTitleFormula(genre: .tragedy, pattern: "{day}，{hero}哭了"),
        MovieTitleFormula(genre: .tragedy, pattern: "{place}的最後一滴眼淚"),
        MovieTitleFormula(genre: .office, pattern: "老闆，{quit}！"),
        MovieTitleFormula(genre: .office, pattern: "{place}裡沒有人聽得見你尖叫"),
        MovieTitleFormula(genre: .food, pattern: "{food}的{strike}"),
        MovieTitleFormula(genre: .food, pattern: "{food}大爆發：{doom}")
    ]

    /// 詞庫（slot 名稱 → 候選詞）。
    static let words: [String: [String]] = [
        "hero": ["我的眼睛", "隔壁阿伯", "我的前任", "這個男人", "全公司", "一隻柴犬", "我阿嬤", "外送員", "班長", "房東", "健身教練"],
        "power": ["會噴火", "會放電", "會發光", "停不下來", "會讀心", "會飛", "一直在震動", "刀槍不入"],
        "enemy": ["泡泡帝國", "鹹酥雞軍團", "星期一", "珍奶外星人", "殭屍業務", "鬧鐘大魔王", "蟑螂王朝"],
        "strike": ["逆襲", "大反擊", "覺醒", "復仇", "大逃殺", "審判日", "最終決戰", "失控"],
        "day": ["星期一", "年終尾牙", "補班日", "期末考", "颱風夜", "發薪日前一天"],
        "doom": ["人類末日", "世界大爆炸", "地球最後一天", "全面崩壞", "心碎核爆"],
        "place": ["便利商店", "捷運末班車", "公司茶水間", "夜市", "頂樓加蓋", "健身房", "早餐店"],
        "sequel": ["2", "3：最終章", "4D", "II：再爆一次", "十八銅人版"],
        "quit": ["我不幹了", "我要放大假", "今天我要準時下班", "我要去當網紅"],
        "food": ["臭豆腐", "珍珠奶茶", "鹹酥雞", "滷肉飯", "大腸包小腸"]
    ]

    /// 各類型的海報宣傳標語。
    static let taglines: [MovieTitleGenre: [String]] = [
        .disaster: ["今年夏天，沒有人是安全的。", "預算只有 87 塊，爆炸卻有 87 次。", "他們說不可能。他們說得對。"],
        .romance: ["愛情，是最致命的武器。", "這不是戀愛，這是災難。", "心動指數已超出儀器範圍。"],
        .tragedy: ["請自備衛生紙與防水手機。", "哭到電影院淹水。", "根據一點都不真實的故事改編。"],
        .sciFi: ["請勿直視主角雙眼。", "科學無法解釋，所以我們不解釋。", "人類的極限，就是沒有極限。"],
        .office: ["下班？那是傳說。", "今晚，會議永遠不會結束。", "你的老闆不想讓你看這部片。"],
        .food: ["吃之前，請先看完這部片。", "熱量與恐懼，同樣致命。", "最後一口，永遠最可怕。"]
    ]

    /// 使用者自創片名時用的通用標語。
    static let genericTaglines = [
        "影評一致好評：「這到底是什麼？」",
        "沒有預算，沒有邏輯，只有爆炸。",
        "根據一點都不真實的故事改編。"
    ]
}

// MARK: - 產生器

/// 片名產生器：依迷因風格偏好的類型抽片名，並避免連續重複。
struct MovieTitleGenerator {
    /// 片名長度上限（海報標題排版的安全範圍）。
    static let maxTitleLength = 20

    /// 最近產生過的片名，用來避免重複。
    private var recentTitles: [String] = []
    private let recentLimit = 6

    /// 每種迷因風格偏好的片名類型。
    static func preferredGenres(for style: MemeStyle) -> [MovieTitleGenre] {
        switch style {
        case .romanticLove: [.romance]
        case .womenchi: [.tragedy, .food]
        case .hussHussHuss: [.disaster, .office]
        case .eyeLightning: [.sciFi, .disaster]
        case .explosion: [.disaster]
        case .pointyChin: [.sciFi, .office]
        case .bigMouth: [.food, .disaster]
        case .pointyNose: [.romance, .tragedy]
        }
    }

    /// 產生下一個片名：約 65% 機率選風格對應的類型，其餘從全部類型中隨機，保留驚喜。
    mutating func next(for style: MemeStyle) -> MovieTitleSuggestion {
        var rng = SystemRandomNumberGenerator()
        return next(for: style, using: &rng)
    }

    mutating func next<G: RandomNumberGenerator>(for style: MemeStyle, using rng: inout G) -> MovieTitleSuggestion {
        var candidate = makeSuggestion(for: style, using: &rng)
        // 最多重抽幾次以避開最近出現過的片名
        for _ in 0..<8 where recentTitles.contains(candidate.title) {
            candidate = makeSuggestion(for: style, using: &rng)
        }
        recentTitles.append(candidate.title)
        if recentTitles.count > recentLimit {
            recentTitles.removeFirst(recentTitles.count - recentLimit)
        }
        return candidate
    }

    /// 自創片名時搭配的通用標語。
    static func taglineForCustomTitle() -> String {
        MovieTitleCatalog.genericTaglines.randomElement() ?? "沒有預算，沒有邏輯，只有爆炸。"
    }

    private func makeSuggestion<G: RandomNumberGenerator>(for style: MemeStyle, using rng: inout G) -> MovieTitleSuggestion {
        let preferred = Self.preferredGenres(for: style)
        let genre: MovieTitleGenre
        if Double.random(in: 0..<1, using: &rng) < 0.65, let pick = preferred.randomElement(using: &rng) {
            genre = pick
        } else {
            genre = MovieTitleGenre.allCases.randomElement(using: &rng) ?? .disaster
        }

        // 精選片名與組合句型各半
        let title: String
        let formulas = MovieTitleCatalog.formulas.filter { $0.genre == genre }
        if Bool.random(using: &rng), let formula = formulas.randomElement(using: &rng) {
            title = Self.fill(formula.pattern, using: &rng)
        } else if let curated = MovieTitleCatalog.curated[genre]?.randomElement(using: &rng) {
            title = curated
        } else {
            title = "我的眼睛會噴火"
        }

        let tagline = MovieTitleCatalog.taglines[genre]?.randomElement(using: &rng)
            ?? Self.taglineForCustomTitle()
        return MovieTitleSuggestion(title: title, genre: genre, tagline: tagline)
    }

    /// 把句型中的 {slot} 換成詞庫中的隨機詞；找不到詞庫時保留原文字。
    static func fill<G: RandomNumberGenerator>(_ pattern: String, using rng: inout G) -> String {
        var result = ""
        var slot = ""
        var isReadingSlot = false
        for character in pattern {
            switch character {
            case "{":
                isReadingSlot = true
                slot = ""
            case "}" where isReadingSlot:
                isReadingSlot = false
                result += MovieTitleCatalog.words[slot]?.randomElement(using: &rng) ?? slot
            default:
                if isReadingSlot {
                    slot.append(character)
                } else {
                    result.append(character)
                }
            }
        }
        return result
    }

    /// 清理使用者輸入：去頭尾空白、移除換行、限制長度。
    static func sanitize(_ raw: String) -> String {
        let singleLine = raw
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return String(singleLine.prefix(maxTitleLength))
    }
}

// MARK: - 最後選擇的片名

/// 保存使用者最後確認的片名與標語（UserDefaults，App 重開仍保留）。
enum LastMovieTitleStore {
    static let titleKey = "bmovie.lastTitle"
    static let taglineKey = "bmovie.lastTagline"

    static var title: String? {
        let value = UserDefaults.standard.string(forKey: titleKey) ?? ""
        return value.isEmpty ? nil : value
    }

    static var tagline: String? {
        let value = UserDefaults.standard.string(forKey: taglineKey) ?? ""
        return value.isEmpty ? nil : value
    }

    static func save(title: String, tagline: String) {
        UserDefaults.standard.set(title, forKey: titleKey)
        UserDefaults.standard.set(tagline, forKey: taglineKey)
    }
}
