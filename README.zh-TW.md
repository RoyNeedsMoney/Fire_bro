<div align="center">

[English](README.md) · **繁體中文**

</div>

---

<div align="center">

<sub>SLIDE 01 / 08 · 封面</sub>

<img src="docs/images/pink-legend.png" width="220" alt="Pink Legend 吉祥物">

<sub>THE PINK LEGEND PRESENTS</sub>

# 🎬 幹片生成器 · B-MOVIE MEME LAB.

### 💥 你的影片，需要一場爆炸！💥

**BAD MOVIES. GOOD MEMES. ABSOLUTE CHAOS.**

<sub>NO BUDGET. NO LOGIC. JUST EXPLOSIONS.</sub>

</div>

---

<div align="center">

<sub>SLIDE 02 / 08 · 動機</sub>

## 🤔 問題

**自拍影片太無聊了。**

<br>

## ⚡ 解法

**把任何 15 秒影片，變成浮誇荒謬的 B 級電影迷因。**

臉部追蹤 👀 · 爆炸 💥 · 音效 🔊 · 電影海報 🎞️

</div>

---

<div align="center">

<sub>SLIDE 03 / 08 · App 介紹</sub>

## 📱 首頁一覽

</div>

<table align="center">
<tr>
<td width="45%" align="center">
<img src="docs/images/home.png" width="300" alt="App 首頁">
</td>
<td width="55%">

### 🎥 ROLL CAMERA!
錄影最多 **15 秒**，或從相簿匯入影片。

### 🔥 CHOOSE YOUR CHAOS!
選一種失控方式，共 **8 種迷因風格**。

### 🗄️ MY B-MOVIE VAULT
我的 B 級片庫，收藏你的每一部大作。

### 😎 Pink Legend
吉祥物，會對你的每個操作碎念吐槽。

</td>
</tr>
</table>

---

<div align="center">

<sub>SLIDE 04 / 08 · 使用流程</sub>

## 🛠️ 四步完成一部爛片

| 1️⃣ | 2️⃣ | 3️⃣ | 4️⃣ |
| :---: | :---: | :---: | :---: |
| **🎥 錄影** | **🔥 選風格** | **🎛️ 混音** | **🎞️ 首映** |
| 拍攝或匯入影片 | 挑一種迷因風格 | 調整音效時間與淡入 | 取片名、印海報、收進片庫 |

</div>

---

<div align="center">

<sub>SLIDE 05 / 08 · CHOOSE YOUR CHAOS</sub>

## 🔥 8 種迷因風格

| 風格 | 效果 |
| :---: | :--- |
| 💕 **浪漫戀愛** | 夢幻粉紅戀愛濾鏡，配上深情薩克斯風 |
| 😭 **womenchi** | 跟著眼睛流下的眼淚 |
| 🕺 **huss huss huss** | POV 字幕、畫面晃動與 phonk 節奏 |
| ⚡ **我的眼睛有閃電** | 雙眼噴出閃電 |
| 💥 **爆炸版** | dun-dun-dun → KABOOM → 墨鏡從天而降 😎 |
| 🗡️ **尖下巴** | 臉部變形 |
| 👄 **大嘴巴** | 臉部變形 |
| 🤥 **尖鼻子** | 臉部變形 |

</div>

---

<div align="center">

<sub>SLIDE 06 / 08 · 首映工作室</sub>

## 🎞️ 每部爛片都需要一個更爛的名字

| 🎰 TITLE-O-MATIC 3000 | 🖨️ 海報印刷廠 | 🗄️ 我的 B 級片庫 |
| :---: | :---: | :---: |
| 自動產生荒謬片名與標語，也能自己取 | 擷取影片畫面，印成復古 VHS 電影海報 | 迷因影片與海報都存在手機裡 |

<br>

> *STARRING YOU · DIRECTED BY CHAOS · BUDGET $87 · RATED B*

</div>

---

<div align="center">

<sub>SLIDE 07 / 08 · 技術架構</sub>

## ⚙️ 使用技術

| 層級 | 技術 |
| :---: | :--- |
| 🖼️ 介面 | SwiftUI，自製 B 級電影海報風格主題 |
| 📷 錄影 | AVFoundation 相機 + PhotosUI 相簿匯入 |
| 👀 追蹤 | Vision 逐格偵測臉部與眼睛 |
| ✨ 特效 | Core Animation 疊加、臉部變形、調色 |
| 🎬 匯出 | AVFoundation 影音合成 |

<details>
<summary><b>📂 專案檔案</b></summary>
<br>

| 檔案 | 用途 |
| --- | --- |
| `ContentView.swift` | 首頁、播放流程、迷因風格 |
| `CameraRecorder.swift` | 相機、相簿匯入、範例影片 |
| `EyeTrackingVideoPlayer.swift` · `FaceTrackTimeline.swift` | 播放與臉部、眼睛追蹤 |
| `*Effect.swift` · `EyeStyleEffects.swift` | 各種迷因特效 |
| `StyleColorGrade.swift` | 各風格調色 |
| `VideoAudioExporter.swift` | 影音匯出 |
| `PlaybackStudioComponents.swift` | 混音工作室介面 |
| `PremiereStudioView.swift` · `MovieTitleGenerator.swift` · `MoviePoster.swift` | 片名與海報 |
| `BMovieVault.swift` · `VaultView.swift` | 片庫 |
| `BMovieTheme.swift` · `HomeScreenComponents.swift` · `PinkLegend.swift` | 主題、首頁、吉祥物 |

</details>

</div>

---

<div align="center">

<sub>SLIDE 08 / 08 · ROLL CAMERA!</sub>

## 🎬 自己試試看

</div>

```bash
git clone https://github.com/RoyNeedsMoney/Fire_bro.git
```

1. 用 Xcode 開啟 **`Final.xcodeproj`**
2. 在 **Signing & Capabilities** 選擇你的開發者團隊
3. 選擇 iPhone，按下 **Run**（⌘R）
4. 允許使用相機、麥克風與照片

<div align="center">

<sub>📱 相機錄影需要實機，模擬器可使用匯入或範例影片。</sub>

<br><br>

### 🙏 THANKS FOR WATCHING

<sub>本專案為學習用途的期末專題。音效與 GIF 素材版權屬於原作者，僅供非商業的教育用途。</sub>

</div>
