# Wallpaper Manager 1.2.0

A KoffForAll Omarchy bar widget: choose any wallpaper from your installed
themes or personal pictures **without changing the active theme**.

![Wallpaper Manager preview using synthetic demo wallpapers](preview.png)

The demo wallpapers in the preview are synthetic images generated specifically
for the screenshot and are not included in the plugin or repository.

## What's new

- 1.2.0: choose System / Auto, English, Suomi or Deutsch at the top of the panel. Unsupported languages use English, without changing your desktop language.

- 1.1.1: original media is no longer decoded by the desktop shell. Still-image and video helpers enforce decode and memory limits; oversized files show placeholders.

- Faster mouse-wheel scrolling (four rows per wheel notch), smooth touchpad
  scrolling, reused grid delegates, and asynchronously loaded small images.
- Bounded, private on-disk thumbnail cache for still images, generated in
  background batches with visible rows prioritized. Optional Python Pillow
  (`python-pillow` on Arch) generates safe still-image previews; without it,
  unavailable images show a placeholder. Original images are never decoded
  by the shell. Large previews use a separate on-demand 1280×800 cache. No networking.
- Still thumbnails are stored in
  `$XDG_CACHE_HOME/omarchy-wallpaper-manager/images` (fallback
  `~/.cache/omarchy-wallpaper-manager/images`), limited to 1,200 files and
  64 MiB total, and regenerated when a wallpaper's mtime or size changes.
- Search by name or theme, filter by source, theme, videos, favorites or
  recently used items.
- Favorites and recent choices are stored locally. No network access, no
  uploads and no changes to theme settings.
- Video wallpaper files show a video badge. Click the preview button to create
  a single cached still frame; they do not play or decode as you scroll.
- English, Finnish and German are included. Compatible with Omarchy 4.6.3.

## What it scans

System themes, user themes, per-theme additions and the configured pictures
folder (shallow, newest 200). JPEG, PNG, WebP, MP4, MKV, MOV, WebM, M4V and AVI
extensions are matched case-insensitively. Symlinked files are deduplicated.
The scanner limits the library to 1,000 items, 256 theme folders and 20,000
directory entries, as well as a bounded JSON result. A truncated library is
indicated; use a smaller configured picture folder for very large collections.

## Install / update

Needs Omarchy 4.6.3+ and Python 3. Optional dependencies are
`python-pillow` (Arch package) for still-image thumbnails and previews and `ffmpeg`
for video poster frames. The widget uses Omarchy's native background setter
(`omarchy-theme-bg-set`); it makes no network access and requires no elevated
privileges. Run from the repository root:

```sh
mkdir -p ~/.config/omarchy/plugins/antti.wallpaper-manager
cp -R ./*.qml manifest.json i18n scripts ~/.config/omarchy/plugins/antti.wallpaper-manager/
omarchy plugin validate ~/.config/omarchy/plugins/antti.wallpaper-manager
omarchy-shell shell rescanPlugins
omarchy plugin enable antti.wallpaper-manager --section center
```

On an already enabled installation, copy the updated files and rescan; do not
enable it again or move it unless desired. The plugin ID is unchanged. If the
old cached panel stays visible after upgrading, restart the shell with
`omarchy-restart-shell`.

## Usage

Click a wallpaper to select it, then use Apply to change the wallpaper; the active theme is unchanged.
The star marks a favorite. Search, select a source or select a theme to
narrow the grid. The keyboard arrows move through the grid, Enter opens preview,
F toggles a favorite, / focuses search, V or right-click opens a large preview of the selected wallpaper (a still frame for videos); V or Escape closes it without changing your wallpaper, R refreshes,
and Escape closes the panel.

Configure the picture folder using the existing inline option, for example:

```sh
omarchy bar set antti.wallpaper-manager pictureDir ~/Wallpapers
```

State is stored in the dedicated directory
`$XDG_STATE_HOME/omarchy-wallpaper-manager` (fallback
`~/.local/state/omarchy-wallpaper-manager`); cached video stills are in
`$XDG_CACHE_HOME/omarchy-wallpaper-manager/posters` (maximum 24, fallback
`~/.cache/omarchy-wallpaper-manager/posters`). They stay on the local
computer. The widget invokes Omarchy's native background setter; it never
invokes a theme change. The optional posters are generated only on request. Source images are limited to 40 million pixels and 16,384 pixels per side. Image helpers have a 512 MiB address-space limit; FFmpeg has a 40-million-pixel decode limit, 128 MiB single-allocation limit and 768 MiB address-space limit. Rejected files show placeholders. No original media is decoded inside the shell.

## Removal

Disable and remove the plugin using Omarchy's native commands:

```sh
omarchy plugin disable antti.wallpaper-manager
omarchy plugin remove antti.wallpaper-manager
```

Removal uses Omarchy's confirmation and backup handling. Your local wallpapers,
state and cache are left intact.

## Tests

```sh
python3 -m unittest discover -s tests -v
omarchy plugin validate .
omarchy agent look plugin .
```

The Python tests use temporary synthetic files, including unusual names,
large libraries and a generated test video. They do not change your desktop. For an optional native 600-wallpaper scrolling, search, favorite and video-poster test on Omarchy, run `python3 tests/native-check.py` (requires Python Pillow, Quickshell and ffmpeg). The test replaces the wallpaper-setting command in an isolated copy with a harmless mock.

MIT — see [LICENSE](LICENSE).
