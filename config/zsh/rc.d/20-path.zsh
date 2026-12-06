# PATH additions for interactive shells only ($ZDOTDIR/.zshenv sets the PATH
# every shell gets).

# Keg-only formulae and ccache's compiler wrappers, when installed. They change
# what cc, make, curl and ruby resolve to, so builds started from IDEs and git
# hooks don't get them. They go just ahead of Homebrew's bin, so ~/.local/bin
# and the tool bins still win. The GNU gnubin dirs give the prompt unprefixed
# GNU ls, sed, grep, find, tar and awk; they stay out of .zshenv because some
# builds (GMP) break with GNU tools, so a build run by hand from the prompt
# can still hit that. Left out on purpose: llvm/bin would shadow Apple clang.
if [[ -n ${HOMEBREW_PREFIX:-} ]]; then
  _dotfiles_kegs=(
    "$HOMEBREW_PREFIX/opt/ccache/libexec"
    "$HOMEBREW_PREFIX/opt/curl/bin"
    "$HOMEBREW_PREFIX/opt/ruby/bin"
    "$HOMEBREW_PREFIX/opt/make/libexec/gnubin"
    "$HOMEBREW_PREFIX/opt/coreutils/libexec/gnubin"
    "$HOMEBREW_PREFIX/opt/findutils/libexec/gnubin"
    "$HOMEBREW_PREFIX/opt/gnu-sed/libexec/gnubin"
    "$HOMEBREW_PREFIX/opt/gnu-tar/libexec/gnubin"
    "$HOMEBREW_PREFIX/opt/grep/libexec/gnubin"
    "$HOMEBREW_PREFIX/opt/gawk/libexec/gnubin"
    "$HOMEBREW_PREFIX/opt/flex/bin"
    "$HOMEBREW_PREFIX/opt/bison/bin"
  )
  # Index of Homebrew's bin, or one past the end if it isn't on PATH.
  _dotfiles_brew_index=${path[(ie)$HOMEBREW_PREFIX/bin]}
  path[_dotfiles_brew_index,_dotfiles_brew_index-1]=(${^_dotfiles_kegs}(N-/))
  unset _dotfiles_kegs _dotfiles_brew_index
fi
