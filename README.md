# Maccy

A tiny macOS clipboard manager that lives in the menu bar.
No installer, no admin rights, no third-party libraries.

## Requirements

- macOS 11 or newer
- Xcode Command Line Tools (run `xcode-select --install` once if you don't have them)

## Run it

```bash
cd /path/to/maccy
./build-app.sh
```

## How to use it

- Copy text anywhere as usual (`Cmd-C`).
- Click the clipboard icon in the menu bar — a small panel drops down.
- Start typing to filter the list (search is case-insensitive substring match).
- Use **↑ / ↓** to move the selection, **Return** to copy the highlighted
  entry back to the clipboard, **Esc** to clear the search (or close the panel
  if the search is already empty).
- You can also click any entry directly.
- Clicking outside the panel, or clicking the menu bar icon again, closes it.
- **Clear** empties the history. **Quit** exits the app.

## Change how many items are kept

Default is 100. To change it:

```bash
defaults write local.user.Maccy historyLimit -int 200
```

Quit and relaunch the app. To go back to default:

```bash
defaults delete local.user.Maccy historyLimit
```

## Launch it automatically at login (no admin needed)

**The easy way:** System Settings → General → Login Items & Extensions →
"+" under *Open at Login* → pick `Maccy.app`.

**Or with one command:**

```bash
osascript -e 'tell application "System Events" to make login item at end with properties {path:"'"$HOME"'/Applications/Maccy.app", hidden:true}'
```

To remove it later:

```bash
osascript -e 'tell application "System Events" to delete login item "Maccy"'
```

## What it does and doesn't do

- Stores **text and images** (PNG / TIFF). Copied files are ignored.
- Image entries show a thumbnail with their dimensions and size in the panel.
- Single images larger than 10 MB are skipped (to keep memory bounded).
- Polls the clipboard twice per second; CPU usage stays near zero when idle.
- Duplicates aren't repeated — re-copying an existing entry just moves it to the top.
- **Text history persists across restarts.** Images are kept only for the
  current session — if you quit the app or restart, image entries are lost
  (text entries are reloaded). This is deliberate so screenshots aren't
  silently saved to disk.
- While searching, only text entries are matched — image entries are hidden
  until you clear the query.

## Where the history is stored

`~/Library/Application Support/Maccy/history.json`

The file is written with permissions `0600` (owner read/write only) inside a
`0700` directory, so other users on the machine can't read it. To wipe it:

```bash
rm ~/Library/Application\ Support/Maccy/history.json
```

(or just use **Clear History** from the menu).
