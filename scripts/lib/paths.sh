#!/usr/bin/env bash
# Repo paths, the stow package list, and the runtime directories bootstrap
# creates. bootstrap.sh sources this before Homebrew exists, so keep it bash
# 3.2 compatible for macOS /bin/bash.

[[ -n "${__DOTFILES_PATHS_LOADED:-}" ]] && return 0
__DOTFILES_PATHS_LOADED=1

DOTFILES_ROOT="$(cd "${BASH_SOURCE[0]%/*}/../.." && pwd -P)"
readonly DOTFILES_ROOT
# shellcheck disable=SC2034 # read by the scripts that source this file
readonly DOTFILES_BREWFILE="$DOTFILES_ROOT/Brewfile"

# Directories bootstrap creates up front, one per line: the stow targets, the
# zsh cache the shell writes to, and the user bin dir that comes first on PATH.
runtime_directories() {
    printf '%s\n' \
        "$HOME/.config" \
        "$HOME/.cache/zsh" \
        "$HOME/.local/bin"
}

# Print "package<TAB>target" for every stow package on this platform. The
# single source for what bootstrap links and what doctor verifies.
stow_package_targets() {
    printf '%s\t%s\n' \
        home "$HOME" \
        config "$HOME/.config"
    # Checks OSTYPE directly so this file doesn't depend on platform.sh.
    if [[ "$OSTYPE" == darwin* ]]; then
        printf '%s\t%s\n' config-macos "$HOME/.config"
    fi
}

ensure_runtime_directories() {
    local dir

    while IFS= read -r dir; do
        mkdir -p -- "$dir"
    done < <(runtime_directories)
    mkdir -p -- "$HOME/.ssh"
    # Created before stow so it never inherits the umask default (0755) when
    # stow makes it to hold home/.ssh/config.
    chmod 700 "$HOME/.ssh"
}
