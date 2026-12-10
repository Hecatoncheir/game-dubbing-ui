#!/usr/bin/env bash
set -euo pipefail

desktop="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
bundle="$1"
output="$2"
[[ -x "$bundle/game_dubbing_studio" && -d "$bundle/data/flutter_assets" ]] || {
  echo 'В комплекте Flutter отсутствуют программа или ресурсы.' >&2
  exit 1
}

work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
stage="$work/stage"
mkdir -- "$stage"
cp -a -- "$bundle" "$stage/bundle"
install -m 755 "$desktop/install-linux.sh" "$stage/install.sh"
install -m 644 "$desktop/../web/mark.svg" "$stage/icon.svg"
tar -C "$stage" -czf "$work/payload.tar.gz" .
read -r digest _ < <(sha256sum -- "$work/payload.tar.gz")

mkdir -p -- "$(dirname -- "$output")"
{
  printf '#!/usr/bin/env bash\npayload_sha256=%s\n' "$digest"
  cat -- "$desktop/packaging/run-header.sh"
  printf '%s\n' '__STUDIO_ARCHIVE__'
  cat -- "$work/payload.tar.gz"
} > "$output"
chmod 755 -- "$output"
