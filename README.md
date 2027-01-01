# Klipski

A clipboard manager for Windows and macOS, with a native client for each system:
C# and WPF on Windows, Swift and AppKit on the Mac. It keeps a history of copied
text and images, holds reusable snippets in folders, and pastes the selected item
automatically. It lives in the tray on Windows and in the menu bar on the Mac,
where it started as a replacement for Clipy.

Downloads and installation guide: https://klipski.martin-trajkovski.it

Both clients have the same menu, settings and features:

- Separate history limits for text and images (50 and 10 by default), with pages and
  a search field that looks through the whole history
- Removal of a single history item with `Delete` on Windows, `Cmd+Delete` on the Mac
- Image preview with `Space` and a preview of the highlighted snippet
- Snippet folders, holding text or images, shown directly in the menu, each with its own optional shortcut
- A configurable global hotkey: `Ctrl+Shift+V` on Windows, `Cmd+Shift+V` on the Mac
- Auto-paste, and the menu opened at the text caret (an option on the Mac)
- Backup to a JSON file that can be restored on the other system, and import of
  snippet folders from a Clipy XML export
- Automatic updates, with a "What's new" window that also lists the versions you skipped, and launch at login

## Stack

| Path | What | Built with |
| --- | --- | --- |
| `windows/` | Windows 10 and 11 client, 64-bit | C#, .NET 8, WPF |
| `Sources/Klipski/` | macOS 14 or later client | Swift 6, AppKit, a single SwiftPM target |
| `Resources/` | Translations shared by both clients | `.strings` files, 10 languages |
| `website/` | Landing page | React, Vite |

Neither client uses third-party packages; the Windows one needs the .NET 8 Desktop Runtime.

History and snippets are stored as JSON, with images kept as PNG files alongside, in
the same format on both systems: in `%APPDATA%\Klipski` on Windows and in
`~/Library/Application Support/Klipski/` on the Mac. Preferences live in
`settings.json` in the same folder on Windows, in `UserDefaults` under
`com.klipski.app` on the Mac.

## Running locally

### Windows

Requires the .NET 8 SDK (`winget install Microsoft.DotNet.SDK.8`).

```powershell
cd windows
dotnet publish -c Release -o publish
.\publish\Klipski.exe
```

Tests, command line options and notes are in [windows/README.md](windows/README.md).

### macOS

Requires the Xcode Command Line Tools (`xcode-select --install`). Xcode itself is
not needed.

```bash
./build.sh
```

This builds in release mode, assembles `Klipski.app`, signs it (with a Developer ID
certificate if the keychain has one, ad-hoc otherwise), copies it to `/Applications`
and launches it.

Auto-paste simulates `Cmd+V` and needs the Accessibility permission
(System Settings, Privacy and Security, Accessibility). Grant it and restart the
app. Without the permission the item is still copied to the clipboard.

"Open where I'm typing" (off by default) makes the hotkey open the menu at the
text caret of the focused app, read through the same Accessibility permission.
When the app does not expose the caret, or the permission is missing, the menu
opens at the mouse pointer.

Note: with the ad-hoc signature each rebuild has a new identity, so macOS resets the
Accessibility permission and it has to be granted again. With a Developer ID it stays.

### Landing page

```bash
cd website
npm install
npm run dev
```

`npm run build` writes one static page per language (English at `/`, the others at `/it/`,
`/de/` and so on) with its own title, description and `hreflang` links, plus the sitemap.

## Status

Complete and working. Releases are automated in GitHub Actions: bumping the
version in `website/package.json` and pushing to `main` creates the matching
`vX.Y.Z` tag and publishes a release with the Windows zip and the macOS DMG
(only the zip when the version in `build.sh` is left behind).

Licensed under MIT.
