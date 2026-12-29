#!/usr/bin/env bash
#
# Smoke tests for the picker CLI, installer, and shell completions.

set -euo pipefail

REPO_DIR="$(cd -P "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP_DIR="$(mktemp -d)"

cleanup() {
  rm -rf -- "$TMP_DIR"
}
trap cleanup EXIT

fail() {
  printf 'FAIL: %s\n' "$*" >&2
  exit 1
}

pass() {
  printf 'ok - %s\n' "$*"
}

assert_eq() {
  local expected="$1"
  local actual="$2"
  local label="$3"
  [[ "$actual" == "$expected" ]] || fail "$label: expected '$expected', got '$actual'"
  pass "$label"
}

STUB_DIR="$TMP_DIR/bin"
mkdir -p "$STUB_DIR" "$TMP_DIR/home" "$TMP_DIR/cache/nerd-rofi-picker"
cat >"$STUB_DIR/rofi" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$@" > "${TMP_DIR}/rofi.args"
if [[ -f "${TMP_DIR}/rofi.stderr" ]]; then
  cat "${TMP_DIR}/rofi.stderr" >&2
fi
printf '%s\n' ' nf linux libreofficemath'
if [[ -f "${TMP_DIR}/rofi.exit" ]]; then
  read -r status < "${TMP_DIR}/rofi.exit"
  exit "\$status"
fi
EOF
chmod +x "$STUB_DIR/rofi"

date +%s >"$TMP_DIR/cache/nerd-rofi-picker/last_update"

export PATH="$STUB_DIR:$PATH"
export HOME="$TMP_DIR/home"
export XDG_CACHE_HOME="$TMP_DIR/cache"
export XDG_DATA_HOME="$TMP_DIR/data"
export XDG_CONFIG_HOME="$TMP_DIR/config"

output="$("$REPO_DIR/nerd_rofi_picker.sh" --stdout --mode name --query ' math; ')"
assert_eq "nf-linux-libreofficemath" "$output" "query and name mode"

grep -Fxq -- '-filter' "$TMP_DIR/rofi.args" || fail "rofi did not receive -filter"
grep -Fxq -- 'math' "$TMP_DIR/rofi.args" || fail "rofi did not receive the normalized query"
pass "query is trimmed and passed to rofi without the semicolon"

output="$("$REPO_DIR/nerd_rofi_picker.sh" --stdout --mode glyph)"
assert_eq "" "$output" "glyph mode"

output="$("$REPO_DIR/nerd_rofi_picker.sh" --stdout --mode hex 'math;')"
assert_eq "f37b" "$output" "hex mode"

output="$("$REPO_DIR/nerd_rofi_picker.sh" --stdout --mode css 'math;')"
assert_eq ".nf-linux-libreofficemath" "$output" "css mode"

printf '10\n' >"$TMP_DIR/rofi.exit"
output="$("$REPO_DIR/nerd_rofi_picker.sh" --stdout --mode glyph 'math;')"
assert_eq "nf-linux-libreofficemath" "$output" "Alt+n overrides the default mode"
rm -f "$TMP_DIR/rofi.exit"

printf '1\n' >"$TMP_DIR/rofi.exit"
output="$("$REPO_DIR/nerd_rofi_picker.sh" --stdout --mode glyph 'math;')"
assert_eq "" "$output" "rofi cancel (exit 1, no stderr) exits 0 with no output"
rm -f "$TMP_DIR/rofi.exit"

printf '1\n' >"$TMP_DIR/rofi.exit"
printf 'cannot open display\n' >"$TMP_DIR/rofi.stderr"
if "$REPO_DIR/nerd_rofi_picker.sh" --stdout --mode glyph 'math;' >/dev/null 2>&1; then
  fail "rofi startup failure (exit 1 with stderr) should not exit 0"
fi
pass "rofi startup failure (exit 1 with stderr) fails"
rm -f "$TMP_DIR/rofi.exit" "$TMP_DIR/rofi.stderr"

printf '2\n' >"$TMP_DIR/rofi.exit"
if "$REPO_DIR/nerd_rofi_picker.sh" --stdout --mode glyph 'math;' >/dev/null 2>&1; then
  fail "unexpected rofi error (exit 2) should not exit 0"
fi
pass "unexpected rofi error (exit 2) fails"
rm -f "$TMP_DIR/rofi.exit"

if "$REPO_DIR/nerd_rofi_picker.sh" --mode bogus >/dev/null 2>&1; then
  fail "invalid mode was accepted"
fi
pass "invalid mode is rejected"

"$REPO_DIR/install.sh" --prefix "$TMP_DIR/prefix" >/dev/null
[[ -x "$TMP_DIR/prefix/bin/nerd-rofi-picker" ]] || fail "installed executable is missing"
[[ -f "$TMP_DIR/prefix/share/nerd-rofi-picker/nerdfont.txt" ]] || fail "installed data is missing"
[[ -f "$TMP_DIR/prefix/share/nerd-rofi-picker/nerd_rofi_picker.rasi" ]] || fail "installed theme is missing"
[[ -f "$TMP_DIR/prefix/share/bash-completion/completions/nerd-rofi-picker" ]] ||
  fail "installed Bash completion is missing"
