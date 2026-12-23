#!/usr/bin/env bash
# Check that a bootstrapped machine is in the expected state. It only reports,
# never fixes, and exits non-zero on any failure, so it works as a smoke test.
# CI runs it with macOS /bin/bash, so keep it bash 3.2 compatible.
#
#   doctor.sh              every check for this platform
#   doctor.sh --only stow  only the stow links (what CI asserts)
#   doctor.sh --only agents  only Spotlight and background agents (macOS;
#                            topgrade runs it, see config/topgrade.toml)

# Deliberately no -e: every check must run so the summary counts all results.
set -uo pipefail

source "$(dirname -- "${BASH_SOURCE[0]}")/lib/paths.sh"
source "$DOTFILES_ROOT/scripts/lib/ui.sh"
source "$DOTFILES_ROOT/scripts/lib/platform.sh"
source "$DOTFILES_ROOT/scripts/lib/cli-tools.sh"
if is_macos; then
    source "$DOTFILES_ROOT/scripts/lib/macos-state.sh"
    source "$DOTFILES_ROOT/scripts/lib/macos-defaults.sh"
fi

# Required by bootstrap on every platform.
CORE_COMMANDS=(git stow zsh)
# The CLI tools table: installed by the Brewfile on macOS, optional on Linux.
# "a|b" accepts either name, e.g. Debian's fdfind and Fedora's rustup-init.
WORKSTATION_COMMANDS=()
while IFS= read -r command_name; do
    WORKSTATION_COMMANDS+=("$command_name")
done < <(cli_tool_commands)
unset command_name
MACOS_COMMANDS=(brew dockutil gh mas topgrade)

ONLY=""

# Print the first name in "a|b" that is on PATH; fail if none is.
find_command() {
    local name names=()

    IFS='|' read -r -a names <<<"$1"
    for name in "${names[@]}"; do
        if has_command "$name"; then
            printf '%s\n' "$name"
            return 0
        fi
    done
    return 1
}

# Run "$@" discarding all output; report only success/failure.
quietly() {
    "$@" >/dev/null 2>&1
}

# Run a check ("$@" after the first three args) and record pass/fail via reporter.
verify() {
    local ok="$1" bad="$2" reporter="$3"
    shift 3

    if "$@"; then
        pass "$ok"
    else
        "$reporter" "$bad"
    fi
}

check_stow_links() {
    local repo_file target package rest resolved missing=0
    local packages=() targets=() i listing=""

    section "Stow symlinks"

    while IFS=$'\t' read -r package target; do
        packages+=("$package")
        targets+=("$target")
    done < <(stow_package_targets)

    # An empty list would pass vacuously, so a git failure (its error is left
    # on stderr) or no files at all is a failure.
    if ! listing="$(git -C "$DOTFILES_ROOT" ls-files --cached --others --exclude-standard -- "${packages[@]}" | sort -u)"; then
        fail "git ls-files failed; cannot list the managed files"
        return 0
    fi
    if [[ -z "$listing" ]]; then
        fail "git ls-files found no managed files in ${packages[*]}"
        return 0
    fi

    while IFS= read -r repo_file; do
        # Check the working tree as it is: skip tracked files removed by an
        # uncommitted rename, and include their untracked replacements.
        [[ -e "$DOTFILES_ROOT/$repo_file" || -L "$DOTFILES_ROOT/$repo_file" ]] || continue

        package="${repo_file%%/*}"
        rest="${repo_file#*/}"
        target=""
        for i in "${!packages[@]}"; do
            if [[ "${packages[i]}" == "$package" ]]; then
                target="${targets[i]}/$rest"
                break
            fi
        done
        [[ -n "$target" ]] || continue

        if [[ ! -e "$target" ]]; then
            fail "missing: $target"
            missing=1
            continue
        fi

        # Bootstrap links files individually (--no-folding), but resolve the
        # whole path anyway in case an older checkout used directory folding.
        # Some managed files are symlinks to a shared file in the repo (the
        # agent rules), so resolve the repo side too.
        resolved="$(realpath "$target")"
        if [[ "$resolved" != "$(realpath "$DOTFILES_ROOT/$repo_file")" ]]; then
            fail "does not resolve into this repo: $target -> $resolved"
            missing=1
        fi
    done <<<"$listing"

    if ((missing == 0)); then
        pass "all managed files in ${packages[*]} are linked"
    fi
}

