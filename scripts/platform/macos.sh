#!/usr/bin/env bash
# Optional macOS setup.

set -euo pipefail

source "$(dirname -- "${BASH_SOURCE[0]}")/../lib/paths.sh"
source "$DOTFILES_ROOT/scripts/lib/ui.sh"
source "$DOTFILES_ROOT/scripts/lib/platform.sh"
source "$DOTFILES_ROOT/scripts/lib/macos-state.sh"
source "$DOTFILES_ROOT/scripts/lib/macos-defaults.sh"

ASSETS_DIR="$DOTFILES_ROOT/assets/macos"
[[ -n "${MACOS_COMPUTER_NAME:-}" ]] || MACOS_COMPUTER_NAME="Gabor's MacBook Pro"
MACOS_HOST_NAME="${MACOS_HOST_NAME:-Gabors-MacBook-Pro}"
PMSET_BATT_SLEEP=60
PMSET_BATT_DISPLAYSLEEP=15
PMSET_AC_SLEEP=0
PMSET_AC_DISPLAYSLEEP=60
PMSET_POWERNAP=0
PMSET_WAKE_NETWORK=0
readonly ASSETS_DIR MACOS_COMPUTER_NAME MACOS_HOST_NAME
readonly PMSET_BATT_SLEEP PMSET_BATT_DISPLAYSLEEP PMSET_AC_SLEEP PMSET_AC_DISPLAYSLEEP PMSET_POWERNAP PMSET_WAKE_NETWORK

# True when Rosetta's auto-update package is installed.
rosetta_installed() {
    pkgutil --pkg-info=com.apple.pkg.RosettaUpdateAuto >/dev/null 2>&1
}

install_rosetta() {
    info "Installing Rosetta..."
    softwareupdate --install-rosetta --agree-to-license || return 1
    success "Rosetta installed"
}

# Keep ComputerName friendly for the UI and HostName/LocalHostName RFC-valid so
# tools that embed $HOST in URIs (like Ghostty's OSC 7 cwd reporting) work.
computer_name_configured() {
    [[ "$(scutil --get ComputerName 2>/dev/null)" == "$MACOS_COMPUTER_NAME" ]] &&
        [[ "$(scutil --get LocalHostName 2>/dev/null)" == "$MACOS_HOST_NAME" ]] &&
        [[ "$(scutil --get HostName 2>/dev/null)" == "$MACOS_HOST_NAME" ]]
}

configure_computer_name() {
    info "Setting computer name..."
    sudo -v
    sudo scutil --set ComputerName "$MACOS_COMPUTER_NAME"
    sudo scutil --set LocalHostName "$MACOS_HOST_NAME"
    sudo scutil --set HostName "$MACOS_HOST_NAME"
    success "Computer name set: $MACOS_COMPUTER_NAME ($MACOS_HOST_NAME)"
}

# Write the rows of lib/macos-defaults.sh that differ, then read them back.
# offer_if_missing skips this step, and so any UI restarts, when nothing differs.
apply_macos_defaults() {
    local scope domain key type value have
    local failed=0 spaces=0 keyboard=0
    local restart_finder=0 restart_dock=0 restart_ui=0

    info "Applying macOS defaults..."

    # Keep going past a domain macOS refuses and report it at the end.
    while IFS='|' read -r scope domain key type value have; do
        info "$domain $key: $have -> $value"
        if ! macos_defaults_write "$scope" "$domain" "$key" "$type" "$value"; then
            warn "Could not write $domain $key"
            failed=1
            continue
        fi
        case "$domain" in
            com.apple.finder | com.apple.desktopservices)
                restart_finder=1
                ;;
            com.apple.dock | com.apple.spaces)
                restart_dock=1
                ;;
            com.apple.screencapture | com.apple.Siri | com.apple.assistant.support | com.apple.WindowManager)
                restart_ui=1
                ;;
            NSGlobalDomain)
                restart_finder=1
                restart_dock=1
                restart_ui=1
                ;;
        esac
        case "$key" in
            spans-displays)
                spaces=1
                ;;
            KeyRepeat | InitialKeyRepeat | AppleKeyboardUIMode)
                keyboard=1
                ;;
        esac
    done < <(macos_defaults_drift)

    ((restart_finder)) && { killall Finder 2>/dev/null || true; }
    ((restart_dock)) && { killall Dock 2>/dev/null || true; }
    ((restart_ui)) && {
        killall SystemUIServer 2>/dev/null || true
        killall WindowManager 2>/dev/null || true
    }

    while IFS='|' read -r scope domain key type value have; do
        error "$domain $key is still $have, expected $value"
        failed=1
    done < <(macos_defaults_drift)

    ((failed == 0)) || return 1

    success "macOS defaults applied"
    if ((spaces)); then
        info "Separate Spaces per display takes effect after the next log out"
    fi
    if ((keyboard)); then
        info "Keyboard repeat and navigation changes take full effect after restarting apps or logging out"
    fi
}

