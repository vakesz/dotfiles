# macOS

The [README](../README.md) has the install one-liner. This page covers the macOS platform setup. Every step asks first, and prompts default to No after `DOTFILES_CONFIRM_TIMEOUT` seconds (30 by default).

## macos.sh

`bootstrap.sh` offers `scripts/platform/macos.sh`; `make macos` runs it alone. In order, it offers:

- Touch ID for sudo (first, so later sudo prompts can use it), computer name (`ComputerName`, `LocalHostName` and `HostName`), Rosetta on Apple Silicon
- macOS defaults, power settings, the Dock layout
- showing `~/Library`, the custom Hungarian keyboard layout, the LLVM `dlltool` link into `~/.local/bin` for Wine builds
- [Spotlight](#spotlight) and [Omnimount](omnimount.md), each its own script
- Xcode first-launch setup, [simslim](#simslim), GitHub CLI login, the stable Rust toolchain
- [hardening](#hardening) and [Office tweaks](#office-tweaks)

Each sub-script asks for confirmation itself and has its own target: `make macos-spotlight`, `macos-omnimount`, `macos-hardening` and `macos-office-tweaks`.

## Hardening

`scripts/platform/macos-hardening.sh` (`make macos-hardening`), drawn from the drduh macOS security guide. It offers:

- the application firewall, Stealth Mode, and asking before signed software accepts connections (the signed-software allowlist off)
- FileVault (prints a recovery key you must save), Gatekeeper, automatic login off, and the guest account off
- a password required immediately after the screen locks
- Remote Management off (this breaks IT remote assistance) and remote login and sharing off
- update checks, with security responses and system data files installed automatically (all four SoftwareUpdate keys)
- privacy defaults (also AirDrop contacts only, Siri and search sharing off, Look Up suggestions off, and Firefox telemetry off) and the Homebrew analytics opt-out
- telemetry and advertising background agents off, and Apple Intelligence and Siri background agents off, in the user domain only (`launchctl disable`; undo with `launchctl enable`). Shortcuts suggestions and semantic Spotlight knowledge stop updating, and so do Spotlight and Mail suggestions (`parsecd`, `suggestd`) and Photos search and memories (`photoanalysisd`, `mediaanalysisd`): their daemons were measured burning sustained CPU (notably `siriactionsd` at ~100% with ballooning RAM), so [Spotlight](#spotlight) turns the whole AI agent list off in one place. `generativeexperiencesd` is left on while `campo` is loaded, because campo then retries model lookups in a tight loop; reboot after [Spotlight](#spotlight) and re-run. Deliberately kept enabled: every system daemon (with SIP on, macOS restarts those anyway, and mass-disabling launchd services — as some debloat tools do — breaks FSKit filesystems, dictation, Quick Look thumbnails, and Continuity)

On an MDM-managed Mac, some of these are refused (`socketfilterfw`) or overridden by a profile. The script warns and treats a profile-set value as settled.

## Spotlight

`scripts/platform/macos-spotlight.sh` (`make macos-spotlight`) offers three macOS 27 Spotlight fixes:

- puts high-churn dev paths and all of `~/Library` on the Search Privacy list, because macOS 27 ignores `.metadata_never_index` marker files. The list lives in a root-only plist, so your terminal needs Full Disk Access. If an entry doesn't survive the Spotlight restart, the script opens System Settings so you can add it there. Once the list is updated, it rebuilds the index for both `/` and `/System/Volumes/Data`, where the home folder lives, so already-indexed items drop out.
- disables the `IntelligenceFlow` `Campo` feature flag in `/Library/Preferences/FeatureFlags/Domain/IntelligenceFlow.plist` to stop Spotlight freezes on macOS 27. When enabled, `Campo` routes Spotlight through `Siri AI.app` (`com.apple.campo`) instead of the classic `com.apple.Spotlight` agent; disabling it restores the classic agent after a reboot. To revert, delete the plist (`sudo rm /Library/Preferences/FeatureFlags/Domain/IntelligenceFlow.plist`) and reboot.
- turns Apple Intelligence and CoreSpotlight indexing off, in the user domain and with no root: flips every numeric entry of the `com.apple.CloudSubscriptionFeatures.optIn` dict to false (the per-account key differs per Mac, so the script enumerates it rather than naming it), un-signs-up Siri (`GMSignedUp`), flips every app in `com.apple.corespotlightui`'s `CSReceiverBundleIdentifierState` to false so nothing donates items for indexing or embeddings, and turns Spotlight clipboard history off with a one-shot wipe (`PasteboardHistoryNeedsWipe`, cleared by the daemon itself after wiping, with the history directory emptied). It then disables and unloads the [Apple Intelligence and Siri background agents](#hardening) — including `siriactionsd`, `parsecd`, `suggestd` and the Photos analysis agents — and restarts Spotlight and `corespotlightd`. Classic volume indexing (`mdutil`) is deliberately left alone. To revert, opt back in under System Settings > Apple Intelligence & Siri, re-enable the agents with `launchctl enable gui/<uid>/<label>`, and re-register receivers from System Settings > Spotlight. `scripts/lib/macos-defaults.sh` carries the durable Siri/opt-in/clipboard keys so `make doctor` reports drift if macOS or a profile turns them back on. `./scripts/platform/macos-spotlight.sh -f` re-runs that step even when it already checks out, and `--clear-corespotlight` additionally wipes the `~/Library/Metadata/CoreSpotlight` cache (index data only; it rebuilds empty).

## Office tweaks

`scripts/platform/macos-office-tweaks.sh` turns off Microsoft AutoUpdate for Office and Teams so `topgrade` handles their updates, and sets `OfficeExperiencesAnalyzingContentPreference` to false in `com.microsoft.office` so Office does not analyze content.

## Omnimount

`scripts/platform/macos-omnimount.sh` installs Omnimount for ext2/3/4 and NTFS disks. See [omnimount.md](omnimount.md).

## simslim

[simslim](https://github.com/MobAI-App/simslim) turns off background services inside simulators so each one uses less memory. The Brewfile installs it. `macos.sh` links `$(brew --prefix)/etc/simslim.json` to the stowed `config-macos/simslim/profile.json` and starts the Homebrew service, which runs `simslim watch` at login. It slims every simulator, including new and erased ones and Xcode's parallel-testing clones. Nothing on the Mac itself is turned off.

The profile's `keep` list holds the services that stay on: widgets and Live Activities, App Shortcuts, Spotlight, StoreKit, push, iCloud key-value sync and Calendar. Everything else simslim manages is off, including Contacts, Photos, Health, Siri and universal links.

- An app feature fails only in the simulator: `simslim doctor <udid> --requires <feature>` (`simslim doctor --list` for the names) shows whether its services are off.
- Turn one on until the next boot: `simslim enable <udid> photos`. To keep it on, add its category to `except` or its label to `keep` in the profile (`simslim profiles <id>` lists the labels), then run `brew services restart simslim`. The service only ever turns services off, so also run `simslim on <udid> --profile ~/.config/simslim/profile.json` on existing simulators, which may reboot them.
- Back to stock: `brew services stop simslim`, then `simslim off <udid>` for each simulator.
- `simslim list` shows each simulator's state and `simslim measure <udid>` its memory. The log is `$(brew --prefix)/var/log/simslim.log`.

## Doctor

`make doctor` on macOS also checks the Brewfile, system tooling (including the simslim service), macOS defaults drift, the Rust install, security (FileVault, SIP, Gatekeeper, auto-login, the guest account, AirDrop contacts only, wake for network access, Remote Management, the firewall signed-software allowlist, sharing, update checks), Filesystems (FUSE-T and Omnimount), Spotlight (indexing, the `Campo` feature flag, Apple Intelligence opt-in, CoreSpotlight receivers and clipboard history), Microsoft Office (content-analysis opt-out and manual AutoUpdate), background agents (the telemetry and Apple Intelligence groups, plus third-party items whose program is missing), and Storage (large regenerable hogs: DerivedData, device support, aerial wallpapers, iOS/iPad update files, unavailable simulators, Time Machine local snapshots, the Homebrew cache, temp folders). The last two sections only report. `topgrade` runs the Spotlight and background agent sections (`doctor.sh --only agents`), so agents that come back after a macOS update show up there. In CI only `--only stow` runs: FileVault is off on a hosted runner and the Brewfile commands aren't installed.

## Toolchains

- **Homebrew**: Mac App Store apps need a signed-in account.
- **JavaScript**: pnpm's global binaries go in `$PNPM_HOME/bin`; formatters and linters stay project-local. `PNPM_CONFIG_MANAGE_PACKAGE_MANAGER_VERSIONS=false` makes the shell always run Homebrew's pnpm, instead of downloading the version a project's `packageManager` field pins.
- **Rust**: Homebrew's `rustup` is the only Rust install. Brew installs and upgrades rustup itself (its build can't self-update), and rustup manages the toolchains, so `rust-toolchain.toml` pins and extra targets work. The formula is keg-only and stays unlinked: its proxies in `$(brew --prefix)/opt/rustup/bin` go on `PATH` ahead of `~/.cargo/bin` in every shell. Don't also install the `rust` formula or a rustup.rs copy; `make doctor` fails if either is present. Toolchains live in rustup's default `~/.rustup` so GUI apps find them too. `macos.sh` offers the stable toolchain, and topgrade updates it.
- **Python**: `uv` is the only Python provider: it manages versions, environments and tools, and `macos.sh` installs uv's 3.12 as the default `python3` (symlinks in `~/.local/bin`, which leads `PATH`), so plain `python3` is uv's even though Homebrew Pythons arrive as other formulae's dependencies. Homebrew also provides `ruff`.
- **Keg-only formulae**: `rc.d/20-path.zsh` adds `curl`, Ruby, `flex`, `bison` and the unprefixed GNU tools (`make`, coreutils, findutils, `sed`, `tar`, `grep`, `awk`) just ahead of Homebrew's bin, in interactive shells only. They stay out of `.zshenv` because some builds (GMP) break with GNU tools, so builds started from IDEs and git hooks get the BSD ones; a build run from the prompt still sees GNU. LLVM stays off `PATH` so `clang` is Apple's; only `dlltool` is linked into `~/.local/bin`.
- **Updates** go through `topgrade`. Its brew step updates apps and runtimes, including self-updating casks (`greedy_cask`), since Ghostty, Tailscale and Office have their own updaters turned off. Topgrade handles the rest: tldr pages, editor and `gh` extensions, global skills, git repos, macOS and firmware.
- **Xcode** is installed separately so any build works (stable, beta or a direct download). `macos.sh` runs its first-launch setup.
