#!/usr/bin/env bash
set -euo pipefail

cd -- "$(dirname -- "${BASH_SOURCE[0]}")"
bundle="${1:-"$PWD/build/linux/x64/release/bundle"}"
icon="${2:-"$PWD/../web/mark.svg"}"
[[ -x "$bundle/game_dubbing_studio" ]] || {
  echo 'Сначала соберите приложение командой flutter build linux --release.' >&2
  exit 1
}

data="${XDG_DATA_HOME:-"$HOME/.local/share"}"
root="$data/game-dubbing-studio"
app_id=io.github.hecatoncheir.game_dubbing_studio
mkdir -p -- "$root" "$data/applications" "$data/icons/hicolor/scalable/apps"
target=$(mktemp -d "$root/bundle.XXXXXX")
cp -a -- "$bundle/." "$target/"
# Атомарно переключаем ярлык на новый комплект, чтобы открытые окна продолжили работу.
link=$(mktemp -d "$root/.link.XXXXXX")
ln -s -- "$target" "$link/current"
mv -Tf -- "$link/current" "$root/current"
rmdir -- "$link"

install -m 644 "$icon" "$data/icons/hicolor/scalable/apps/$app_id.svg"
escape_exec() {
  local value=$1
  value=${value//\\/\\\\\\\\}
  value=${value//\"/\\\\\"}
  value=${value//\$/\\\\\$}
  value=${value//\`/\\\\\`}
  value=${value//%/%%}
  printf '%s' "$value"
}
cat > "$data/applications/$app_id.desktop" <<DESKTOP
[Desktop Entry]
Type=Application
Name=Студия озвучки
Comment=Озвучка игр и редактор реплик
Exec="$(escape_exec "$root/current/game_dubbing_studio")"
Icon=$app_id
Terminal=false
Categories=AudioVideo;Audio;
StartupNotify=true
DESKTOP
printf 'Приложение установлено. Ищите «Студия озвучки» в меню приложений.\n'