check_runtime_directories() {
    local dir

    section "Directories"

    while IFS= read -r dir; do
        verify "exists: $dir" "missing: $dir" fail test -d "$dir"
    done < <(runtime_directories)
}

check_directory_permissions() {
    local dir="$HOME/.ssh" mode

    section "Private directory permissions"

    if [[ ! -d "$dir" ]]; then
        soft_warn "not present: $dir"
        return
    fi

    # GNU and BSD stat take different flags. Try GNU first, then BSD (macOS).
    mode="$(stat -c '%a' "$dir" 2>/dev/null)" || mode="$(stat -f '%Lp' "$dir" 2>/dev/null)"
    verify "0700: $dir" "expected 0700, found 0$mode: $dir" fail test "$mode" = "700"
}

check_commands() {
    local command_name found

    section "Commands"

    for command_name in "${CORE_COMMANDS[@]}"; do
        verify "found: $command_name" "not on PATH: $command_name" fail has_command "$command_name"
    done

    for command_name in "${WORKSTATION_COMMANDS[@]}"; do
        if found="$(find_command "$command_name")"; then
            if [[ "$found" == "${command_name%%|*}" ]]; then
                pass "found: $found"
            else
                pass "found: ${command_name%%|*} (as $found)"
            fi
        elif is_macos; then
            fail "not on PATH: ${command_name//|/ or }"
        else
            soft_warn "not on PATH: ${command_name//|/ or } (optional on Linux)"
        fi
    done

    is_macos || return 0

    for command_name in "${MACOS_COMMANDS[@]}"; do
        verify "found: $command_name" "not on PATH: $command_name" fail has_command "$command_name"
    done
}

check_shell() {
    local current_shell="" reporter=fail

    section "Shell"

    # CI runners log in with bash and can't change it, so only warn there.
    [[ -n "${CI:-}" ]] && reporter=soft_warn

    current_shell="$(login_shell_name)"
    verify "login shell is zsh" "login shell is ${current_shell:-unset}, expected zsh" \
        "$reporter" test "$current_shell" = "zsh"
    verify "zshrc readable at $HOME/.config/zsh/.zshrc" "no readable zshrc at $HOME/.config/zsh/.zshrc" \
        fail test -r "$HOME/.config/zsh/.zshrc"
}

check_brewfile() {
    section "Brewfile"

    if ! has_command brew; then
        fail "brew not on PATH"
        return 0
    fi

    verify "all Brewfile entries installed" \
        "Brewfile has unsatisfied entries; see: brew bundle check --file Brewfile --verbose" \
        soft_warn quietly brew bundle check --file "$DOTFILES_BREWFILE"
}

check_macos_tooling() {
    section "macOS tooling"

    verify "Touch ID for sudo enabled" "Touch ID for sudo not enabled (run scripts/platform/macos.sh)" \
        soft_warn macos_touch_id_sudo_enabled
    verify "Xcode Command Line Tools installed" "Xcode Command Line Tools missing" \
        fail macos_xcode_cli_tools_installed
    verify "full Xcode installation available" "full Xcode installation not available" \
        soft_warn macos_full_xcode_installed
    verify "GitHub CLI authenticated" "GitHub CLI not authenticated (run: gh auth login)" \
        soft_warn quietly gh auth status

    if has_command simslim && macos_brew_prefix; then
        verify "simslim service running with the tracked profile" \
            "simslim service not running with the tracked profile (run scripts/platform/macos.sh)" \
            soft_warn macos_simslim_configured
    fi
}

# Report every row of lib/macos-defaults.sh that differs from this machine.
check_macos_defaults() {
    local scope domain key type value have clean=1

    section "macOS defaults"

    while IFS='|' read -r scope domain key type value have; do
        soft_warn "$domain $key is $have, expected $value (run scripts/platform/macos.sh)"
        clean=0
    done < <(macos_defaults_drift)

    ((clean)) && pass "all $(macos_defaults_rows | wc -l | tr -d ' ') macOS defaults match"
    return 0
}

