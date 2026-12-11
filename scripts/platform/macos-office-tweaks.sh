#!/usr/bin/env bash
# Disable Microsoft AutoUpdate for Office and Teams so topgrade handles updates,
# and opt Office out of analyzing content.

set -euo pipefail

source "$(dirname -- "${BASH_SOURCE[0]}")/../lib/paths.sh"
source "$DOTFILES_ROOT/scripts/lib/ui.sh"
source "$DOTFILES_ROOT/scripts/lib/platform.sh"
source "$DOTFILES_ROOT/scripts/lib/macos-defaults.sh"

MAU_AGENTS=(
    com.microsoft.update.agent.plist
    com.microsoft.autoupdate.helper.plist
    com.microsoft.autoupdate.helpertool.plist
)
readonly MAU_AGENTS

# Print the MAU defaults, one row per line: key|type|value.
mau_prefs_rows() {
    printf '%s\n' \
        "HowToCheck|string|Manual" \
        "StartDaemonOnAppLaunch|bool|false" \
        "EnableCheckForUpdatesButton|bool|false" \
        "DisableInsiderCheckbox|bool|true" \
        "ChannelName|string|Current"
}

mau_prefs_applied() {
    local key type value have

    while IFS='|' read -r key type value; do
        have="$(defaults read com.microsoft.autoupdate2 "$key" 2>/dev/null)" || return 1
        macos_defaults_equal "$type" "$value" "$have" || return 1
    done < <(mau_prefs_rows)
}

mau_agents_removed() {
    local name=""

    for name in "${MAU_AGENTS[@]}"; do
        [[ ! -e "$HOME/Library/LaunchAgents/$name" ]] || return 1
        [[ ! -e "/Library/LaunchAgents/$name" ]] || return 1
        [[ ! -e "/Library/LaunchDaemons/$name" ]] || return 1
    done
}

mau_tweaks_applied() {
    mau_prefs_applied && mau_agents_removed
}

# Office itself, as opposed to its updater: opt out of Office experiences
# analyzing content.
office_prefs_rows() {
    printf '%s\n' \
        "OfficeExperiencesAnalyzingContentPreference|bool|false"
}

office_prefs_applied() {
    local key type value have

    while IFS='|' read -r key type value; do
        have="$(defaults read com.microsoft.office "$key" 2>/dev/null)" || return 1
        macos_defaults_equal "$type" "$value" "$have" || return 1
    done < <(office_prefs_rows)
}

office_tweaks_applied() {
    mau_tweaks_applied && office_prefs_applied
}

# Unload one launchd plist from launchd domain $1, then delete the file.
# Agents in /Library/LaunchAgents load into each user's gui/<uid> domain, not
# system, so only /Library/LaunchDaemons uses the system domain. Files under
# /Library are root-owned whichever domain loaded them.
remove_launchd_plist() {
    local domain="$1" plist="$2"
    [[ -e "$plist" ]] || return 0

    if [[ "$domain" == "system" ]]; then
        sudo launchctl bootout system "$plist" 2>/dev/null || true
    else
        launchctl bootout "$domain" "$plist" 2>/dev/null || true
    fi

    if [[ "$plist" == /Library/* ]]; then
        sudo chflags noschg "$plist" 2>/dev/null || true
        sudo rm -f -- "$plist"
    else
        chflags nouchg "$plist" 2>/dev/null || true
        rm -f -- "$plist"
    fi
}

apply_mau_prefs() {
    local key type value

    info "Applying MAU no-auto-update user-domain preferences..."

    while IFS='|' read -r key type value; do
        defaults write com.microsoft.autoupdate2 "$key" "-$type" "$value"
    done < <(mau_prefs_rows)

    success "MAU preferences applied"
}

# Remove Microsoft AutoUpdate agents from user and system domains.
remove_microsoft_autoupdate() {
    local uid="" name=""
    uid="$(id -u)"

    info "Removing Microsoft AutoUpdate (MAU) LaunchAgents..."

    for name in "${MAU_AGENTS[@]}"; do
        remove_launchd_plist "gui/$uid" "$HOME/Library/LaunchAgents/$name"
        remove_launchd_plist "gui/$uid" "/Library/LaunchAgents/$name"
        remove_launchd_plist "system" "/Library/LaunchDaemons/$name"
    done

    success "MAU LaunchAgents removed"
}

apply_office_prefs() {
    local key type value

    info "Applying Office preferences..."

    while IFS='|' read -r key type value; do
        defaults write com.microsoft.office "$key" "-$type" "$value"
    done < <(office_prefs_rows)

    success "Office preferences applied"
}

apply_office_tweaks() {
    # Preferences first, so an interrupted run still leaves the updater disabled.
    mau_prefs_applied || apply_mau_prefs
    office_prefs_applied || apply_office_prefs
    mau_agents_removed || remove_microsoft_autoupdate

    if ! office_tweaks_applied; then
        error "Microsoft tweaks did not stick after the change"
        return 1
    fi

    success "Microsoft tweaks complete"
}

main() {
    require_platform macos

    info "Microsoft tweaks (Office / Teams)"

    offer_if_missing "Apply Microsoft tweaks now?" office_tweaks_applied apply_office_tweaks "Microsoft tweaks already applied"
}

main "$@"
