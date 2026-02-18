#!/usr/bin/env zsh
# ohmyai - Hotkey-triggered AI command suggestions using OpenAI

# Configuration
(( ! ${+OHMYAI_OPENAI_API_KEY} )) && typeset -g OHMYAI_OPENAI_API_KEY=""
(( ! ${+OHMYAI_HOTKEY} )) && typeset -g OHMYAI_HOTKEY='^o'
(( ! ${+OHMYAI_MODEL} )) && typeset -g OHMYAI_MODEL='gpt-4o-mini'
(( ! ${+OHMYAI_N_SUGGESTIONS} )) && typeset -g OHMYAI_N_SUGGESTIONS=5
(( ! ${+OHMYAI_DEBUG} )) && typeset -g OHMYAI_DEBUG=0
(( ! ${+OHMYAI_TIMEOUT} )) && typeset -g OHMYAI_TIMEOUT=15
(( ! ${+OHMYAI_MAX_TOKENS} )) && typeset -g OHMYAI_MAX_TOKENS=200
# fzf theme: set OHMYAI_FZF_OPTS to override
(( ! ${+OHMYAI_FZF_OPTS} )) && typeset -g OHMYAI_FZF_OPTS='--height=45% --border=rounded --border-label=ohmyai --layout=reverse --no-sort --info=inline --color=fg:#e5e5e5,bg:#1e1e1e,hl:#7c3aed,fg+:#ffffff,bg+:#2d2d2d,hl+:#a78bfa,border:#7c3aed,prompt:#a78bfa,pointer:#7c3aed,marker:#7c3aed'

_ohmyai_trigger() {
  if [[ -z "$OHMYAI_OPENAI_API_KEY" ]]; then
    zle -M "ohmyai: Set OHMYAI_OPENAI_API_KEY in your .zshrc"
    return
  fi

  local buffer="$BUFFER"
  # Sanitize history: remove lines with API keys/secrets before sending to OpenAI
  local history_raw
  history_raw=$(fc -ln -20 -1 2>/dev/null | tail -20 | \
    grep -v 'OHMYAI_OPENAI_API_KEY=')
  local context="Current directory: $PWD"
  context+=$'\n'
  context+="Recent commands (for context only, do NOT echo these back):"
  context+=$'\n'
  context+="$history_raw"

  local system_msg="Suggest 1-5 SINGLE shell commands based on the user's input. Each line = ONE command to run. No multi-step sequences, no explanations, no markdown. Just standalone commands."
  local user_msg="User input: ${buffer}"$'\n\n'"${context}"

  # Build JSON payload with jq for proper escaping
  local payload
  payload=$(jq -n \
    --arg model "$OHMYAI_MODEL" \
    --arg system "$system_msg" \
    --arg user "$user_msg" \
    --argjson max_tokens "$OHMYAI_MAX_TOKENS" \
    '{
      model: $model,
      messages: [
        {role: "system", content: $system},
        {role: "user", content: $user}
      ],
      temperature: 0.3,
      max_tokens: $max_tokens
    }' 2>/dev/null)

  if [[ -z "$payload" ]]; then
    zle -M "ohmyai: jq failed to build request"
    return
  fi

  zle -M "ohmyai: Fetching suggestions..."
  zle -I  # Force display update so message is visible

  local response
  response=$(curl -s --max-time "$OHMYAI_TIMEOUT" https://api.openai.com/v1/chat/completions \
    -H "Authorization: Bearer $OHMYAI_OPENAI_API_KEY" \
    -H "Content-Type: application/json" \
    -d "$payload" 2>/dev/null)

  if [[ -z "$response" ]]; then
    zle -M "ohmyai: Request failed (timeout or network error)"
    return
  fi

  [[ "$OHMYAI_DEBUG" -eq 1 ]] && echo "$response" > /tmp/ohmyai-debug.json

  local error_msg
  error_msg=$(echo "$response" | jq -r '.error.message // empty' 2>/dev/null)
  if [[ -n "$error_msg" ]]; then
    zle -M "ohmyai: $error_msg"
    return
  fi

  # Extract content - OpenAI sometimes returns literal newlines in JSON (invalid JSON)
  # Try jq first, fall back to Python for malformed responses
  local tmp_raw tmp_resp
  tmp_raw=$(mktemp 2>/dev/null) || tmp_raw="/tmp/ohmyai-raw-$$.txt"
  tmp_resp=$(mktemp 2>/dev/null) || tmp_resp="/tmp/ohmyai-resp-$$.json"
  printf '%s' "$response" > "$tmp_resp"
  jq -r '.choices[0].message.content // empty' "$tmp_resp" 2>/dev/null > "$tmp_raw"
  if [[ ! -s "$tmp_raw" ]]; then
    python3 -c "
import re
with open('$tmp_resp') as f:
    d = f.read()
m = re.search(r'\"content\"\s*:\s*\"((?:[^\"\\\\]|\\\\.)*)\"\s*,\s*\"refusal\"', d, re.DOTALL)
if m:
    c = m.group(1).replace('\\\\n', '\n').replace('\\\\\"', '\"').replace('\\\\\\\\', '\\\\')
    print(c, end='')
" 2>/dev/null > "$tmp_raw"
  fi
  rm -f "$tmp_resp"

  # Parse: strip markdown, numbering, bullets; trim; extract command lines
  local suggestions
  suggestions=$(sed 's/^```[a-z]*//; s/^```$//; s/```$//' "$tmp_raw" | \
    sed 's/^[[:space:]]*//; s/[[:space:]]*$//' | \
    grep -v '^$' | grep -v '^#' | \
    grep -v -i '^here are\|^you can\|^the command\|^option \|^try \|^for example' | \
    sed 's/^[0-9]*\.\s*//; s/^-\s*//; s/^\*\s*//' | \
    head -"$OHMYAI_N_SUGGESTIONS")
  rm -f "$tmp_raw"

  if [[ -z "$suggestions" ]]; then
    zle -M "ohmyai: No suggestions (set OHMYAI_DEBUG=1, check /tmp/ohmyai-debug.json)"
    return
  fi

  local -a suggestions_arr=("${(@f)suggestions}")
  local chosen

  if (( $+commands[fzf] )); then
    # Use temp file for fzf - ZLE redirects stdin from /dev/null, so piping breaks fzf
    local tmpfile
    tmpfile=$(mktemp 2>/dev/null) || tmpfile="/tmp/ohmyai-$$.txt"
    print -r -l -- "${suggestions_arr[@]}" > "$tmpfile"
    chosen=$(FZF_DEFAULT_OPTS="$OHMYAI_FZF_OPTS" fzf < "$tmpfile" 2>/dev/tty)
    rm -f "$tmpfile"
  else
    # No fzf: use first suggestion (read blocks badly in ZLE)
    chosen="${suggestions_arr[1]}"
    zle -M "ohmyai: Using first suggestion (install fzf for choice)"
  fi

  if [[ -n "$chosen" ]]; then
    BUFFER="$chosen"
    CURSOR=${#BUFFER}
  fi

  zle -M ""
  zle reset-prompt
}

zle -N _ohmyai_trigger
bindkey "$OHMYAI_HOTKEY" _ohmyai_trigger
