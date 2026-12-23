# Dotfiles

GNU Stow links `home/` into `$HOME`, and `config/` (plus `config-macos/` on macOS) into
`~/.config`. `CLAUDE.md` is a symlink to this file. [README.md](README.md) describes what each
part configures.

## Before you edit

- The stowed files are symlinks into this repo, so an edit here changes this machine at once.
- The repo is public. Secrets and machine-specific values go in the `*.local` files listed under
  [Machine-local overrides](README.md#machine-local-overrides).
- Bootstrap links files one by one, so a new file has no link until stow runs again.

## Checks

- `make check` once at the end: shellcheck, shfmt, zsh syntax and config parsing.
- `scripts/doctor.sh --only stow` after adding, moving or removing a stowed file. It changes
  nothing.
- Run `make bootstrap`, `make adopt` and the `make macos*` and `make linux` targets only when
  the user asks. They change the system.

## Rules

- `install.sh`, `bootstrap.sh`, `scripts/doctor.sh` and `scripts/lib/` must run on bash 3.2,
  because macOS runs them before Homebrew's bash exists. Other scripts may use bash 5.
- `config/zsh/rc.d/*.zsh` loads in number order. Internal helpers start with `_dotfiles_`;
  commands the user types have plain names.
- Keep the fd and ripgrep ignore lists in sync; `make check-config` compares them.
- Global agent rules: `home/.agents/AGENTS.md` is shared by every tool. The Codex, OpenCode and
  Gemini files are symlinks to it, and `home/.claude/CLAUDE.md` imports it and adds the
  Claude-only rules.
