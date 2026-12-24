# TachiAnime for iOS (SwiftUI + AVPlayer + JavaScriptCore)

A native iOS 16+ SwiftUI anime reader & player inspired by Tachimanga, featuring a native `JavaScriptCore` extension host for language-separated JS extension repositories (`repo.json` & Mangayomi JS `anime_index.json`), `AVPlayer` HLS/MP4 playback, and `WKWebView` cookie verification.

## How to Build the `.ipa` Without a Mac (GitHub Actions)

1. Push this folder (`tachianime-ios`) to a new GitHub repository (public or private).
2. Open the **Actions** tab on GitHub — the **Build iOS Unsigned IPA** workflow runs automatically on `macos-15` (or click **Run workflow** manually).
3. When the job finishes (~2 minutes), download the **`TachiAnime-iOS-IPA`** artifact containing `TachiAnime-unsigned.ipa`.
4. Sideload `TachiAnime-unsigned.ipa` onto your iPhone/iPad using **AltStore**, **SideStore**, **Sideloadly**, or **TrollStore**.

## Building Locally on macOS (Optional)

```bash
brew install xcodegen
xcodegen generate
open TachiAnime.xcodeproj
```

Select your iPhone or an iOS Simulator in Xcode and press **⌘R**.

## Supported Extension Repositories on iOS

- **TachiAnime JSON + JS repos** (`{ "extensions": [...] }`)
- **Mangayomi JS repos** (`anime_index.json` entries with `sourceCodeLanguage: 1` / `.js` scripts using `MProvider`, `Client`, `Document`, `SharedPreferences`, `unpackJs`)