# Homebrew's rustup is the only Rust install: its proxies must be what cargo
# and rustc resolve to, and neither the `rust` formula nor a rustup.rs install
# may sit beside it.
check_macos_rust() {
    local proxies="" name resolved

    section "Rust"

    macos_brew_prefix || {
        fail "Homebrew prefix unavailable; cannot check Rust"
        return 0
    }
    proxies="$MACOS_BREW_PREFIX/opt/rustup/bin"
    if [[ ! -x "$proxies/rustup" ]]; then
        fail "Homebrew rustup is not installed (brew install rustup)"
        return 0
    fi

    for name in rustup cargo rustc; do
        resolved="$(command -v "$name" 2>/dev/null)" || resolved=""
        verify "$name resolves to Homebrew rustup" \
            "$name resolves to ${resolved:-nothing}, expected $proxies/$name" \
            fail test "$resolved" = "$proxies/$name"
    done

    if [[ -d "$MACOS_BREW_PREFIX/Cellar/rust" ]]; then
        fail "Homebrew rust formula installed beside rustup (brew uninstall rust)"
    else
        pass "Homebrew rust formula not installed"
    fi
    # A rustup.rs install puts rustup and its proxies in ~/.cargo/bin.
    if [[ -e "$HOME/.cargo/bin/rustup" || -e "$HOME/.cargo/bin/cargo" ]]; then
        fail "rustup.rs install found in ~/.cargo/bin (run: ~/.cargo/bin/rustup self uninstall)"
    else
        pass "no rustup.rs install in ~/.cargo/bin"
    fi
    if [[ -L "$MACOS_BREW_PREFIX/bin/rustup" ]]; then
        soft_warn "keg-only rustup is linked into $MACOS_BREW_PREFIX/bin (brew unlink rustup)"
    else
        pass "keg-only rustup is not linked"
    fi

    verify "rustup has a default toolchain" \
        "rustup has no default toolchain (run scripts/platform/macos.sh)" \
        soft_warn quietly "$proxies/rustup" default
}

# Report only. macos-hardening.sh can fix most of these; SIP can only be
# changed from Recovery, and sharing from System Settings > General > Sharing.
check_macos_security() {
    local label="" check=""

    section "macOS security"

    verify "FileVault enabled" "FileVault is off (run scripts/platform/macos-hardening.sh)" \
        fail macos_filevault_enabled
    verify "System Integrity Protection enabled" "SIP is disabled or customized (re-enable from Recovery: csrutil enable)" \
        fail macos_sip_enabled
    verify "Gatekeeper assessments enabled" "Gatekeeper is off (run scripts/platform/macos-hardening.sh)" \
        fail macos_gatekeeper_enabled
    if macos_auto_login_enabled; then
        fail "Automatic login is on (run scripts/platform/macos-hardening.sh)"
    else
        pass "Automatic login is off"
    fi
    verify "Guest account is off" "Guest account is on (run scripts/platform/macos-hardening.sh)" \
        fail macos_guest_account_off
    verify "AirDrop is contacts only" "AirDrop is discoverable by everyone nearby (run scripts/platform/macos-hardening.sh)" \
        soft_warn macos_airdrop_contacts_only
    verify "Wake for network access is off" "Wake for network access is on (run scripts/platform/macos.sh)" \
        soft_warn macos_wake_for_network_disabled
    verify "Automatic update checks, downloads and security responses enabled" \
        "Automatic update checks, downloads or security responses are not all on (run scripts/platform/macos-hardening.sh; MDM may manage these)" \
        soft_warn macos_automatic_security_updates_enabled
    if macos_remote_management_active; then
        soft_warn "Remote Management is on (run scripts/platform/macos-hardening.sh, unless IT relies on it)"
    else
        pass "Remote Management is off"
    fi

    if ! macos_firewall_available; then
        soft_warn "socketfilterfw not found; cannot check the firewall"
    elif macos_firewall_enabled; then
        pass "Application firewall enabled"
    elif macos_mdm_managed; then
        # socketfilterfw refuses command-line changes on a managed Mac, so the
        # hardening script can't fix this.
        soft_warn "Application firewall is off and this Mac is MDM-managed; ask IT"
    else
        fail "Application firewall is off (run scripts/platform/macos-hardening.sh)"
    fi

    if macos_firewall_stealth_mode_enabled; then
        pass "Firewall Stealth Mode enabled"
    elif macos_mdm_managed; then
        soft_warn "Firewall Stealth Mode is off or managed by a profile; check System Settings or ask IT"
    else
        soft_warn "Firewall Stealth Mode is off (run scripts/platform/macos-hardening.sh)"
    fi

    if macos_firewall_signed_allowlist_off; then
        pass "Firewall asks before signed software accepts connections"
    elif macos_mdm_managed; then
        soft_warn "Firewall allows signed software automatically; this Mac is MDM-managed, so change it in System Settings or ask IT"
    else
        soft_warn "Firewall allows signed software automatically (run scripts/platform/macos-hardening.sh)"
    fi

    for label in File Printer Internet Media; do
        check="macos_$(printf '%s' "$label" | tr '[:upper:]' '[:lower:]')_sharing_enabled"
        if "$check"; then
            soft_warn "$label Sharing is on (turn it off in System Settings > General > Sharing)"
        else
            pass "$label Sharing is off"
        fi
    done
}

