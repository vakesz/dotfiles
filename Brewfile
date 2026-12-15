# Brewfile
# Install with: brew bundle install
#
# Homebrew only loads formulae and casks from third-party taps once they are
# trusted.
# `trusted: true` makes brew bundle write that trust itself, so
# ~/.homebrew/trust.json stays machine state and is not stowed.

# Terminal and shell
# macOS ships bash 3.2. scripts/ outside install.sh, bootstrap.sh,
# scripts/doctor.sh and scripts/lib may assume bash 5.
brew "bash"
brew "direnv"
cask "ghostty"
brew "starship"
brew "zsh-autosuggestions"
brew "zsh-syntax-highlighting"

# Fonts
cask "font-jetbrains-mono-nerd-font"

# CLI tools: navigation and search
brew "ast-grep"
brew "eza"
brew "fd"
brew "fzf"
brew "ripgrep"
brew "tealdeer"
brew "zoxide"

# CLI tools: utilities
brew "bat"
brew "coreutils"
brew "curl"
brew "diffutils"
brew "dockutil"
brew "findutils"
brew "gawk"
brew "gnu-sed"
brew "gnu-tar"
brew "grep"
brew "hyperfine"
brew "jq"
brew "less"
brew "mas"
brew "stow"
brew "topgrade"
brew "uv"

# Git
brew "difftastic"
brew "gh"
brew "git"
brew "git-lfs"

# Languages and runtimes
brew "bun"
brew "composer"
brew "node"
brew "php"
brew "pnpm"
brew "ruby"
brew "rustup"
# Rust tooling comes from brew, not `cargo install`, so the brew step updates
# it and topgrade's cargo step stays off.
brew "cargo-deny"
cask "temurin@17"

# Apple and iOS development
brew "cocoapods"
# MCP server for Xcode builds, tests and simulators.
brew "getsentry/xcodebuildmcp/xcodebuildmcp", trusted: true
# Screenshots and GUI automation for agents (CLI and MCP server).
# Needs Screen Recording and Accessibility permission.
brew "openclaw/tap/peekaboo", trusted: true
cask "sf-symbols"
brew "swiftlint"
brew "xcodegen"

# C and C++ development
brew "autoconf"
brew "automake"
brew "bison"
brew "ccache"
brew "cmake"
brew "flex"
brew "glslang"
brew "lld"
brew "llvm"
brew "make"
brew "meson"
brew "mingw-w64"
brew "molten-vk"
brew "ninja"
brew "pkgconf"
brew "xwin"

# Linters and formatters
brew "actionlint"
brew "clang-format"
brew "gitleaks"
brew "ruff"
brew "shellcheck"
brew "shfmt"

# Containers and virtualization
cask "libracoder/kiri/kiri", trusted: true
brew "qemu"
brew "squashfs"

# Filesystems
cask "fuse-t"
brew "e2fsprogs"

# Android development
cask "android-commandlinetools"

# AI tools
cask "antigravity-cli"
cask "claude-code@latest"
cask "codexbar"
cask "codex"
cask "copilot-cli"
brew "opencode"
cask "t3-code@nightly"

# General development tools
cask "azure-cli"
brew "ghidra"
brew "pngquant"
cask "visual-studio-code"
brew "webp"

# Databases
cask "dbeaver-community"

# Desktop apps: system and maintenance
cask "citrix-workspace"
cask "hiddenbar"
cask "niklasravnsborg/tap/hidenotch", trusted: true
cask "linearmouse"
brew "mole"
cask "tailscale-app"

# Desktop apps: productivity and file access
cask "coteditor"
cask "macpacker"
cask "meetingbar"
cask "mountain-duck"

# Desktop apps: games
cask "steam"

# Desktop apps: media and communication
cask "iina"
cask "obs"
cask "whatsapp"

# Desktop apps: browsers
cask "firefox"
cask "ladybird"

# Desktop apps: Office
cask "intune-company-portal"
cask "microsoft-excel"
cask "microsoft-outlook"
cask "microsoft-powerpoint"
cask "microsoft-teams"
cask "microsoft-word"

# Mac App Store
mas "Bitwarden", id: 1352778147
mas "TestFlight", id: 899247664
mas "uBlock Origin Lite", id: 6745342698
mas "Xcode", id: 497799835
