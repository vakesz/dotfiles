#!/usr/bin/env bash
# Spotlight tweaks: keep high-churn dev paths out of Spotlight with the Search
# Privacy list, disable the IntelligenceFlow Campo feature flag to stop
# Spotlight freezes on macOS 27, and turn Apple Intelligence opt-in,
# CoreSpotlight app receivers and clipboard history off while disabling the
# AI background agents, whose daemons otherwise keep burning CPU.
# macos.sh runs this, and it can also run alone.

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

# Print the keys of the numeric (bool) entries in a `defaults read` dict on
# stdin, one per line. String entries ("version = \"26.2.0\";") are skipped.
defaults_dict_numeric_keys() {
    awk '/= [01];$/ { key = $1; gsub(/"/, "", key); print key }'
}

# Turn Apple Intelligence and CoreSpotlight indexing off in the user domain:
# opt out, un-sign-up Siri, stop apps donating to CoreSpotlight, wipe and
# clear clipboard history, and disable+unload the AI background agents (the
# same list macos-hardening.sh uses), then restart Spotlight and
# corespotlightd so they pick the prefs up. Revert by opting back in under
# System Settings > Apple Intelligence & Siri and re-enabling the agents
# (`launchctl enable gui/<uid>/<label>`). Needs no root.
disable_ai_indexing() {
    local history_dir="$HOME/Library/Metadata/CoreSpotlight/PasteboardHistory"
    local uid="" key="" label="" skipped=0
    local -a pairs=()

    info "Turning off Apple Intelligence, CoreSpotlight receivers and Spotlight clipboard history..."

    # The opt-in dict's keys are per-account (a numeric account key next to
    # auto_opt_in and opted_in_buddy), so flip every numeric entry instead
    # of naming keys.
    while IFS= read -r key; do
        [[ -n "$key" ]] || continue
        defaults write com.apple.CloudSubscriptionFeatures.optIn "$key" -bool false
    done < <(defaults read com.apple.CloudSubscriptionFeatures.optIn 2>/dev/null | defaults_dict_numeric_keys)

    defaults write com.apple.Siri GMSignedUp -bool false
    defaults write com.apple.Spotlight PasteboardHistoryEnabled -bool false
    defaults write com.apple.Spotlight PasteboardHistoryNeedsWipe -bool true
    if [[ -d "$history_dir" ]]; then
        find "$history_dir" -mindepth 1 -delete 2>/dev/null || true
    fi

    # Every registered app donates to CoreSpotlight; flip them all off in
    # one write so corespotlightd stops ingesting (and embedding) items.
    while IFS= read -r key; do
        pairs+=("$key" -bool false)
    done < <(defaults read com.apple.corespotlightui CSReceiverBundleIdentifierState 2>/dev/null | defaults_dict_numeric_keys)
    if ((${#pairs[@]})); then
        defaults write com.apple.corespotlightui CSReceiverBundleIdentifierState -dict-add "${pairs[@]}"
    fi

    uid="$(id -u)"
    for label in "${MACOS_AI_AGENTS[@]}"; do
        # Same guard as macos-hardening.sh: while campo runs, disabling
        # generativeexperiencesd makes it retry model lookups in a loop.
        if [[ "$label" == "com.apple.generativeexperiencesd" ]] &&
            launchctl print "gui/$uid/com.apple.campo" >/dev/null 2>&1; then
            warn "com.apple.campo is still loaded; leaving $label enabled until it stops (reboot after the Campo flag, then re-run)"
            skipped=1
            continue
        fi
        launchctl disable "gui/$uid/$label" 2>/dev/null || true
        launchctl bootout "gui/$uid/$label" 2>/dev/null || true
    done

    launchctl kickstart -k "gui/$uid/com.apple.Spotlight" 2>/dev/null || true
    launchctl kickstart -k "gui/$uid/com.apple.corespotlightd" 2>/dev/null || true

    if ! macos_ai_opted_out; then
        error "Apple Intelligence opt-in entries are still on"
        return 1
    fi
    if ! macos_spotlight_receivers_off; then
        error "Some apps still donate to CoreSpotlight"
        return 1
    fi
    if ! macos_spotlight_history_off; then
        error "Spotlight clipboard history is still enabled"
        return 1
    fi
    if ((skipped)) || ! macos_agents_disabled "${MACOS_AI_AGENTS[@]}"; then
        warn "Apple Intelligence and CoreSpotlight indexing are off, but some background agents are still enabled; re-run after rebooting"
        return 1
    fi

    success "Apple Intelligence and CoreSpotlight indexing turned off"
    info "Already-running system daemons keep the old prefs until they restart; reboot if CPU stays high"
}

# Wipe the CoreSpotlight metadata cache (445 MB at audit time: knowledge
# events, priority stores, document processing). It is index data only and
# corespotlightd recreates it empty on its next launch, so nothing to
# search or read is lost. SIP may refuse the bootout/kickstart below; the
# unlink still lands, and anything the running daemon keeps recreating
# clears for good at the next reboot.
clear_corespotlight_cache() {
    local cache_dir="$HOME/Library/Metadata/CoreSpotlight"
    local uid="" size=""

    info "Clearing the CoreSpotlight metadata cache..."
    uid="$(id -u)"
    launchctl bootout "gui/$uid/com.apple.corespotlightd" 2>/dev/null || true
    if [[ -d "$cache_dir" ]]; then
        find "$cache_dir" -mindepth 1 -delete 2>/dev/null ||
            warn "Some cache files are locked by the running corespotlightd; the rest clears on reboot"
    fi
    launchctl kickstart -k "gui/$uid/com.apple.corespotlightd" 2>/dev/null || true

    size="$(du -sh "$cache_dir" 2>/dev/null | awk '{print $1}')"
    success "CoreSpotlight cache cleared (${size:-unknown} remaining; rebuilds empty)"
}

main() {
    require_platform macos

    # -f/--force re-runs the AI/CoreSpotlight step even when its check
    # passes (the drafts are idempotent writes); --clear-corespotlight
    # implies --force and also wipes the metadata cache afterwards.
    local force=0 clear=0 arg=""
    for arg in "$@"; do
        case "$arg" in
            -f | --force) force=1 ;;
            --clear-corespotlight)
                force=1
                clear=1
                ;;
            *) die "Unknown option: $arg (usage: macos-spotlight.sh [-f|--force] [--clear-corespotlight])" ;;
        esac
    done

    offer_if_missing "Add high-churn dev paths to the Spotlight Privacy list?" spotlight_exclusions_applied configure_spotlight_exclusions "Spotlight Privacy list already complete"
    offer_if_missing "Disable IntelligenceFlow Campo feature flag (stops macOS 27 Spotlight freezes)?" macos_spotlight_campo_disabled disable_spotlight_campo "IntelligenceFlow Campo feature flag already disabled"
    if ((force)); then
        disable_ai_indexing
        if ((clear)); then
            clear_corespotlight_cache
        fi
    else
        offer_if_missing "Turn off Apple Intelligence opt-in, CoreSpotlight app receivers and Spotlight clipboard history, and disable the AI, Siri, search-suggestion and Photos analysis agents?" macos_ai_indexing_off disable_ai_indexing "Apple Intelligence and CoreSpotlight indexing already off"
    fi
}

main "$@"
