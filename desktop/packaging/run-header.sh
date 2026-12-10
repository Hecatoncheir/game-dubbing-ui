# shellcheck shell=bash
set -euo pipefail

case "${1:-}" in
  --help)
    printf 'Установщик Студии озвучки для Linux x86-64\n\n--check    проверить архив\n--help     показать эту справку\nБез аргументов программа устанавливается для текущего пользователя.\n'
    exit 0
    ;;
  ""|--check) ;;
  *) echo 'Неизвестный параметр. Выполните установщик с --help.' >&2; exit 2 ;;
esac

work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
archive_line=$(awk '$0 == "__STUDIO_ARCHIVE__" { print NR + 1; exit }' "$0")
[[ -n "$archive_line" ]] || { echo 'Архив установщика отсутствует.' >&2; exit 1; }
tail -n +"$archive_line" -- "$0" > "$work/payload.tar.gz"
# shellcheck disable=SC2154
printf '%s  %s\n' "$payload_sha256" "$work/payload.tar.gz" | sha256sum --check --status || {
  echo 'Контрольная сумма установщика не совпала.' >&2
  exit 1
}
if [[ "${1:-}" == --check ]]; then
  echo 'Архив установщика проверен.'
  exit 0
fi
tar -xzf "$work/payload.tar.gz" -C "$work"
"$work/install.sh" "$work/bundle" "$work/icon.svg"
exit 0
