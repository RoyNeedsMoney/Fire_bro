<div align="center">

**English** · [繁體中文](README.zh-TW.md)

</div>

---

<div align="center">

<sub>SLIDE 01 / 08 · TITLE</sub>

<img src="docs/images/pink-legend.png" width="220" alt="Pink Legend mascot">

<sub>THE PINK LEGEND PRESENTS</sub>

# 🎬 幹片生成器 · B-MOVIE MEME LAB.

### 💥 Your video needs an explosion! 💥

**BAD MOVIES. GOOD MEMES. ABSOLUTE CHAOS.**

<sub>NO BUDGET. NO LOGIC. JUST EXPLOSIONS.</sub>

</div>

---

<div align="center">

<sub>SLIDE 02 / 08 · THE PITCH</sub>

## 🤔 The Problem

**Selfie videos are boring.**

<br>

## ⚡ The Solution

**Turn any 15-second clip into an over-the-top B-movie meme.**

Face tracking 👀 · Explosions 💥 · Sound effects 🔊 · Movie posters 🎞️

</div>

---

<div align="center">

<sub>SLIDE 03 / 08 · THE APP</sub>

## 📱 Meet the Home Screen

</div>

<table align="center">
<tr>
<td width="45%" align="center">
<img src="docs/images/home.png" width="300" alt="Home screen">
</td>
<td width="55%">

### 🎥 ROLL CAMERA!
Record up to **15 seconds**, or import a clip from Photos.

### 🔥 CHOOSE YOUR CHAOS!
Pick one of **8 meme styles**.

### 🗄️ MY B-MOVIE VAULT
Every masterpiece you save, in one place.

### 😎 Pink Legend
The mascot who comments on everything you do.

</td>
</tr>
</table>

---

<div align="center">

<sub>SLIDE 04 / 08 · HOW IT WORKS</sub>

## 🛠️ 4 Steps to a Masterpiece

| 1️⃣ | 2️⃣ | 3️⃣ | 4️⃣ |
| :---: | :---: | :---: | :---: |
| **🎥 RECORD** | **🔥 CHOOSE** | **🎛️ MIX** | **🎞️ PREMIERE** |
| Shoot or import a clip | Pick a meme style | Adjust sound timing and fades | Name it, print a poster, save it |

</div>

---

<div align="center">

<sub>SLIDE 05 / 08 · CHOOSE YOUR CHAOS</sub>

## 🔥 8 Meme Styles

| Style | What happens |
| :---: | :--- |
| 💕 **浪漫戀愛** Romantic Love | Dreamy pink romance with a sappy sax soundtrack |
| 😭 **womenchi** | Tears that follow your eyes |
| 🕺 **huss huss huss** | POV captions, screen shake and a phonk beat |
| ⚡ **我的眼睛有閃電** Lightning Eyes | Lightning shoots out of your eyes |
| 💥 **爆炸版** Explosion | Dun-dun-dun → KABOOM → sunglasses drop in 😎 |
| 🗡️ **尖下巴** Pointy Chin | Face warp |
| 👄 **大嘴巴** Big Mouth | Face warp |
| 🤥 **尖鼻子** Pointy Nose | Face warp |

</div>

---

<div align="center">

<sub>SLIDE 06 / 08 · PREMIERE STUDIO</sub>

## 🎞️ Every Bad Movie Needs a Worse Name

| 🎰 TITLE-O-MATIC 3000 | 🖨️ Poster Printing Press | 🗄️ MY B-MOVIE VAULT |
| :---: | :---: | :---: |
| Generates absurd titles and taglines, or type your own | Prints a retro VHS-style poster from a frame of your video | Keeps your memes and posters on your phone |

<br>

> *STARRING YOU · DIRECTED BY CHAOS · BUDGET $87 · RATED B*

</div>

---

<div align="center">

<sub>SLIDE 07 / 08 · UNDER THE HOOD</sub>

## ⚙️ Tech Stack

| Layer | Built with |
| :---: | :--- |
| 🖼️ UI | SwiftUI, with a hand-made B-movie poster theme |
| 📷 Capture | AVFoundation camera + PhotosUI import |
| 👀 Tracking | Vision face and eye detection, frame by frame |
| ✨ Effects | Core Animation overlays, face warp, color grading |
| 🎬 Export | AVFoundation video and audio composition |

<details>
<summary><b>📂 Project files</b></summary>
<br>

| File | Purpose |
| --- | --- |
| `ContentView.swift` | Home screen, playback flow, meme styles |
| `CameraRecorder.swift` | Camera, Photos import, sample video |
| `EyeTrackingVideoPlayer.swift` · `FaceTrackTimeline.swift` | Playback with face and eye tracking |
| `*Effect.swift` · `EyeStyleEffects.swift` | The meme effects |
| `StyleColorGrade.swift` | Color grading for each style |
| `VideoAudioExporter.swift` | Video and audio export |
| `PlaybackStudioComponents.swift` | Mixing studio UI |
| `PremiereStudioView.swift` · `MovieTitleGenerator.swift` · `MoviePoster.swift` | Titles and posters |
| `BMovieVault.swift` · `VaultView.swift` | The vault |
| `BMovieTheme.swift` · `HomeScreenComponents.swift` · `PinkLegend.swift` | Theme, home screen, mascot |

</details>

</div>

---

<div align="center">

<sub>SLIDE 08 / 08 · ROLL CAMERA!</sub>

## 🎬 Try It Yourself

</div>

```bash
git clone https://github.com/RoyNeedsMoney/Fire_bro.git
```

1. Open **`Final.xcodeproj`** in Xcode
2. Choose your team under **Signing & Capabilities**
3. Pick an iPhone and press **Run** (⌘R)
4. Allow camera, microphone and photo access

<div align="center">

<sub>📱 Camera recording needs a real iPhone. The simulator can use imported or sample videos.</sub>

<br><br>

### 🙏 THANKS FOR WATCHING

<sub>A final project made for learning. Sound effects and GIFs belong to their original creators and are used for non-commercial educational purposes only.</sub>

</div>