# Desktops have no battery, and `pmset -b` fails there.
has_battery() {
    grep -q InternalBattery <<<"$(pmset -g batt 2>/dev/null)"
}

# Print the value of key $2 under section $1 ("Battery Power" or "AC Power")
# from `pmset -g custom` output $3.
pmset_value() {
    local section="$1" key="$2" custom="$3"

    awk -v section="$section:" -v key="$key" '
        $0 == section { in_section = 1; next }
        /^[^[:space:]]/ { in_section = 0 }
        in_section && $1 == key { print $2; found = 1; exit }
        END { exit !found }
    ' <<<"$custom"
}

power_management_configured() {
    local custom=""

    custom="$(pmset -g custom 2>/dev/null)" || return 1
    if has_battery; then
        [[ "$(pmset_value "Battery Power" sleep "$custom")" == "$PMSET_BATT_SLEEP" ]] || return 1
        [[ "$(pmset_value "Battery Power" displaysleep "$custom")" == "$PMSET_BATT_DISPLAYSLEEP" ]] || return 1
        [[ "$(pmset_value "Battery Power" powernap "$custom")" == "$PMSET_POWERNAP" ]] || return 1
        [[ "$(pmset_value "Battery Power" womp "$custom")" == "$PMSET_WAKE_NETWORK" ]] || return 1
    fi
    [[ "$(pmset_value "AC Power" sleep "$custom")" == "$PMSET_AC_SLEEP" ]] || return 1
    [[ "$(pmset_value "AC Power" displaysleep "$custom")" == "$PMSET_AC_DISPLAYSLEEP" ]] || return 1
    [[ "$(pmset_value "AC Power" powernap "$custom")" == "$PMSET_POWERNAP" ]] || return 1
    [[ "$(pmset_value "AC Power" womp "$custom")" == "$PMSET_WAKE_NETWORK" ]]
}

configure_power_management() {
    info "Configuring power management..."

    sudo -v
    if has_battery; then
        sudo pmset -b sleep "$PMSET_BATT_SLEEP" displaysleep "$PMSET_BATT_DISPLAYSLEEP"
    fi
    sudo pmset -c sleep "$PMSET_AC_SLEEP" displaysleep "$PMSET_AC_DISPLAYSLEEP"
    sudo pmset -a powernap "$PMSET_POWERNAP"
    # Nothing wakes this Mac from the network to reach shared files.
    sudo pmset -a womp "$PMSET_WAKE_NETWORK"

    if ! power_management_configured; then
        error "Power management settings did not stick after the change"
        return 1
    fi

    success "Power management configured"
}

library_folder_visible() {
    # Only BSD find has -flags. The interactive PATH puts GNU find first, which
    # rejects it and prints nothing, so call the system one by path.
    [[ -z "$(/usr/bin/find "$HOME/Library" -maxdepth 0 -flags +hidden 2>/dev/null)" ]]
}

unhide_library_folder() {
    info "Unhiding $HOME/Library..."
    chflags nohidden "$HOME/Library"
    success "$HOME/Library is visible in Finder"
}

keyboard_layout_installed() {
    local target="$HOME/Library/Keyboard Layouts/Hungarian_Win.keylayout"
    [[ -f "$target" ]] && cmp -s "$ASSETS_DIR/hungarian-win.keylayout" "$target"
}

install_keyboard_layout() {
    info "Installing Hungarian keyboard layout..."
    mkdir -p "$HOME/Library/Keyboard Layouts"
    cp -- "$ASSETS_DIR/hungarian-win.keylayout" "$HOME/Library/Keyboard Layouts/Hungarian_Win.keylayout"
    success "Keyboard layout installed"
}

