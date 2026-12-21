# Fire_bro — B 級片迷因實驗室 🔥🎬

[English](README.md) | **繁體中文**

> *NO BUDGET. NO LOGIC. JUST EXPLOSIONS.*

Fire_bro 是一款 iOS App，能把你的自拍影片變成浮誇又荒謬的 B 級電影迷因。錄一段影片或從相簿挑一段，選一種迷因風格，App 會追蹤你的臉部與眼睛，自動疊上特效、音效與調色。完成後還能幫這部「大作」取個荒謬片名、印成復古電影海報，收進你專屬的 B 級片庫。

## 功能特色

- **錄影或匯入**：直接用相機拍攝、從「照片」相簿選取影片，或使用內建範例影片。
- **臉部與眼睛追蹤**：使用 Vision 框架逐格追蹤臉部與眼睛，讓特效牢牢跟著你。
- **8 種迷因風格**：

  | 風格 | 說明 |
  | --- | --- |
  | 浪漫戀愛 | 夢幻粉紅戀愛濾鏡，搭配深情薩克斯風 |
  | womenchi | 跟著眼睛位置的流淚特效與專屬音效 |
  | huss huss huss | POV 字幕、畫面晃動與 phonk 節奏 |
  | 我的眼睛有閃電 | 雙眼噴出閃電 |
  | 爆炸版 | dun-dun-dun 倒數、KABOOM 大爆炸，墨鏡從天而降 |
  | 尖下巴 | 臉部變形特效 |
  | 大嘴巴 | 臉部變形特效 |
  | 尖鼻子 | 臉部變形特效 |

- **迷因混音工作室**：混音台風格的介面，可調整音效開始時間、淡入時間等剪接參數。
- **影片匯出**：將特效與混音後的音軌合成為新影片，可儲存或分享。
- **首映工作室**：
  - *TITLE-O-MATIC 3000*：自動產生荒謬片名與標語，也可以自己取片名。
  - *海報印刷廠*：擷取影片畫面，印成復古 VHS 風格電影海報。
- **MY B-MOVIE VAULT 我的 B 級片庫**：在本機收藏你的迷因影片與海報。
- **Pink Legend**：App 的吉祥物，會在旁邊對你的操作碎念吐槽。

## 專案結構

| 檔案 | 用途 |
| --- | --- |
| `MyApp.swift` / `ContentView.swift` | App 進入點、首頁、播放流程與迷因風格定義 |
| `CameraRecorder.swift` | 相機錄影、相簿匯入與範例影片 |
| `EyeTrackingVideoPlayer.swift` / `FaceTrackTimeline.swift` | 影片播放與 Vision 臉部、眼睛追蹤 |
| `RomanticLoveEffect.swift`、`HussHussHussEffect.swift`、`EyeStyleEffects.swift`、`ExplosionEffect.swift`、`FaceWarpEffect.swift` | 各種迷因特效的程式碼 |
| `StyleColorGrade.swift` | 各風格的調色 |
| `VideoAudioExporter.swift` | 合成影片、特效與音軌並匯出 |
| `PlaybackStudioComponents.swift` | 混音工作室介面元件 |
| `PremiereStudioView.swift`、`MovieTitleGenerator.swift`、`MoviePoster.swift` | 片名產生器與海報繪製 |
| `BMovieVault.swift` / `VaultView.swift` | 本機片庫儲存與片庫頁面 |
| `BMovieTheme.swift`、`HomeScreenComponents.swift`、`PinkLegend.swift` | B 級片視覺主題、首頁元件與吉祥物 |
| `*.mp3`、`*.gif`、`*.mp4` | 音效、貼圖與範例影片 |

## 系統需求

- 安裝較新版 Xcode 的 Mac
- 執行較新版 iOS 的 iPhone。相機錄影需要實機，模擬器只能使用匯入或範例影片。

## 開始使用

1. 複製專案：
   ```bash
   git clone https://github.com/RoyNeedsMoney/Fire_bro.git
   ```
2. 用 Xcode 開啟 `Final.xcodeproj`。
3. 在 **Signing & Capabilities** 中選擇你自己的開發者團隊。
4. 選擇你的 iPhone（或模擬器），按下 **Run**（⌘R）。
5. App 詢問時，允許使用相機、麥克風與照片圖庫。

## 備註

- 本專案為學習用途的期末專題。
- 音效與 GIF 等迷因素材的版權屬於原作者，此處僅供非商業的教育用途。