# FUSE-T is in the Brewfile. Omnimount itself is optional; when the app is
# present, the CLI on the Homebrew prefix has to be that app's version and
# fuse2fs has to link FUSE-T rather than macFUSE.
check_macos_filesystems() {
    local fuse2fs="" cli="" app_version="" cli_version="" deps=""

    section "Filesystems"

    if ! has_command brew; then
        fail "brew not on PATH; cannot check FUSE-T"
        return 0
    fi

    if ! macos_fuse_t_cask_installed; then
        fail "FUSE-T cask is not installed (brew install --cask fuse-t)"
    else
        pass "FUSE-T cask installed"
        verify "FUSE-T library installed" \
            "FUSE-T cask is listed but $FUSE_T_LIB is missing; reinstall the cask" \
            fail macos_fuse_t_lib_present
    fi

    if macos_macfuse_present; then
        fail "macFUSE is installed alongside FUSE-T; remove macFUSE"
    else
        pass "macFUSE is not installed"
    fi

    if [[ ! -d "$OMNIMOUNT_APP" ]]; then
        soft_warn "Omnimount.app is not installed (optional; run scripts/platform/macos-omnimount.sh)"
        return 0
    fi
    pass "Omnimount.app is installed"

    macos_brew_prefix || {
        fail "Homebrew prefix unavailable; cannot check the Omnimount CLI"
        return 0
    }
    cli="$MACOS_BREW_PREFIX/bin/omnimount"
    if [[ ! -x "$cli" ]]; then
        fail "Omnimount CLI is missing at $cli"
    else
        app_version="$(macos_omnimount_app_version)" || app_version=""
        cli_version="$(macos_omnimount_cli_version "$cli")" || cli_version=""
        if [[ -n "$app_version" && "$cli_version" == "$app_version" ]]; then
            pass "Omnimount CLI ${cli_version} matches the app"
        else
            fail "Omnimount CLI version (${cli_version:-unknown}) does not match the app (${app_version:-unknown})"
        fi
    fi

    if [[ -x "$OMNIMOUNT_APP/Contents/MacOS/fuse2fs" ]]; then
        fuse2fs="$OMNIMOUNT_APP/Contents/MacOS/fuse2fs"
    else
        fuse2fs="$MACOS_BREW_PREFIX/sbin/fuse2fs"
    fi
    if [[ ! -x "$fuse2fs" ]]; then
        fail "fuse2fs is missing"
        return 0
    fi
    deps="$(otool -L "$fuse2fs" 2>/dev/null)" || deps=""
    # libfuse.2.dylib is macFUSE. libfuse-t and libfuse3 are FUSE-T.
    if [[ "$deps" == *"libfuse-t"* || "$deps" == *"libfuse3"* ]] &&
        [[ ! "$deps" =~ libfuse[.][^[:space:]]*|libosxfuse|macfuse ]]; then
        pass "fuse2fs links FUSE-T"
    else
        fail "fuse2fs at $fuse2fs does not link FUSE-T"
    fi
}

# Reads what Spotlight actually indexed, so it catches exclusions that never
# took effect and items indexed before a path was excluded.
check_macos_spotlight() {
    local path count clean=1

    section "Spotlight"

    # One pass over the index: check every existing exclusion path against
    # every indexed item under $HOME.
    while IFS=$'\t' read -r count path; do
        soft_warn "Spotlight indexes $count items under $path (run scripts/platform/macos-spotlight.sh; if it's already on the Privacy list, rebuild the index: sudo mdutil -E /System/Volumes/Data)"
        clean=0
    done < <(macos_spotlight_indexed_home | macos_spotlight_indexed_exclusions)

    ((clean)) && pass "no excluded dev paths are indexed"
    verify "IntelligenceFlow Campo feature flag disabled" \
        "IntelligenceFlow Campo feature flag not disabled (run scripts/platform/macos-spotlight.sh)" \
        soft_warn macos_spotlight_campo_disabled
    verify "Apple Intelligence opted out" \
        "Apple Intelligence opt-in entries still on (run scripts/platform/macos-spotlight.sh)" \
        soft_warn macos_ai_opted_out
    verify "CoreSpotlight app receivers off" \
        "Apps still donate to CoreSpotlight (run scripts/platform/macos-spotlight.sh)" \
        soft_warn macos_spotlight_receivers_off
    verify "Spotlight clipboard history off" \
        "Spotlight clipboard history still enabled (run scripts/platform/macos-spotlight.sh)" \
        soft_warn macos_spotlight_history_off
    return 0
}