enable_touch_id_sudo() {
    local sudo_local="/etc/pam.d/sudo_local"
    local template="/etc/pam.d/sudo_local.template"
    local tmp=""

    # sudo_local survives macOS updates; edits to /etc/pam.d/sudo don't.
    if [[ ! -f "$sudo_local" && ! -f "$template" ]]; then
        warn "$template not found; needs macOS 14 or newer"
        return 1
    fi

    info "Enabling Touch ID for sudo..."
    sudo -v

    if [[ -f "$sudo_local" ]]; then
        # Preserve any existing local PAM entries (e.g. pam_reattach or smartcard).
        tmp="$(mktemp "${TMPDIR:-/tmp}/sudo_local.XXXXXX")" || return 1
        # shellcheck disable=SC2064 # expand the path now; the trap may run after return
        trap "rm -f -- $(printf '%q' "$tmp")" EXIT
        if grep -qE '^#[[:space:]]*auth[^#]*pam_tid\.so' "$sudo_local"; then
            sed -E 's/^#[[:space:]]*(auth[^#]*pam_tid\.so.*)/\1/' "$sudo_local" >"$tmp"
        else
            cat -- "$sudo_local" >"$tmp"
            printf 'auth       sufficient     pam_tid.so\n' >>"$tmp"
        fi
        sudo install -m 444 -o root -g wheel -- "$tmp" "$sudo_local"
        rm -f -- "$tmp"
        trap - EXIT
    else
        # Uncomment only the pam_tid line; the template may contain other #auth
        # lines (smartcard, etc.) that must stay disabled.
        sed -E 's/^#[[:space:]]*(auth[^#]*pam_tid\.so.*)/\1/' "$template" | sudo tee "$sudo_local" >/dev/null
        sudo chmod 444 "$sudo_local"
    fi

    if ! macos_touch_id_sudo_enabled; then
        error "Touch ID for sudo still reports disabled after the change"
        return 1
    fi

    success "Touch ID for sudo enabled"
}

# Decode a file:// URL from `dockutil --list` into a local filesystem path.
dock_url_to_path() {
    local url="$1"

    url="${url#file://}"
    url="${url%/}"
    url="${url//\\/\\\\}"
    url="${url//%/\\x}"
    printf '%b\n' "$url"
}

# Compare the current Dock against the installed DOCK_APPS plus ~/Downloads,
# resolving symlinks so /Applications/Safari.app matches its Cryptexes path.
dock_layout_configured() {
    local app="" url="" section="" path="" expected="" actual=""

    for app in "${DOCK_APPS[@]}"; do
        [[ -d "$app" ]] || continue
        expected+="persistentApps"$'\t'"$(realpath "$app")"$'\n'
    done
    if [[ -d "$HOME/Downloads" ]]; then
        expected+="persistentOthers"$'\t'"$(realpath "$HOME/Downloads")"$'\n'
    fi

    while IFS=$'\t' read -r _ url section _; do
        [[ -n "$url" ]] || continue
        path="$(dock_url_to_path "$url")"
        if [[ -e "$path" ]]; then
            path="$(realpath "$path")"
        fi
        actual+="$section"$'\t'"$path"$'\n'
    done < <(dockutil --list 2>/dev/null)

    [[ "$actual" == "$expected" ]]
}

configure_dock() {
    info "Applying Dock layout..."

    local app
    # Fails on an already empty Dock, which is fine.
    dockutil --no-restart --remove all >/dev/null 2>&1 || true

    for app in "${DOCK_APPS[@]}"; do
        if [[ ! -d "$app" ]]; then
            warn "Not installed, skipping in Dock: $app"
            continue
        fi
        dockutil --no-restart --add "$app" >/dev/null || warn "Failed to add to Dock: $app"
    done

    # --remove all also removed Downloads, so add it back.
    if [[ -d "$HOME/Downloads" ]]; then
        dockutil --no-restart --add "$HOME/Downloads" --view auto --display folder --section others >/dev/null || warn "Failed to re-add Downloads to Dock"
    fi

    killall Dock 2>/dev/null || true

    if ! dock_layout_configured; then
        error "Dock layout does not match expected configuration after applying"
        return 1
    fi

    success "Dock layout applied"
}

