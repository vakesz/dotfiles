# Interactive commands and aliases

# Time interactive startup over N login shells (default 10).
zsh-profile() {
  local runs="${1:-10}" i
  for (( i = 1; i <= runs; i++ )); do
    command time zsh -lic exit
  done
}

# Navigation
# The repo can live anywhere, so follow this file's stow symlink back to it
# (:A resolves without a fork). Copied, unlinked files get no alias.
_dotfiles_root="${${(%):-%N}:A:h:h:h:h}"
[[ -f "$_dotfiles_root/bootstrap.sh" ]] && alias dots="cd ${(q)_dotfiles_root}"
unset _dotfiles_root
alias p='cd ~/projects'

# Git
alias gs='git status'
alias gd='git diff'
alias gc='git commit'
alias ga='git add'
alias gp='git push'

# Everything below depends on optional tools.

# Homebrew's sdkmanager ignores $ANDROID_HOME and manages an empty SDK inside
# its own cask, so point it at the real one.
if (( $+commands[sdkmanager] )) && [[ -n "${ANDROID_HOME:-}" ]]; then
  sdkmanager() { command sdkmanager --sdk_root="$ANDROID_HOME" "$@"; }
fi

# Search with ripgrep, pick a match in fzf, and open it in $EDITOR at that line.
if (( $+commands[rg] && $+commands[fzf] )); then
  rgf() {
    local selection file line
    local separator=$'\x1f'
    local -a fzf_options=(--ansi --delimiter="$separator")

    if (( $+commands[bat] )); then
      fzf_options+=(--preview 'bat --color=always --highlight-line {2} {1}')
    fi

    selection="$(
      rg \
        --with-filename \
        --line-number \
        --no-heading \
        --color=always \
        --field-match-separator='\x1f' \
        "$@" |
        fzf "${fzf_options[@]}"
    )" || return
    [[ -z "$selection" ]] && return

    file="${selection%%${separator}*}"
    line="${selection#*${separator}}"
    line="${line%%${separator}*}"
    "${EDITOR:-vi}" "+$line" "$file"
  }
fi

# fd and bat are packaged as fdfind and batcat on Debian/Ubuntu.
(( $+commands[fdfind] )) && alias fd=fdfind
(( $+commands[batcat] )) && alias bat='batcat'
(( $+commands[bat] || $+commands[batcat] )) && alias cat='bat --paging=never'

if (( $+commands[uv] )); then
  alias uv-tools='uv tool list'
  alias uv-python='uv python list'
fi

if (( $+commands[eza] )); then
  alias ls='eza --group-directories-first'
  alias ll='eza -la --group-directories-first --git'
  alias la='eza -a --group-directories-first'
  alias l='eza --oneline --group-directories-first'
  alias lt='eza --tree --level=2'
else
  # Linux distros ship GNU ls (or uutils, which takes the same flags), as does
  # coreutils' gnubin on macOS (rc.d/20-path.zsh); macOS and the BSDs use -G.
  # Checking $OSTYPE and $commands costs no fork.
  if [[ "$OSTYPE" == linux* || $commands[ls] == */gnubin/ls ]]; then
    alias ls='ls --color=auto'
  else
    alias ls='ls -G'
  fi
  alias ll='ls -la'
  alias la='ls -A'
  alias l='ls -CF'
fi

(( $+commands[docker] )) && {
  alias dcu='docker compose up'
  alias dcd='docker compose down'
  # Removes all stopped containers, unused images, networks, build cache and
  # unused volumes (including data in volumes no container uses).
  alias dprune='docker system prune -af --volumes'
}

# macOS only. `flushdns` clears the DNS cache; `flushdns --wifi` also turns
# the Wi-Fi interface off and on.
if (( $+commands[dscacheutil] )); then
  flushdns() {
    sudo dscacheutil -flushcache && sudo killall -HUP mDNSResponder || return
    if [[ ${1:-} == --wifi ]]; then
      local dev
      dev="$(networksetup -listallhardwareports |
        awk '/^Hardware Port: Wi-Fi/ { getline; print $2; exit }')"
      [[ -n $dev ]] || { print -u2 'flushdns: no Wi-Fi interface found'; return 1; }
      sudo ifconfig "$dev" down && sudo ifconfig "$dev" up
    fi
    print 'DNS cache flushed'
  }
fi

# Not cc, which would shadow the C compiler.
(( $+commands[claude] )) && alias cl='claude'
(( $+commands[codex] )) && alias cx='codex'
(( $+commands[opencode] )) && alias oc='opencode'
