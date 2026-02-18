# ohmyai - AI-powered command suggestions for Zsh (OpenAI)
# See README.md for documentation

# Check dependencies on load
_ohmyai_check_deps() {
  local missing=()
  (( $+commands[jq] )) || missing+=(jq)
  (( $+commands[curl] )) || missing+=(curl)
  (( $+commands[fzf] )) || missing+=(fzf)
  if (( ${#missing[@]} > 0 )); then
    print -P "%F{yellow}ohmyai:%f Missing: ${(j:, :)missing}. Run: %F{cyan}python3 ${0:A:h}/setup.py%f"
  fi
}
_ohmyai_check_deps

source "${0:A:h}/ohmyai.zsh"