# The prefs scripts/platform/macos-office-tweaks.sh sets. A manual profile
# can pin the same values, which still reads true here.
check_macos_office() {
    local have=""

    section "Microsoft Office"

    have="$(defaults read com.microsoft.office OfficeExperiencesAnalyzingContentPreference 2>/dev/null)"
    if macos_defaults_equal bool false "$have"; then
        pass "Office content analysis opted out"
    else
        soft_warn "OfficeExperiencesAnalyzingContentPreference is not false (run scripts/platform/macos-office-tweaks.sh)"
    fi

    have="$(defaults read com.microsoft.autoupdate2 HowToCheck 2>/dev/null)"
    verify "Microsoft AutoUpdate checks manually" \
        "Microsoft AutoUpdate HowToCheck is ${have:-unset}, not Manual (run scripts/platform/macos-office-tweaks.sh)" \
        soft_warn test "$have" = "Manual"
}

# The user-agent groups scripts/platform/macos-hardening.sh disables, plus
# third-party background items whose program no longer exists (leftovers of
# uninstalled apps). Report only: on a managed Mac most third-party items
# are work tooling (Citrix, GlobalProtect, Intune) and stay.
check_macos_background_agents() {
    local folder="" file="" label="" program="" count=0 leftover=0 enabled=0

    section "Background agents"

    verify "Telemetry and advertising background agents disabled" \
        "Some telemetry background agents are enabled (run scripts/platform/macos-hardening.sh)" \
        soft_warn macos_agents_disabled "${MACOS_TELEMETRY_AGENTS[@]}"
    enabled="$(macos_agents_enabled_count "${MACOS_AI_AGENTS[@]}")"
    if ((enabled == 0)); then
        pass "Apple Intelligence background agents disabled"
    else
        soft_warn "$enabled of ${#MACOS_AI_AGENTS[@]} Apple Intelligence background agents are enabled, maybe since a macOS update (run: make macos-spotlight)"
    fi

    for folder in "$HOME/Library/LaunchAgents" /Library/LaunchAgents /Library/LaunchDaemons; do
        [[ -d "$folder" ]] || continue
        for file in "$folder"/*.plist; do
            [[ -e "$file" ]] || continue
            label="$(plutil -extract Label raw -o - "$file" 2>/dev/null)" || continue
            case "$label" in
                com.apple.*) continue ;;
            esac
            count=$((count + 1))
            program="$(plutil -extract ProgramArguments.0 raw -o - "$file" 2>/dev/null)" ||
                program="$(plutil -extract Program raw -o - "$file" 2>/dev/null)" || program=""
            if [[ "$program" == /* && ! -e "$program" ]]; then
                soft_warn "leftover background item $label: $program is missing (remove $file or reinstall its app)"
                leftover=1
            fi
        done
    done

    ((leftover == 0)) && pass "all $count third-party background programs are present"
}

# Report one regenerable storage hog when $1 exceeds $2 KiB; true when clean.
# $4 replaces the default advice on how to clear it.
storage_over_threshold() {
    local kib=""

    [[ -d "$1" ]] || return 0
    kib="$(du -sk "$1" 2>/dev/null | awk '{print $1}')"
    [[ "$kib" =~ ^[0-9]+$ ]] || return 0
    ((kib > $2)) || return 0
    soft_warn "$3 is $((kib / 1024)) MiB (${4:-regenerable; run: mo clean})"
    return 1
}

# Regenerable storage the debloat tools clean up, reported only: doctor
# never deletes. Thresholds stay generous so normal caches pass quietly.
check_macos_storage() {
    local clean=1 snapshots="" unavailable="" os=""

    section "Storage"

    storage_over_threshold "$HOME/Library/Developer/Xcode/DerivedData" 5242880 "Xcode DerivedData" || clean=0
    storage_over_threshold "$HOME/Library/Application Support/com.apple.wallpaper/aerials/videos" 1048576 "Aerial wallpaper videos" || clean=0
    storage_over_threshold "$HOME/Library/iTunes/iPhone Software Updates" 1048576 "iPhone software updates" || clean=0
    storage_over_threshold "$HOME/Library/iTunes/iPad Software Updates" 1048576 "iPad software updates" || clean=0

    storage_over_threshold "$HOME/Library/Caches/Homebrew" 2097152 "Homebrew cache" \
        "clear with: brew cleanup --prune=all" || clean=0
    storage_over_threshold /private/tmp 5242880 "/private/tmp" \
        "build and agent leftovers; check that nothing is using them, then delete" || clean=0
    storage_over_threshold "$(getconf DARWIN_USER_TEMP_DIR)" 5242880 "User temp folder" \
        "$(getconf DARWIN_USER_TEMP_DIR); check that nothing is using its files, then delete" || clean=0

    for os in iOS watchOS tvOS visionOS; do
        storage_over_threshold "$HOME/Library/Developer/Xcode/$os DeviceSupport" 2097152 "$os DeviceSupport" || clean=0
    done

    if has_command xcrun; then
        unavailable="$(xcrun simctl list devices unavailable 2>/dev/null | grep -Ec '\([0-9A-Fa-f-]{36}\)' || true)"
        [[ "$unavailable" =~ ^[0-9]+$ ]] && ((unavailable > 0)) && {
            soft_warn "$unavailable unavailable simulator(s) (delete with: xcrun simctl delete unavailable)"
            clean=0
        }
    fi

    # The list also holds com.apple.os.update-* snapshots, which macOS manages
    # itself and deletelocalsnapshots can't remove.
    snapshots="$(tmutil listlocalsnapshots / 2>/dev/null | grep -c '^com\.apple\.TimeMachine\.' || true)"
    [[ "$snapshots" =~ ^[0-9]+$ ]] && ((snapshots > 0)) && {
        soft_warn "$snapshots Time Machine local snapshot(s) (delete with: tmutil deletelocalsnapshots <date>)"
        clean=0
    }

    ((clean)) && pass "no large regenerable storage (DerivedData, device support, aerials, iOS updates, simulators, snapshots, Homebrew cache, temp folders)"
    return 0
}

print_summary() {
    section "Summary"
    printf '  %d passed, %d failed, %d warnings\n\n' "$PASS_COUNT" "$FAIL_COUNT" "$WARN_COUNT"

    if ((FAIL_COUNT > 0)); then
        error "Some checks failed"
        return 1
    fi

    success "All checks passed"
}

usage() {
    cat <<EOF
Usage: ${0##*/} [--only stow|agents]

