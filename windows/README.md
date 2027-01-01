# Klipski for Windows

Native Windows client of Klipski (C# / .NET 8 / WPF), with the same features,
menu and settings as the macOS app in `../Sources/Klipski`, which is the spec.

- Clipboard history of text and images (50 texts and 10 images by default,
  configurable), captured through clipboard events, kept across reboots.
- Popup menu on `Ctrl+Shift+V` (at the text caret of the focused app, or at the
  mouse cursor when the app does not expose it) or from the tray icon. The
  shortcut is a toggle: pressed with the menu open it closes it. Entries:
  text pages "1–20", "21–40"... (or "Texts (N)" when paging is off), each with
  a search field that looks through the whole history; Images (`Space`
  enlarges the highlighted one); snippet folders (folder icon, their own shortcut
  on the right, the text or image of the highlighted snippet shown beside); Settings…
  (`Ctrl+V` with the menu open); the update entry, only when one is available;
  Quit (`Ctrl+Q`). `Delete` removes the highlighted text or image
  from the history and keeps the menu open.
- Welcome window on the very first launch only: where to find the tray icon,
  shortcut and launch at login.
- Settings window with a sidebar: General (shortcut, snippet preview, language,
  launch at login, paste automatically, updates), History (texts and images to keep, texts per
  page, clear history), Snippets (folders, snippets, per-folder shortcuts: right
  click on a row for its actions, `Enter` or `F2` renames in place, the arrow keys
  move between the columns, drag to reorder; the picture button or `Ctrl+V` adds an image snippet) and Data (export, import,
  import from a Clipy XML export copied from the Mac).
- Automatic updates: at startup and every 6 hours Klipski checks the latest
  GitHub release and, with Update automatically on, installs it when the menu,
  Settings and the welcome window are closed. Otherwise the menu shows "Update to version X".
  Disabled with `--data-dir`. After an update a "What's new" window lists the
  changes of every version since the last one seen (`../Resources/changelog.json`,
  shared with the Mac), also from Settings › General.
- Choosing an item writes plain text (or the image) to the clipboard, gives the
  focus back to the previous window and, with Paste automatically on, sends
  `Ctrl+V`. Pasted snippets are added to the history.
- Content marked `ExcludeClipboardContentFromMonitorProcessing` is ignored
  completely, as Microsoft recommends. Entries marked
  `CanIncludeInClipboardHistory=0` or `CanUploadToCloudClipboard=0` are kept
  but shown masked, like `ConcealedType` on the Mac.
- Backup and restore use the same `Klipski-backup.json` as the Mac, so a
  backup moves between the two. Shortcuts (main and per-folder) are mapped
  Ctrl ↔ ⌘, Alt ↔ ⌥, Shift ↔ ⇧, Win ↔ ⌃; the folder ones are stored in
  `snippets.json` in the Mac format (Carbon key codes).

Data lives in `%APPDATA%\Klipski`: `history.json`, `snippets.json` and
`images\*.png` (history) and `snippet-images\*.png` (snippets) with the same format as the Mac, plus `settings.json` (keys
`textLimit`, `imageLimit`, `textPageSize`, `autoPaste`, `autoUpdate`,
`snippetPreview`, `hotKeyModifiers`, `hotKeyVk`, `language`, `whatsNewVersion`).

## Build

Requires the .NET 8 SDK on Windows (`winget install Microsoft.DotNet.SDK.8`).

```powershell
cd windows
dotnet publish -c Release -o publish
dotnet run -c Release --project Tests   # logic tests, no UI
dotnet run -c Release --project UiTests # opens the real UI and drives it with keyboard and mouse
```

The UI test needs a Windows desktop and takes over the keyboard and the mouse while
it runs. GitHub runs it on every push that touches the Windows client (workflow
"Windows UI") and keeps its screenshots as an artifact.

The result is a single `publish\Klipski.exe` of about 450 KB. It is
framework-dependent: it needs the .NET 8 Desktop Runtime, which Windows offers
to download on first launch if it is missing. Releases attach it as
`Klipski_<version>_windows_x64.zip`.

## Run

```powershell
.\publish\Klipski.exe            # tray icon + Ctrl+Shift+V
.\publish\Klipski.exe --show     # also opens the menu at the cursor right away
.\publish\Klipski.exe --settings # opens Settings…
```

Other options: `--data-dir <folder>` uses another data folder (for tests),
`--theme light|dark` forces the theme, `--lang <code>` forces the language,
`--snapshot <folder>` renders the UI to PNG files without opening windows.
Launching it again while it runs opens the menu. `--updated` is passed by the
updater to the restarted exe, which waits for the old instance to exit.

## Notes

- **Ctrl+Shift+V** is the default to match ⌘⇧V on the Mac, but a global
  shortcut takes it away from every other app: in Chrome, Edge and VS Code it
  normally means "paste as plain text". Pick another one in Settings… if you
  need that. If the shortcut is already taken by another app, Settings… shows
  an error and a notification appears at startup.
- Copying an image file in File Explorer adds the image to the history, but
  unlike the Mac the clipboard keeps the file, so copying files still works.
- Auto-paste cannot type into apps running as administrator while Klipski is
  not (Windows blocks input across privilege levels).
- The strings come from `../Resources/*.lproj/Localizable.strings`, shared with
  the macOS app.

## Updates

The updater downloads the `Klipski_<version>_windows_x64.zip` asset of the
latest release into `%TEMP%`, copies the new exe next to the running one as
`Klipski.exe.new`, renames the running one to `Klipski.exe.old` and puts the new
one in its place; if a step fails the old exe is put back. The old file is
deleted at the next launch. A release without the Windows zip counts as "no
update". The exe is unsigned, so there is no signature check.

## SmartScreen

The exe is not signed, so on first launch Windows SmartScreen may show
"Windows protected your PC": click **More info**, then **Run anyway**.
