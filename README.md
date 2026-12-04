# Wallpaper Manager

A bar widget for the Omarchy shell (Quickshell) that browses every wallpaper
Omarchy knows about — all bundled and user themes, plus your own pictures — and
switches between them from one panel.

## What it scans

- theme wallpapers in `$OMARCHY_PATH/themes/*/backgrounds/` (system themes)
- theme wallpapers in `~/.config/omarchy/themes/*/backgrounds/` (yours)
- `~/.config/omarchy/backgrounds/*/` (per-theme additions)
- images and videos directly inside `~/Pictures` (200 most recent, non-recursive)

Recognised extensions: `jpg jpeg png webp mp4 mkv mov webm m4v avi`. Video
wallpapers play through Omarchy's normal background handling.

## Install

```sh
cp -r omarchy-wallpaper-manager ~/.config/omarchy/plugins/antti.wallpaper-manager
omarchy bar put antti.wallpaper-manager
```

Or put it on the bar from the widget picker. The manifest declares
`defaultSection: center`, so `omarchy bar put` without a placement uses that.

Nothing outside `~/.config` is touched, and no system files are modified.

## Configuration

The widget takes one option:

| Key | Default | Meaning |
|---|---|---|
| `pictureDir` | `~/Pictures` | Folder to offer alongside the theme wallpapers |

```sh
omarchy bar set antti.wallpaper-manager pictureDir ~/Wallpapers
```

## How it works

`Panel.qml` runs `scripts/scan-wallpapers.sh` with the home directory, the
Omarchy path and the picture directory, and renders whatever paths come back.
`BarWidget.qml` is the button itself. Because the scan is a shell script, the
widget shows a wallpaper the moment the file exists — no cache to invalidate.

## Files

```
manifest.json            widget metadata (id, entry point, defaults)
BarWidget.qml            the bar button
Panel.qml                the panel: thumbnails, selection, scan process
scripts/scan-wallpapers.sh   directory scan, one path per line
```

## License

MIT — see [LICENSE](LICENSE).