[[ -f "$TMP_DIR/prefix/share/zsh/site-functions/_nerd-rofi-picker" ]] ||
  fail "installed Zsh completion is missing"
[[ -f "$TMP_DIR/prefix/share/fish/vendor_completions.d/nerd-rofi-picker.fish" ]] ||
  fail "installed Fish completion is missing"
pass "installer lays out the executable, data, theme, and completions"

mkdir -p "$TMP_DIR/installed-cache/nerd-rofi-picker" "$TMP_DIR/installed-home"
date +%s >"$TMP_DIR/installed-cache/nerd-rofi-picker/last_update"

output="$(
  HOME="$TMP_DIR/installed-home" \
    XDG_CACHE_HOME="$TMP_DIR/installed-cache" \
    XDG_DATA_HOME="$TMP_DIR/installed-data" \
    XDG_CONFIG_HOME="$TMP_DIR/installed-config" \
    "$TMP_DIR/prefix/bin/nerd-rofi-picker" --stdout --mode name 'math;'
)"
assert_eq "nf-linux-libreofficemath" "$output" "installed command resolves its data"

"$TMP_DIR/prefix/bin/nerd-rofi-picker" --help >/dev/null
"$TMP_DIR/prefix/bin/nerd-rofi-picker" --version | grep -q '^nerd-rofi-picker '
pass "help and version work from the installed command"

user_home="$TMP_DIR/user-home"
mkdir -p "$user_home"
(
  unset BINDIR DATADIR BASHCOMPDIR ZSHCOMPDIR FISHCOMPDIR XDG_DATA_HOME XDG_CONFIG_HOME
  HOME="$user_home" "$REPO_DIR/install.sh" >/dev/null
)
[[ -x "$user_home/.local/bin/nerd-rofi-picker" ]] ||
  fail "default user install did not create the executable"
[[ -f "$user_home/.local/share/nerd-rofi-picker/nerdfont.txt" ]] ||
  fail "default user install did not create the data"
[[ -f "$user_home/.local/share/bash-completion/completions/nerd-rofi-picker" ]] ||
  fail "default user install did not create the Bash completion"
[[ -f "$user_home/.local/share/zsh/site-functions/_nerd-rofi-picker" ]] ||
  fail "default user install did not create the Zsh completion"
[[ -f "$user_home/.config/fish/completions/nerd-rofi-picker.fish" ]] ||
  fail "default user install did not create the Fish completion"
pass "default user install uses ~/.local and XDG directories"

export PATH="$TMP_DIR/prefix/bin:$PATH"

bash_output="$(
  bash -c 'source "$1"; COMP_WORDS=(nerd-rofi-picker --m); COMP_CWORD=1; _nerd_rofi_picker; printf "%s\n" "${COMPREPLY[@]}"' \
    _ "$REPO_DIR/completions/nerd-rofi-picker.bash"
)"
[[ "$bash_output" == *"--mode"* ]] || fail "Bash completion did not offer --mode"
pass "Bash completion offers --mode"

bash_output="$(
  bash -c 'source "$1"; COMP_WORDS=(nerd-rofi-picker --mode g); COMP_CWORD=2; _nerd_rofi_picker; printf "%s\n" "${COMPREPLY[@]}"' \
    _ "$REPO_DIR/completions/nerd-rofi-picker.bash"
)"
[[ "$bash_output" == *"glyph"* ]] || fail "Bash completion did not offer a mode value"
pass "Bash completion offers mode values"

zsh_output="$(
  zsh -f -c 'fpath=("$1" $fpath); autoload -Uz _nerd-rofi-picker; _arguments() { print -r -- "$@" }; _nerd-rofi-picker' \
    _ "$REPO_DIR/completions"
)"
[[ "$zsh_output" == *"--mode"* ]] || fail "Zsh completion did not register --mode"
[[ "$zsh_output" == *"glyph"* && "$zsh_output" == *"hex"* ]] ||
  fail "Zsh completion did not register mode values"
pass "Zsh completion registers --mode and mode values"

fish_output="$(
  # shellcheck disable=SC2016 # $argv is expanded by fish, not bash.
  fish -c 'source $argv[1]; complete -C "nerd-rofi-picker --m"' \
    "$REPO_DIR/completions/nerd-rofi-picker.fish"
)"
[[ "$fish_output" == *"--mode"* ]] || fail "Fish completion did not offer --mode"
pass "Fish completion offers --mode"

fish_output="$(
  # shellcheck disable=SC2016 # $argv is expanded by fish, not bash.
  fish -c 'source $argv[1]; complete -C "nerd-rofi-picker --mode "' \
    "$REPO_DIR/completions/nerd-rofi-picker.fish"
)"
[[ "$fish_output" == *"glyph"* ]] || fail "Fish completion did not offer a mode value"
pass "Fish completion offers mode values"

printf 'All smoke tests passed.\n'
