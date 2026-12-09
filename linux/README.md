# Maccy for Linux

A Python + GTK 3 port of the macOS Maccy in this repo. Same idea: a tray
icon, a small searchable list of clipboard history, text + image support,
text persistence to disk, no third-party Python dependencies.

This is a **separate implementation** from the macOS version in the parent
folder. It only uses libraries that ship in Ubuntu's default Python stack
plus a couple of system packages for the tray icon.

## What works

- Tray icon with a menu (**Show clipboard**, **Clear history**, **Quit**).
- Borderless popup window with a search field, scrollable list, footer
  buttons, and a count label.
- Polls `Gtk.Clipboard` every 0.5 s — text is preferred, images are stored
  as PNG when no text is present.
- Text history persists to `~/.config/maccy/history.json` (`0600` inside a
  `0700` directory). Image history is **session-only** — same tradeoff as
  the macOS version: large screenshots aren't silently saved to disk.
- Keyboard: type to search, ↑ / ↓ to move selection, Return to copy,
  Esc to clear search or close, focus-out auto-closes the window.

## Requirements

Tested on Ubuntu 22.04 / 24.04 with the GNOME desktop. On a stock install
you only need a couple of system packages:

```bash
sudo apt update
sudo apt install python3-gi gir1.2-gtk-3.0 gir1.2-ayatanaappindicator3-0.1
```

GNOME also needs the **AppIndicator and KStatusNotifierItem Support**
extension installed and enabled, otherwise the tray icon won't be visible:

```bash
sudo apt install gnome-shell-extension-appindicator
# log out + back in, then enable it from GNOME Extensions
```

If the AppIndicator GIR is missing the script automatically falls back to
the older `Gtk.StatusIcon`, which still works on KDE, XFCE, MATE, Cinnamon,
and any DE with a legacy tray.

### About Wayland

GTK reads the clipboard fine on **X11** (the default on Ubuntu 22.04 LTS).
On **Wayland** (default on Ubuntu 23.04+ GNOME), `Gtk.Clipboard` only sees
a clipboard offer that's actively pasted into a focused GTK app — so polling
won't pick up arbitrary copies from other apps. The standard workaround is
to install `wl-clipboard` and switch the polling loop to shell out to
`wl-paste --watch` instead. That's not wired up here yet — if you're on
Wayland and want it, ask and I'll add it.

You can switch to X11 from the GDM login screen ("Ubuntu on Xorg") if you
just want to use this as-is.

## Run it

```bash
python3 /path/to/maccy/linux/maccy.py
```

That's it — no install step, no virtualenv. Press `Ctrl-C` in the terminal
to quit, or use the tray icon's **Quit** option.

To keep it running in the background:

```bash
nohup python3 /path/to/maccy/linux/maccy.py >/dev/null 2>&1 &
disown
```

## Auto-start at login

Drop a `.desktop` file in `~/.config/autostart/`:

```bash
mkdir -p ~/.config/autostart
cat > ~/.config/autostart/maccy.desktop <<EOF
[Desktop Entry]
Type=Application
Name=Maccy
Exec=python3 $HOME/git/maccy/linux/maccy.py
X-GNOME-Autostart-enabled=true
NoDisplay=false
Terminal=false
EOF
```

Adjust the `Exec=` path to wherever you cloned the repo. Remove the file
to disable autostart. No admin / sudo needed for any of this — everything
lives under `~/.config/`.

## Configure history size

Default is 100. To change it for the current run:

```bash
MACCY_HISTORY_LIMIT=200 python3 /path/to/maccy/linux/maccy.py
```

Or hard-code it in the autostart `Exec=` line.

## Where data is stored

```
~/.config/maccy/history.json    # text-only, JSON array of strings, 0600
```

Wipe it with `rm ~/.config/maccy/history.json` or use **Clear history** in
the tray menu.