xcode_first_launch_done() {
    [[ "$(xcode-select -p 2>/dev/null)" == "$XCODE_APP"/* ]] || return 1
    xcodebuild -checkFirstLaunchStatus >/dev/null 2>&1
}

run_xcode_first_launch() {
    info "Running Xcode first-launch setup..."
    sudo -v
    sudo xcode-select -s "$XCODE_APP/Contents/Developer"
    sudo xcodebuild -license accept
    sudo xcodebuild -runFirstLaunch

    success "Xcode first-launch setup complete"
}

# Link the profile first: without it the service turns off every service
# simslim manages, including ones apps under development need.
configure_simslim() {
    local link="$MACOS_BREW_PREFIX/etc/simslim.json"

    if [[ ! -f "$SIMSLIM_PROFILE" ]]; then
        warn "$SIMSLIM_PROFILE is missing; run bootstrap to link the dotfiles first"
        return 1
    fi
    if [[ -e "$link" && ! -L "$link" ]]; then
        warn "$link is a regular file; move it away, then re-run"
        return 1
    fi

    info "Starting the simslim service..."
    ln -sfn "$SIMSLIM_PROFILE" "$link"
    brew services restart simslim
    macos_simslim_configured || return 1
    success "simslim slims every simulator from now on"
}

# mas 7 removed `account`, so report missing apps instead of checking sign-in.
report_missing_app_store_apps() {
    local installed="" id="" name="" missing=()

    has_command mas || return 0
    [[ -f "$DOTFILES_BREWFILE" ]] || return 0

    if ! installed="$(mas list 2>/dev/null | awk '{print $1}')"; then
        warn "Could not list Mac App Store apps; is mas working and signed in?"
        return 0
    fi

    while read -r id name; do
        grep -qx -- "$id" <<<"$installed" && continue
        # Apps installed outside the App Store have no receipt for mas to list.
        [[ -d "/Applications/$name.app" ]] && continue
        missing+=("$name ($id)")
    done < <(sed -n 's/^mas "\([^"]*\)", id: \([0-9]*\).*/\2 \1/p' "$DOTFILES_BREWFILE")

    if ((${#missing[@]} == 0)); then
        info "All Mac App Store apps installed"
        return 0
    fi

    warn "Mac App Store apps not installed: ${missing[*]}"
    info "Sign in to the App Store, then: brew bundle install --file $DOTFILES_BREWFILE"
}

gh_authenticated() {
    gh auth status >/dev/null 2>&1
}

authenticate_gh() {
    # Not `gh auth setup-git`: it would add a second credential helper to the
    # stowed git config.
    info "Authenticating with GitHub..."
    gh auth login

    success "GitHub authentication configured"
}

# Homebrew's rustup is keg-only, so call it by its opt path. main fills
# MACOS_BREW_PREFIX first; it stays empty when brew is missing.
rustup_bin() {
    printf '%s/opt/rustup/bin/rustup\n' "$MACOS_BREW_PREFIX"
}

rustup_stable_toolchain_installed() {
    [[ -n "$MACOS_BREW_PREFIX" && -x "$(rustup_bin)" ]] || return 1
    grep -q '^stable' <<<"$("$(rustup_bin)" default 2>/dev/null)"
}

install_rustup_stable_toolchain() {
    [[ -n "$MACOS_BREW_PREFIX" && -x "$(rustup_bin)" ]] || {
        warn "Homebrew rustup not installed; skipping Rust setup"
        return 1
    }

    info "Installing the stable Rust toolchain..."
    "$(rustup_bin)" default stable
    success "Stable Rust toolchain installed"
}

# uv is the only Python provider. Its default puts python3 in
# ~/.local/bin, ahead of Homebrew pythons that arrive only as other
# formulae's dependencies, so plain `python3` is always uv's.
uv_default_python_installed() {
    [[ "$(readlink "$HOME/.local/bin/python3" 2>/dev/null)" == *"/cpython-3.12-"* ]]
}

install_uv_default_python() {
    command -v uv >/dev/null 2>&1 || {
        warn "uv not installed; skipping Python setup"
        return 1
    }

    info "Installing uv's Python 3.12 as the default python3..."
    uv python install --default 3.12
    success "Default python3 is uv's Python 3.12"
}

# Homebrew llvm names it llvm-dlltool, but Wine's build looks for `dlltool`.
llvm_dlltool_src() {
    printf '%s/opt/llvm/bin/llvm-dlltool\n' "$MACOS_BREW_PREFIX"
}

llvm_dlltool_linked() {
    [[ -n "$MACOS_BREW_PREFIX" && -x "$(llvm_dlltool_src)" ]] || return 1
    [[ "$(readlink "$HOME/.local/bin/dlltool" 2>/dev/null)" == "$(llvm_dlltool_src)" ]]
}

link_llvm_dlltool() {
    local src=""

    src="$(llvm_dlltool_src)"
    [[ -n "$MACOS_BREW_PREFIX" && -x "$src" ]] || {
        warn "Homebrew llvm not installed; skipping dlltool symlink"
        return 1
    }

    mkdir -p -- "$HOME/.local/bin"
    ln -sf -- "$src" "$HOME/.local/bin/dlltool"
    success "Symlinked $HOME/.local/bin/dlltool -> $src"
}

main() {
    require_platform macos

    info "macOS setup"

    ensure_xcode_cli_tools

    # Fill the brew prefix cache here, in the parent shell; offered actions run
    # in subshells. Brew may be absent, which later steps handle themselves.
    macos_brew_prefix || true

    # Do this first so every later sudo prompt can use Touch ID.
    offer_if_missing "Enable Touch ID for sudo?" macos_touch_id_sudo_enabled enable_touch_id_sudo "Touch ID for sudo already enabled"

    offer_if_missing "Set computer name to '$MACOS_COMPUTER_NAME' ($MACOS_HOST_NAME)?" computer_name_configured configure_computer_name "Computer name already set: $MACOS_COMPUTER_NAME ($MACOS_HOST_NAME)"

    if macos_apple_silicon; then
        offer_if_missing "Install Rosetta?" rosetta_installed install_rosetta "Rosetta already installed"
    else
        info "Not Apple Silicon; skipping Rosetta"
    fi

    offer_if_missing "Apply macOS defaults?" macos_defaults_applied apply_macos_defaults "macOS defaults already applied"
    offer_if_missing "Configure power management?" power_management_configured configure_power_management "Power management already configured"
    require_command dockutil "the Dock layout" && offer_if_missing "Apply the Dock layout?" dock_layout_configured configure_dock "Dock layout already applied"

    offer_if_missing "Unhide the user Library folder in Finder?" library_folder_visible unhide_library_folder "User Library folder already visible"
    offer_if_missing "Install the custom Hungarian keyboard layout?" keyboard_layout_installed install_keyboard_layout "Custom Hungarian keyboard layout already installed"
    if [[ -n "$MACOS_BREW_PREFIX" && -x "$(llvm_dlltool_src)" ]]; then
        offer_if_missing "Symlink LLVM dlltool into $HOME/.local/bin for Wine builds?" llvm_dlltool_linked link_llvm_dlltool "LLVM dlltool symlink already in place"
    else
        info "Homebrew llvm not installed; skipping dlltool symlink"
    fi
    # Each sub-script asks for confirmation itself and can also run alone.
    "$DOTFILES_ROOT/scripts/platform/macos-spotlight.sh" || warn "Spotlight setup did not complete"
    "$DOTFILES_ROOT/scripts/platform/macos-omnimount.sh" || warn "Omnimount setup did not complete"

    report_missing_app_store_apps

    if [[ -d "$XCODE_APP" ]]; then
        offer_if_missing "Run Xcode first-launch setup (license, components, xcode-select)?" xcode_first_launch_done run_xcode_first_launch "No pending Xcode first-launch setup"
    else
        info "Xcode not installed; skipping first-launch setup"
    fi

    # The service drives simulators through simctl, which needs full Xcode.
    if ! macos_full_xcode_installed; then
        info "Full Xcode not available; skipping simslim"
    elif [[ -n "$MACOS_BREW_PREFIX" ]] && require_command simslim "simulator slimming"; then
        offer_if_missing "Slim every iOS simulator in the background with simslim?" macos_simslim_configured configure_simslim "simslim service already running"
    fi

    require_command gh "GitHub authentication" && offer_if_missing "Authenticate the GitHub CLI?" gh_authenticated authenticate_gh "GitHub CLI already authenticated"

    if [[ -n "$MACOS_BREW_PREFIX" && -x "$(rustup_bin)" ]]; then
        offer_if_missing "Install the stable Rust toolchain?" rustup_stable_toolchain_installed install_rustup_stable_toolchain "Stable Rust toolchain already installed"
    else
        info "Homebrew rustup not installed; skipping Rust setup"
    fi

    require_command uv "the default Python" && offer_if_missing "Set uv's Python 3.12 as the default python3?" uv_default_python_installed install_uv_default_python "Default python3 is already uv's"

    # Both scripts ask for confirmation themselves.
    "$DOTFILES_ROOT/scripts/platform/macos-hardening.sh" || warn "macOS hardening did not complete"
    "$DOTFILES_ROOT/scripts/platform/macos-office-tweaks.sh" || warn "Microsoft tweaks did not complete"

    success "macOS setup complete"
}

main "$@"
