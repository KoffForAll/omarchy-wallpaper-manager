#!/usr/bin/env bash
# Omarchy Wallpaper Manager — scan all wallpaper directories.
# Usage: scan-wallpapers.sh <home> <omarchy-path> <picture-dir>
# Outputs one file path per line to stdout.

HOME_DIR="$1"
OMARCHY_PATH="$2"
PICTURE_DIR="${3:-$HOME_DIR/Pictures}"

# --- All theme wallpapers (system + user) ---

# System themes
if [ -d "$OMARCHY_PATH/themes" ]; then
  for theme_dir in "$OMARCHY_PATH/themes"/*/backgrounds/; do
    [ -d "$theme_dir" ] || continue
    for f in "$theme_dir"*; do
      [ -f "$f" ] || continue
      case "$f" in
        *.jpg|*.jpeg|*.png|*.webp|*.mp4|*.mkv|*.mov|*.webm|*.m4v|*.avi)
          echo "$f"
          ;;
      esac
    done
  done
fi

# User-installed themes
USER_THEMES="$HOME_DIR/.config/omarchy/themes"
if [ -d "$USER_THEMES" ]; then
  for theme_dir in "$USER_THEMES"/*/backgrounds/; do
    [ -d "$theme_dir" ] || continue
    for f in "$theme_dir"*; do
      [ -f "$f" ] || continue
      case "$f" in
        *.jpg|*.jpeg|*.png|*.webp|*.mp4|*.mkv|*.mov|*.webm|*.m4v|*.avi)
          echo "$f"
          ;;
      esac
    done
  done
fi

# --- User background additions per theme ---
CONFIG_BG="$HOME_DIR/.config/omarchy/backgrounds"
if [ -d "$CONFIG_BG" ]; then
  for theme_dir in "$CONFIG_BG"/*/; do
    [ -d "$theme_dir" ] || continue
    for f in "$theme_dir"*; do
      [ -f "$f" ] || continue
      case "$f" in
        *.jpg|*.jpeg|*.png|*.webp|*.mp4|*.mkv|*.mov|*.webm|*.m4v|*.avi)
          echo "$f"
          ;;
      esac
    done
  done
fi

# --- Pictures folder (shallow) ---
if [ -d "$PICTURE_DIR" ]; then
  find "$PICTURE_DIR" -maxdepth 1 -type f \( \
    -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' -o -iname '*.webp' \
    -o -iname '*.mp4' -o -iname '*.mkv' -o -iname '*.mov' -o -iname '*.webm' \
    -o -iname '*.m4v' -o -iname '*.avi' \
  \) 2>/dev/null | sort | head -200
fi