Check that this machine matches what bootstrap.sh produces. Only reports;
exits non-zero when a check fails.

Options:
  --only stow    Run only the stow link checks
  --only agents  Run only the Spotlight and background agent checks (macOS)
  -h, --help     Show this help text
EOF
}

parse_args() {
    while [[ $# -gt 0 ]]; do
        case "$1" in
            --only)
                case "${2:-}" in
                    stow | agents) ONLY="$2" ;;
                    *)
                        usage >&2
                        exit 2
                        ;;
                esac
                shift
                ;;
            -h | --help)
                usage
                exit 0
                ;;
            *)
                error "Unknown option: $1"
                usage >&2
                exit 2
                ;;
        esac
        shift
    done
}

main() {
    parse_args "$@"

    info "Dotfiles doctor ($DOTFILES_ROOT)"

    if [[ "$ONLY" == "agents" ]]; then
        if is_macos; then
            check_macos_spotlight
            check_macos_background_agents
        fi
        print_summary
        return
    fi

    check_stow_links
    if [[ "$ONLY" == "stow" ]]; then
        print_summary
        return
    fi

    check_runtime_directories
    check_directory_permissions
    check_commands
    check_shell

    if is_macos; then
        check_brewfile
        check_macos_tooling
        check_macos_defaults
        check_macos_rust
        check_macos_filesystems
        check_macos_security
        check_macos_spotlight
        check_macos_office
        check_macos_background_agents
        check_macos_storage
    fi

    print_summary
}

main "$@"
