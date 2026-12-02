# zsh only reads ~/.zshenv until ZDOTDIR is set. The environment lives in
# $ZDOTDIR/.zshenv, which nested shells (inheriting ZDOTDIR) read directly.
export ZDOTDIR="$HOME/.config/zsh"
# Guarded so a machine without our config stays quiet.
[[ -r "$ZDOTDIR/.zshenv" ]] && source "$ZDOTDIR/.zshenv"
