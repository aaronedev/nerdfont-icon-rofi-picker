#!/usr/bin/env bash
#
# Install the Nerd Font Rofi Picker for the current user.

set -euo pipefail

REPO_DIR="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PREFIX="${PREFIX:-${HOME}/.local}"
PROGRAM_NAME="nerd-rofi-picker"

die() {
  printf 'Error: %s\n' "$*" >&2
  exit 1
}

usage() {
  cat <<EOF
Install the Nerd Font Rofi Picker.

Usage: ./install.sh [--prefix DIR]

Environment:
  PREFIX        Installation prefix (default: \${HOME}/.local)
  BINDIR        Directory for the executable (default: \${PREFIX}/bin)
  DATADIR       Directory for data and theme (default: \${PREFIX}/share/nerd-rofi-picker)
  BASHCOMPDIR   Bash completion directory
  ZSHCOMPDIR    Zsh completion directory
  FISHCOMPDIR   Fish completion directory
EOF
}

while (($# > 0)); do
  case "$1" in
    -h|--help)
      usage
      exit 0
      ;;
    --prefix)
      (($# >= 2)) || die "Option '$1' requires an argument."
      PREFIX="$2"
      shift 2
      ;;
    --prefix=*)
      PREFIX="${1#*=}"
      shift
      ;;
    *)
      die "Unknown option: '$1' (try --help)."
      ;;
  esac
done

PREFIX="${PREFIX%/}"
[[ -n "$PREFIX" ]] || PREFIX="/"
BINDIR="${BINDIR:-${PREFIX}/bin}"
DATADIR="${DATADIR:-${PREFIX}/share/nerd-rofi-picker}"

if [[ "$PREFIX" == "${HOME}/.local" ]]; then
  XDG_DATA_HOME="${XDG_DATA_HOME:-${HOME}/.local/share}"
  XDG_CONFIG_HOME="${XDG_CONFIG_HOME:-${HOME}/.config}"
  BASHCOMPDIR="${BASHCOMPDIR:-${XDG_DATA_HOME}/bash-completion/completions}"
  ZSHCOMPDIR="${ZSHCOMPDIR:-${XDG_DATA_HOME}/zsh/site-functions}"
  FISHCOMPDIR="${FISHCOMPDIR:-${XDG_CONFIG_HOME}/fish/completions}"
else
  BASHCOMPDIR="${BASHCOMPDIR:-${PREFIX}/share/bash-completion/completions}"
  ZSHCOMPDIR="${ZSHCOMPDIR:-${PREFIX}/share/zsh/site-functions}"
  FISHCOMPDIR="${FISHCOMPDIR:-${PREFIX}/share/fish/vendor_completions.d}"
fi

install -Dm755 "${REPO_DIR}/nerd_rofi_picker.sh" "${BINDIR}/${PROGRAM_NAME}"
install -Dm644 "${REPO_DIR}/nerd_rofi_picker.rasi" "${DATADIR}/nerd_rofi_picker.rasi"

if [[ -f "${REPO_DIR}/rofi_config" ]]; then
  install -Dm644 "${REPO_DIR}/rofi_config" "${DATADIR}/rofi_config"
fi

if [[ -f "${REPO_DIR}/data/nerdfont.txt" ]]; then
  install -Dm644 "${REPO_DIR}/data/nerdfont.txt" "${DATADIR}/nerdfont.txt"
else
  mkdir -p "$DATADIR"
  printf 'Warning: %s is missing; it will be downloaded on first run.\n' \
    "${REPO_DIR}/data/nerdfont.txt" >&2
fi

install -Dm644 "${REPO_DIR}/completions/nerd-rofi-picker.bash" \
  "${BASHCOMPDIR}/${PROGRAM_NAME}"
install -Dm644 "${REPO_DIR}/completions/_nerd-rofi-picker" \
  "${ZSHCOMPDIR}/_${PROGRAM_NAME}"
install -Dm644 "${REPO_DIR}/completions/${PROGRAM_NAME}.fish" \
  "${FISHCOMPDIR}/${PROGRAM_NAME}.fish"

printf 'Installed %s to %s\n' "$PROGRAM_NAME" "${BINDIR}/${PROGRAM_NAME}"
printf 'Data and theme: %s\n' "$DATADIR"
printf 'Completions: %s, %s, %s\n' "$BASHCOMPDIR" "$ZSHCOMPDIR" "$FISHCOMPDIR"

case ":${PATH}:" in
  *":${BINDIR}:"*) ;;
  *)
    printf 'Note: %s is not in PATH; add it to use the installed command.\n' \
      "$BINDIR" >&2
    ;;
esac
