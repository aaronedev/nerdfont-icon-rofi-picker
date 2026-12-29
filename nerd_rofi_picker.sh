#!/usr/bin/env bash
#
# Nerd Font Rofi Picker

set -euo pipefail

readonly VERSION="1.1.0"
readonly PROGRAM_NAME="nerd-rofi-picker"

declare -a TMP_FILES_TO_CLEAN=()
PRINT_ONLY=false

cleanup() {
  local tmp_file
  for tmp_file in "${TMP_FILES_TO_CLEAN[@]:-}"; do
    if [[ -f "$tmp_file" ]]; then
      rm -f "$tmp_file"
    fi
  done
}
trap cleanup EXIT INT TERM

die() {
  printf 'Error: %s\n' "$*" >&2
  exit 1
}

require_cmd() {
  local cmd="$1"
  if ! command -v "$cmd" >/dev/null 2>&1; then
    die "Required command '${cmd}' not found in PATH."
  fi
}

get_script_dir() {
  local script_path="${BASH_SOURCE[0]}"
  local script_dir
  if command -v readlink >/dev/null 2>&1; then
    local script_realpath
    if script_realpath=$(readlink -f "$script_path" 2>/dev/null); then
      script_path="$script_realpath"
    fi
  fi
  while [[ -L "$script_path" ]]; do
    script_dir="$(cd -P "$(dirname "$script_path")" && pwd)"
    script_path="$(readlink "$script_path")"
    [[ $script_path != /* ]] && script_path="$script_dir/$script_path"
  done
  (cd -P "$(dirname "$script_path")" && pwd)
}

SCRIPT_DIR="$(get_script_dir)"
readonly SCRIPT_DIR
readonly XDG_DATA_DIR="${XDG_DATA_HOME:-${HOME}/.local/share}/nerd-rofi-picker"
readonly XDG_CONFIG_DIR="${XDG_CONFIG_HOME:-${HOME}/.config}/nerd-rofi-picker"
readonly CACHE_DIR="${XDG_CACHE_HOME:-${HOME}/.cache}/nerd-rofi-picker"
readonly PROCESSED_CACHE="${CACHE_DIR}/nerdfont_processed.txt"
readonly LAST_UPDATE_FILE="${CACHE_DIR}/last_update"
readonly DATA_URL="https://raw.githubusercontent.com/8bitmcu/NerdFont-Cheat-Sheet/master/nerdfont.txt"

asset_dirs() {
  printf '%s\n' \
    "$SCRIPT_DIR" \
    "$SCRIPT_DIR/data" \
    "$XDG_CONFIG_DIR" \
    "$XDG_DATA_DIR" \
    "$SCRIPT_DIR/../share/nerd-rofi-picker" \
    "/usr/local/share/nerd-rofi-picker" \
    "/usr/share/nerd-rofi-picker"
}

find_asset() {
  local name="$1"
  local dir
  while IFS= read -r dir; do
    if [[ -f "$dir/$name" ]]; then
      printf '%s\n' "$dir/$name"
      return 0
    fi
  done < <(asset_dirs)
  return 1
}

resolve_data_dir() {
  local candidate
  local -a candidates=(
    "$SCRIPT_DIR/data"
    "$SCRIPT_DIR"
    "$XDG_DATA_DIR"
    "$SCRIPT_DIR/../share/nerd-rofi-picker"
    "/usr/local/share/nerd-rofi-picker"
    "/usr/share/nerd-rofi-picker"
  )

  if [[ -n "${NERD_ROFI_DATA_DIR:-}" ]]; then
    printf '%s\n' "$NERD_ROFI_DATA_DIR"
    return 0
  fi

  for candidate in "${candidates[@]}"; do
    if [[ -f "$candidate/nerdfont.txt" ]]; then
      printf '%s\n' "$candidate"
      return 0
    fi
  done

  if [[ -f "$SCRIPT_DIR/.gitmodules" || -d "$SCRIPT_DIR/data/.git" ]]; then
    printf '%s\n' "$SCRIPT_DIR/data"
    return 0
  fi

  for candidate in "$SCRIPT_DIR/data" "$SCRIPT_DIR/../share/nerd-rofi-picker" "$XDG_DATA_DIR"; do
    if [[ -d "$candidate" && -w "$candidate" ]]; then
      printf '%s\n' "$candidate"
      return 0
    fi
  done

  printf '%s\n' "$XDG_DATA_DIR"
}

DATA_DIR="$(resolve_data_dir)"
readonly DATA_DIR
readonly NERD_TXT_FILE="${DATA_DIR}/nerdfont.txt"
STYLE_FILE="$(find_asset nerd_rofi_picker.rasi || true)"
readonly STYLE_FILE
CONFIG_FILE="$(find_asset rofi_config || true)"
readonly CONFIG_FILE

usage() {
  cat <<EOF
Nerd Font Rofi Picker ${VERSION}

Usage: ${PROGRAM_NAME} [OPTIONS] [QUERY]

Browse Nerd Font glyphs in rofi and copy the selected value.

Options:
  -q, --query TEXT   Pre-fill the search filter (leading/trailing ';' ignored)
  -m, --mode MODE    Value copied on Enter: glyph (default), name, hex, or css
  -u, --update       Force a data update before opening the picker
      --stdout       Write the selected value to stdout instead of the clipboard
  -h, --help         Show this help
  -V, --version      Show the version

QUERY is equivalent to --query.

Examples:
  ${PROGRAM_NAME} --query math
  ${PROGRAM_NAME} --query 'math;' --mode name
  ${PROGRAM_NAME} --mode hex --stdout
EOF
}

download_data() {
  printf 'Downloading NerdFont data from upstream...\n' >&2
  mkdir -p "$DATA_DIR"
  local tmp_download
  tmp_download=$(mktemp)
  TMP_FILES_TO_CLEAN+=("$tmp_download")

  # Limit network exposure by enforcing HTTPS and TLS 1.2+
  if command -v curl >/dev/null 2>&1; then
    curl --proto '=https' --tlsv1.2 -sSfLo "$tmp_download" "$DATA_URL"
  elif command -v wget >/dev/null 2>&1; then
    wget --https-only --secure-protocol=TLSv1_2 -qO "$tmp_download" "$DATA_URL"
  else
    return 1
  fi

  if [[ -s "$tmp_download" ]]; then
    mv "$tmp_download" "$NERD_TXT_FILE"
  else
    die "Downloaded file is empty."
  fi
}

extract_glyph() {
  awk '{printf "%s", $1}' <<<"$1"
}

extract_name() {
  awk '{
      s = ""
      for (i=2; i<=NF; i++) s = s (i==2 ? "" : "-") $i
      print s
    }' <<<"$1" | paste -sd " " -
}

extract_desc() {
  awk '{$1=""; sub(/^ /,""); print}' <<<"$1" | paste -sd ", " -
}

extract_hex() {
  local glyphs
  glyphs=$(awk '{print $1}' <<<"$1")
  python3 -c '
import sys


def to_hex(data: str) -> str:
    try:
        return " ".join(f"{ord(glyph):x}" for glyph in data.split() if glyph.strip())
    except Exception as exc:
        sys.stderr.write(f"Hex error: {exc}\n")
        sys.exit(1)


if __name__ == "__main__":
    print(to_hex(sys.argv[1]))
' "$glyphs"
}

extract_css() {
  awk '{
      s = ""
      for (i=2; i<=NF; i++) s = s (i==2 ? "" : "-") $i
      print "."s
    }' <<<"$1" | paste -sd " " -
}

copy_to_clipboard() {
  local text="$1"
  local desc="$2"

  if [[ "$PRINT_ONLY" == true ]]; then
    printf '%s\n' "$text"
    return 0
  fi

  local fallback=0

  if command -v wl-copy >/dev/null 2>&1; then
    printf "%s" "$text" | wl-copy -n
  elif command -v xclip >/dev/null 2>&1; then
    printf "%s" "$text" | xclip -selection clipboard
  else
    printf 'Warning: wl-copy and xclip not found; falling back to stdout.\n' >&2
    printf '%s\n' "$text"
    fallback=1
  fi

  if [[ $fallback -eq 1 ]]; then
    printf 'Copied (stdout fallback): %s\n' "$desc" >&2
  else
    printf 'Copied: %s\n' "$desc" >&2
  fi
}

main() {
  local query=""
  local mode="glyph"
  local force_update=false

  while (($# > 0)); do
    case "$1" in
    -h | --help)
      usage
      exit 0
      ;;
    -V | --version)
      printf '%s %s\n' "$PROGRAM_NAME" "$VERSION"
      exit 0
      ;;
    -u | --update)
      force_update=true
      shift
      ;;
    -q | --query)
      (($# >= 2)) || die "Option '$1' requires an argument."
      query="$2"
      shift 2
      ;;
    -m | --mode)
      (($# >= 2)) || die "Option '$1' requires an argument."
      mode="${2,,}"
      shift 2
      ;;
    --stdout | --print)
      PRINT_ONLY=true
      shift
      ;;
    --)
      shift
      while (($# > 0)); do
        [[ -z "$query" ]] || die "Only one query may be given."
        query="$1"
        shift
      done
      ;;
    -?*)
      die "Unknown option: '$1' (try --help)."
      ;;
    *)
      [[ -z "$query" ]] || die "Only one query may be given."
      query="$1"
      shift
      ;;
    esac
  done

  query="${query#"${query%%[![:space:]]*}"}"
  query="${query%"${query##*[![:space:]]}"}"
  while [[ "$query" == ';'* ]]; do
    query="${query#;}"
  done
  while [[ "$query" == *';' ]]; do
    query="${query%;}"
  done
  query="${query#"${query%%[![:space:]]*}"}"
  query="${query%"${query##*[![:space:]]}"}"

  case "$mode" in
  glyph | name | hex | css) ;;
  *) die "Invalid mode '${mode}'. Expected: glyph, name, hex, or css." ;;
  esac

  require_cmd rofi
  require_cmd awk
  require_cmd paste
  require_cmd python3

  mkdir -p "$CACHE_DIR"

  if [[ ! -f "$NERD_TXT_FILE" ]]; then
    if [[ -f "${SCRIPT_DIR}/.gitmodules" ]] && command -v git >/dev/null 2>&1; then
      printf 'Initializing NerdFont data submodule...\n' >&2
      (cd "$SCRIPT_DIR" && git submodule update --init --recursive) >&2 || true
    fi
    if [[ ! -f "$NERD_TXT_FILE" ]]; then
      if ! download_data; then
        die "NerdFont data missing. Clone recursively or install curl/wget to download."
      fi
    fi
  fi

  local current_time
  local last_update=0
  current_time=$(date +%s)

  if [[ -f "$LAST_UPDATE_FILE" ]]; then
    last_update=$(<"$LAST_UPDATE_FILE") || last_update=0
  fi
  [[ "$last_update" =~ ^[0-9]+$ ]] || last_update=0

  local should_update=false
  if ((current_time - last_update > 604800)); then
    should_update=true
  fi

  if [[ "$should_update" == true || "$force_update" == true ]]; then
    printf 'Checking for NerdFont data updates...\n' >&2
    local updated=false

    if [[ -f "${SCRIPT_DIR}/.gitmodules" ]] && command -v git >/dev/null 2>&1; then
      if (cd "$SCRIPT_DIR" && git submodule update --remote --merge data >/dev/null 2>&1); then
        updated=true
      fi
    fi

    if [[ "$updated" == false ]]; then
      if download_data; then
        updated=true
      fi
    fi

    if [[ "$updated" == true ]]; then
      date +%s >"$LAST_UPDATE_FILE"
      rm -f "$PROCESSED_CACHE"
    else
      printf 'Warning: Failed to update NerdFont data, using existing version.\n' >&2
    fi
  fi

  if [[ ! -f "$NERD_TXT_FILE" ]]; then
    die "Critical: Nerd Font data missing."
  fi

  if [[ ! -f "$PROCESSED_CACHE" || "$NERD_TXT_FILE" -nt "$PROCESSED_CACHE" ]]; then
    printf 'Processing NerdFont data via Python...\n' >&2
    local tmp_cache
    tmp_cache=$(mktemp)
    TMP_FILES_TO_CLEAN+=("$tmp_cache")

    python3 -c "
import sys
def process_cache(in_path: str, out_path: str) -> None:
    try:
        with open(in_path, 'r', encoding='utf-8') as f_in, \
             open(out_path, 'w', encoding='utf-8') as f_out:
            for line in f_in:
                parts = line.strip().split(maxsplit=1)
                if len(parts) == 2:
                    f_out.write(f'{parts[0]:<4} {parts[1]}\\n')
    except Exception as e:
        sys.stderr.write(f'Cache gen error: {e}\\n')
        sys.exit(1)
if __name__ == '__main__':
    process_cache(sys.argv[1], sys.argv[2])
" "$NERD_TXT_FILE" "$tmp_cache"

    if [[ -s "$tmp_cache" ]]; then
      mv "$tmp_cache" "$PROCESSED_CACHE"
    fi
  fi

  local term_lines=40
  if command -v tput >/dev/null 2>&1; then
    term_lines=$(tput lines 2>/dev/null || printf '40')
  fi
  [[ "$term_lines" =~ ^[0-9]+$ ]] || term_lines=40
  term_lines=$((term_lines / 2))
  term_lines=$((term_lines > 15 ? term_lines : 15))
  term_lines=$((term_lines < 40 ? term_lines : 40))

  local rofi_args=(
    -dmenu -i -lines "$term_lines" -p "󰣇 " -matching fuzzy -sort -no-custom
    -format "s" -markup-rows
    -kb-row-left "Left" -kb-row-right "Right"
    -kb-move-char-back "Control+b" -kb-move-char-forward "Control+f"
    -kb-custom-1 "Alt+n" -kb-custom-2 "Alt+h" -kb-custom-3 "Alt+c"
  )

  if [[ -n "$query" ]]; then
    rofi_args+=(-filter "$query")
  fi
  if [[ -f "$CONFIG_FILE" ]]; then
    rofi_args+=(-config "$CONFIG_FILE")
  fi
  if [[ -f "$STYLE_FILE" ]]; then
    rofi_args+=(-theme "$STYLE_FILE")
  fi

  declare -a clean_env=()
  declare -A clean_env_seen=()

  add_env_var() {
    local name="$1"
    local value="${2-}"
    if [[ -n "${clean_env_seen[$name]:-}" ]]; then
      return
    fi
    clean_env+=("$name=$value")
    clean_env_seen[$name]=1
  }

  add_env_var HOME "${HOME-}"
  add_env_var PATH "${PATH-}"
  add_env_var DISPLAY "${DISPLAY-}"
  add_env_var WAYLAND_DISPLAY "${WAYLAND_DISPLAY-}"
  add_env_var XDG_RUNTIME_DIR "${XDG_RUNTIME_DIR-}"
  add_env_var LANG "${LANG-}"
  add_env_var LC_ALL "${LC_ALL-}"
  add_env_var LC_CTYPE "${LC_CTYPE-}"

  while IFS= read -r env_name; do
    [[ $env_name == LC_* ]] || continue
    add_env_var "$env_name" "${!env_name-}"
  done < <(compgen -e)

  [[ -r "$PROCESSED_CACHE" ]] || die "Cannot read processed cache: ${PROCESSED_CACHE}"

  local rofi_err
  rofi_err=$(mktemp)
  TMP_FILES_TO_CLEAN+=("$rofi_err")

  local choice
  local rofi_status
  set +e
  choice=$(env -i "${clean_env[@]}" rofi "${rofi_args[@]}" 2>"$rofi_err" <"$PROCESSED_CACHE")
  rofi_status=$?
  set -e

  if [[ -s "$rofi_err" ]]; then
    cat "$rofi_err" >&2
  fi

  if [[ $rofi_status -eq 1 && ! -s "$rofi_err" ]]; then
    exit 0
  fi
  if [[ $rofi_status -ne 0 && $rofi_status -ne 10 && $rofi_status -ne 11 && $rofi_status -ne 12 ]]; then
    exit 1
  fi
  if [[ -z "$choice" ]]; then
    exit 0
  fi

  local action
  case "$rofi_status" in
  0) action="$mode" ;;
  10) action="name" ;;
  11) action="hex" ;;
  12) action="css" ;;
  esac

  local final_text=""
  local desc=""

  case "$action" in
  glyph)
    final_text=$(extract_glyph "$choice")
    desc="Glyph: $(extract_desc "$choice")"
    ;;
  name)
    final_text=$(extract_name "$choice")
    desc="Names: $final_text"
    ;;
  hex)
    final_text=$(extract_hex "$choice")
    desc="Hex: $final_text"
    ;;
  css)
    final_text=$(extract_css "$choice")
    desc="CSS: $final_text"
    ;;
  esac

  copy_to_clipboard "$final_text" "$desc"
}

main "$@"
