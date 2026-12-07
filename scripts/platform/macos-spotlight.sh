#!/usr/bin/env bash
# Spotlight tweaks: keep high-churn dev paths out of Spotlight with the Search
# Privacy list, and disable the IntelligenceFlow Campo feature flag to stop
# Spotlight freezes on macOS 27. macos.sh runs this, and it can also run alone.

set -euo pipefail

source "$(dirname -- "${BASH_SOURCE[0]}")/../lib/paths.sh"
source "$DOTFILES_ROOT/scripts/lib/ui.sh"
source "$DOTFILES_ROOT/scripts/lib/platform.sh"
source "$DOTFILES_ROOT/scripts/lib/macos-state.sh"

# Backs System Settings > Spotlight > Search Privacy. Root-only.
MACOS_SPOTLIGHT_CONFIG="/System/Volumes/Data/.Spotlight-V100/VolumeConfiguration.plist"
readonly MACOS_SPOTLIGHT_CONFIG

# Print the Spotlight Privacy list, one path per line. Needs root.
spotlight_privacy_list() {
    local count="" i

    # The key is absent until something has been excluded once.
    count="$(sudo plutil -extract Exclusions raw -o - "$MACOS_SPOTLIGHT_CONFIG" 2>/dev/null)" || return 0
    [[ "$count" =~ ^[0-9]+$ ]] || return 0
    for ((i = 0; i < count; i++)); do
        sudo plutil -extract "Exclusions.$i" raw -o - "$MACOS_SPOTLIGHT_CONFIG"
    done
}

# Print the existing exclusion paths that the Privacy list lacks. Needs root.
spotlight_missing_exclusions() {
    local current="" path

    current="$(spotlight_privacy_list)"
    while IFS= read -r path; do
        [[ -d "$path" ]] || continue
        grep -Fxq -- "$path" <<<"$current" || printf '%s\n' "$path"
    done < <(macos_spotlight_exclusion_paths)
}

# Check the root-only Privacy plist when sudo is already cached; otherwise fall
# back to checking whether Spotlight currently indexes any excluded path (only
# trusting an empty hit list when Spotlight is actually indexing $HOME).
spotlight_exclusions_applied() {
    local indexed=""

    if sudo -n plutil -p "$MACOS_SPOTLIGHT_CONFIG" >/dev/null 2>&1; then
        [[ -z "$(spotlight_missing_exclusions)" ]]
        return
    fi

    indexed="$(macos_spotlight_indexed_home)"
    [[ -n "$indexed" ]] || return 1
    [[ -z "$(macos_spotlight_indexed_exclusions <<<"$indexed")" ]]
}

# macOS 27 ignores .metadata_never_index markers. A folder name ending in
# .noindex still works, but these folders can't be renamed, so use the Privacy
# list. It lives in a root-only plist that mds reads when it starts.
configure_spotlight_exclusions() {
    local missing="" path="" still_missing=""

    info "Adding high-churn dev paths to the Spotlight Privacy list..."
    sudo -v
    mkdir -p -- "$HOME/.cache"

    if ! sudo plutil -p "$MACOS_SPOTLIGHT_CONFIG" >/dev/null 2>&1; then
        warn "Cannot read $MACOS_SPOTLIGHT_CONFIG"
        info "Grant your terminal Full Disk Access and retry, or add the paths in System Settings > Spotlight > Search Privacy"
        return 1
    fi

    missing="$(spotlight_missing_exclusions)"
    if [[ -z "$missing" ]]; then
        success "Spotlight Privacy list already complete"
        return 0
    fi

    sudo plutil -extract Exclusions raw -o - "$MACOS_SPOTLIGHT_CONFIG" >/dev/null 2>&1 ||
        sudo plutil -insert Exclusions -array "$MACOS_SPOTLIGHT_CONFIG"

    while IFS= read -r path; do
        info "Excluding $path"
        sudo plutil -insert Exclusions -string "$path" -append "$MACOS_SPOTLIGHT_CONFIG"
    done <<<"$missing"

    # mds only reads the list at start. launchd respawns it at once.
    sudo launchctl kickstart -k system/com.apple.metadata.mds 2>/dev/null ||
        sudo killall mds 2>/dev/null || true

    # mds can rewrite the file from memory as it exits, so check that the
    # entries survived the restart.
    sleep 2
    still_missing="$(spotlight_missing_exclusions)"
    if [[ -n "$still_missing" ]]; then
        while IFS= read -r path; do
            error "Spotlight dropped this exclusion on restart: $path"
        done <<<"$still_missing"
        info "Add them in System Settings > Spotlight > Search Privacy"
        open "x-apple.systempreferences:com.apple.Spotlight-Settings.extension" 2>/dev/null || true
        return 1
    fi

    success "Spotlight Privacy list updated"

    # Already-indexed items stay searchable until the index is rebuilt. The
    # home folder lives on the Data volume, which has its own index, so erasing
    # / alone doesn't clear them.
    info "Rebuilding the Spotlight indexes so excluded items drop out..."
    sudo mdutil -E / >/dev/null || warn "Could not rebuild the Spotlight index for /"
    sudo mdutil -E /System/Volumes/Data >/dev/null ||
        warn "Could not rebuild the Spotlight index for /System/Volumes/Data"
    info "Spotlight re-indexes in the background, so searches may be incomplete for a while; make doctor reports anything that stays indexed"
}

# On macOS 27, the IntelligenceFlow/Campo feature flag routes Spotlight through
# the Apple Intelligence / Siri AI UI (com.apple.campo / Siri AI.app) instead of
# the classic com.apple.Spotlight agent; when Campo hangs, Spotlight freezes.
# Disabling the flag restores the classic Spotlight agent (requires a reboot;
# logging out is not enough for launchd feature flags).
#
# `defaults write` creates FeatureFlags directories as 0700 and plists as 0600,
# so ensure they are world-readable for user processes.
#
# Revert with:
#   sudo rm /Library/Preferences/FeatureFlags/Domain/IntelligenceFlow.plist
# followed by a reboot.
disable_spotlight_campo() {
    local domain_dir="${MACOS_INTELLIGENCE_FLOW_PLIST%/*}"
    local domain="${MACOS_INTELLIGENCE_FLOW_PLIST%.plist}"

    info "Disabling IntelligenceFlow Campo feature flag (stops macOS 27 Spotlight freezes)..."
    sudo -v
    sudo install -d -m 755 -o root -g wheel "${domain_dir%/*}" "$domain_dir"
    sudo defaults write "$domain" Campo -dict-add Enabled -bool NO
    sudo chmod 644 "$MACOS_INTELLIGENCE_FLOW_PLIST"

    if ! macos_spotlight_campo_disabled; then
        error "IntelligenceFlow Campo feature flag did not stick after the change"
        return 1
    fi

    success "IntelligenceFlow Campo feature flag disabled"
    info "Reboot for the Spotlight feature flag change to take full effect"
}

main() {
    require_platform macos

    offer_if_missing "Add high-churn dev paths to the Spotlight Privacy list?" spotlight_exclusions_applied configure_spotlight_exclusions "Spotlight Privacy list already complete"
    offer_if_missing "Disable IntelligenceFlow Campo feature flag (stops macOS 27 Spotlight freezes)?" macos_spotlight_campo_disabled disable_spotlight_campo "IntelligenceFlow Campo feature flag already disabled"
}

main "$@"
