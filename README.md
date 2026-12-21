# Fire_bro — B-Movie Meme Lab 🔥🎬

**English** | [繁體中文](README.zh-TW.md)

> *NO BUDGET. NO LOGIC. JUST EXPLOSIONS.*

Fire_bro is an iOS app that turns your selfie videos into over-the-top B-movie memes. Record a clip, or pick one from your photo library. Choose a meme style and the app tracks your face and eyes, then adds effects, sound and a color grade on top. When it's done you can give your "masterpiece" a ridiculous title, print a retro movie poster for it, and save it to your own B-movie vault.

## Features

- **Record or import**: Shoot with the camera, pick a video from your Photos library, or try the bundled sample video.
- **Face and eye tracking**: Uses the Vision framework to follow your face and eyes across the video so effects stay attached to you.
- **8 meme styles**:

  | Style | Description |
  | --- | --- |
  | 浪漫戀愛 (Romantic Love) | Dreamy romance overlay with a sappy sax soundtrack |
  | womenchi | Eye-tracked tear effect with a matching sound |
  | huss huss huss | POV captions, screen shake and a phonk beat |
  | 我的眼睛有閃電 (Lightning Eyes) | Lightning shooting out of your eyes |
  | 爆炸版 (Explosion) | Dun-dun-dun countdown, a big KABOOM, then sunglasses drop in |
  | 尖下巴 (Pointy Chin) | Face-warp effect |
  | 大嘴巴 (Big Mouth) | Face-warp effect |
  | 尖鼻子 (Pointy Nose) | Face-warp effect |

- **Meme mixing studio**: A mixing-console-style screen for sound timing, fade-ins and other edit settings.
- **Video export**: Renders the effects and mixed audio into a new video file you can save or share.
- **Premiere studio**:
  - *TITLE-O-MATIC 3000*: generates absurd movie titles and taglines, or lets you type your own.
  - *Poster printing press*: renders a retro VHS-style movie poster from a frame of your video.
- **MY B-MOVIE VAULT**: A local collection of your saved memes and their posters.
- **Pink Legend**: The app's mascot, who comments on what you're doing.

## Project structure

| File | Purpose |
| --- | --- |
| `MyApp.swift` / `ContentView.swift` | App entry point, home screen, playback flow and meme style definitions |
| `CameraRecorder.swift` | Camera capture, photo library import and sample video |
| `EyeTrackingVideoPlayer.swift` / `FaceTrackTimeline.swift` | Video playback with Vision face and eye tracking |
| `RomanticLoveEffect.swift`, `HussHussHussEffect.swift`, `EyeStyleEffects.swift`, `ExplosionEffect.swift`, `FaceWarpEffect.swift` | Code for each meme effect |
| `StyleColorGrade.swift` | Color grading for each style |
| `VideoAudioExporter.swift` | Composites video, effects and audio for export |
| `PlaybackStudioComponents.swift` | Mixing studio UI components |
| `PremiereStudioView.swift`, `MovieTitleGenerator.swift`, `MoviePoster.swift` | Title generator and poster rendering |
| `BMovieVault.swift` / `VaultView.swift` | Local vault storage and the vault screen |
| `BMovieTheme.swift`, `HomeScreenComponents.swift`, `PinkLegend.swift` | B-movie visual theme, home screen components and mascot |
| `*.mp3`, `*.gif`, `*.mp4` | Sound effects, stickers and the sample video |

## Requirements

- macOS with a recent version of Xcode
- An iPhone running a recent version of iOS. Camera recording needs a real device; the simulator can only use imported or sample videos.

## Getting started

1. Clone the repository:
   ```bash
   git clone https://github.com/RoyNeedsMoney/Fire_bro.git
   ```
2. Open `Final.xcodeproj` in Xcode.
3. Under **Signing & Capabilities**, choose your own development team.
4. Pick your iPhone (or a simulator) and press **Run** (⌘R).
5. Allow camera, microphone and photo library access when asked.

## Notes

- This is a final project made for learning purposes.
- The sound effects and GIFs are meme assets that belong to their original creators. They are used here for non-commercial, educational purposes only.
