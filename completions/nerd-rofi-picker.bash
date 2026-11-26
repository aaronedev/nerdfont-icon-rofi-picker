_nerd_rofi_picker() {
  local cur prev
  COMPREPLY=()
  cur="${COMP_WORDS[COMP_CWORD]}"
  prev="${COMP_WORDS[COMP_CWORD-1]}"

  case "$prev" in
    -m|--mode)
      mapfile -t COMPREPLY < <(compgen -W "glyph name hex css" -- "$cur")
      return 0
      ;;
    -q|--query)
      return 0
      ;;
  esac

  if [[ "$cur" == -* ]]; then
    mapfile -t COMPREPLY < <(
      compgen -W "--query --mode --update --stdout --print --help --version -q -m -u -h -V" -- "$cur"
    )
  fi
}

complete -F _nerd_rofi_picker nerd-rofi-picker
