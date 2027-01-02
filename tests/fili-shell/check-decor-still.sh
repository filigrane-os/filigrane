#!/bin/sh
# The decor of a theme is still pictures: nothing in its files redraws the desktop at rest (no timer, no animation).
# An animated decor went with a memory that filled up while the screens were off (2026-12-23).
cd "$(dirname "$0")/../../dotfiles/config/quickshell" || exit 1
if grep -nE '\b(Timer|FrameAnimation|AnimatedImage|[A-Za-z]*Animation|Behavior)\b *(on [a-z.]+ *)?\{' FiliOrnament.qml FiliImageSize.qml FiliCardDecor.qml bar/FiliDecor.qml; then
    echo "not ok - the decor of a theme moves"; exit 1
fi
echo "ok - the decor of a theme is still"
