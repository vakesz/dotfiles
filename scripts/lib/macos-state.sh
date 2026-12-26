#!/usr/bin/env bash
# macOS data lists, state checks and small helpers shared by the setup and
# doctor scripts. macos-preflight.sh sources this before Homebrew exists and
# CI runs doctor under /bin/bash, so keep it bash 3.2 compatible.

# Guard against double-sourcing: a script can source this file directly and
# again through macos-preflight.sh. Reassigning a readonly would abort under
# `set -e`.
[[ -n "${__DOTFILES_MACOS_STATE_LOADED:-}" ]] && return 0
__DOTFILES_MACOS_STATE_LOADED=1

source "${BASH_SOURCE[0]%/*}/ui.sh"

MACOS_FIREWALL="/usr/libexec/ApplicationFirewall/socketfilterfw"
readonly MACOS_FIREWALL
XCODE_APP="${XCODE_APP:-/Applications/Xcode.app}"
readonly XCODE_APP
XCODE_CLI_TOOLS_WAIT_TIMEOUT="${XCODE_CLI_TOOLS_WAIT_TIMEOUT:-1800}"
readonly XCODE_CLI_TOOLS_WAIT_TIMEOUT

DOCK_APPS=(
    "/System/Applications/Apps.app"
    "/Applications/Safari.app"
    "/Applications/Firefox.app"
    "/System/Applications/Messages.app"
    "/System/Applications/Mail.app"
    "/System/Applications/Calendar.app"
    "/Applications/WhatsApp.app"
    "/Applications/Microsoft Teams.app"
    "/Applications/Microsoft Outlook.app"
    "/System/Applications/Music.app"
    "/Applications/Visual Studio Code.app"
    "$XCODE_APP"
    "/Applications/Ghostty.app"
    "/Applications/T3 Code (Nightly).app"
)
# shellcheck disable=SC2034 # read by macos.sh
readonly DOCK_APPS

# FUSE-T and Omnimount, shared by macos-omnimount.sh and doctor.sh.
FUSE_T_CASK="fuse-t"
FUSE_T_LIB="/usr/local/lib/libfuse-t.dylib"
MACFUSE_FS="/Library/Filesystems/macfuse.fs"
OMNIMOUNT_APP="/Applications/Omnimount.app"
readonly FUSE_T_CASK FUSE_T_LIB MACFUSE_FS OMNIMOUNT_APP

# Feature flag override plist for IntelligenceFlow/Campo. On macOS 27, Campo
# routes Spotlight through Siri AI (com.apple.campo), which can freeze search;
# disabling it restores the classic com.apple.Spotlight agent. Revert by
# removing this plist and rebooting.
MACOS_INTELLIGENCE_FLOW_PLIST="/Library/Preferences/FeatureFlags/Domain/IntelligenceFlow.plist"
readonly MACOS_INTELLIGENCE_FLOW_PLIST

# True when IntelligenceFlow's Campo feature flag is disabled and the plist is
# readable without root (user processes like Spotlight read it directly).
macos_spotlight_campo_disabled() {
    [[ "$(plutil -extract Campo.Enabled raw -o - "$MACOS_INTELLIGENCE_FLOW_PLIST" 2>/dev/null)" == "false" ]]
}

# User-domain launchd agents macos-hardening.sh disables: telemetry and
# advertising collectors, then Apple Intelligence and Siri background
# services. doctor.sh checks the same lists, and macos-spotlight.sh
# disables the AI list as part of turning AI/CoreSpotlight indexing off.
# That stops Spotlight and Mail suggestions (parsecd, suggestd) and Photos
# search and memories (photoanalysisd, mediaanalysisd) updating. Deliberately
# excluded: every com.apple.*daemon* (system domain; with SIP on macOS
# restarts them regardless).
MACOS_TELEMETRY_AGENTS=(
    com.apple.analyticsagent
    com.apple.geoanalyticsd
    com.apple.inputanalyticsd
    com.apple.feedbackd
    com.apple.ap.adprivacyd
    com.apple.ap.promotedcontentd
    com.apple.tipsd
)
MACOS_AI_AGENTS=(
    com.apple.siriknowledged
    com.apple.siriactionsd
    com.apple.siriinferenced
    com.apple.sirittsd
    com.apple.generativeexperiencesd
    com.apple.intelligenceflowd
    com.apple.intelligencecontextd
    com.apple.intelligencetasksd
    com.apple.imageplaygroundd
    com.apple.intelligenceplatformd
    com.apple.knowledgeconstructiond
    com.apple.spotlightknowledged
    com.apple.spotlightknowledged.importer
    com.apple.spotlightknowledged.updater
    com.apple.visualintelligenced
    com.apple.callintelligenced
    com.apple.parsecd
    com.apple.suggestd
    com.apple.photoanalysisd
    com.apple.mediaanalysisd
)
# shellcheck disable=SC2034 # read by macos-hardening.sh and doctor.sh
readonly MACOS_TELEMETRY_AGENTS MACOS_AI_AGENTS

# Paths to keep out of Spotlight, one per line: high-churn dev folders,
# ~/Library (app data, not things to search), /Library/Developer (Xcode CLT /
# CoreSimulator), /usr/local, and ~/Music/Ableton (thousands of sample/project
# files). ~/.local/share is still written to by uv, wine and opencode. Only
# paths that exist are excluded.
macos_spotlight_exclusion_paths() {
    printf '%s\n' \
        "$HOME/projects" \
        "$HOME/Developer" \
        "$HOME/Library" \
        "$HOME/.cache" \
        "$HOME/.local/share" \
        "$HOME/.android" \
        "$HOME/.t3" \
        "$HOME/.codex" \
        "$HOME/.cursor" \
        "$HOME/.claude" \
        "$HOME/.gemini" \
        "$HOME/.rustup" \
        "$HOME/.config" \
        "$HOME/Music/Ableton" \
        "${ANDROID_HOME:-$HOME/Library/Android/sdk}" \
        "/Library/Developer" \
        "/usr/local"
}

# Every item Spotlight has indexed under $HOME plus any excluded paths outside
# $HOME, one path per line. Scoping mdfind to a sandbox container returns
# nothing, so callers filter this listing instead.
macos_spotlight_indexed_home() {
    local path=""

    mdfind -onlyin "$HOME" 'kMDItemContentTypeTree == "public.item"' 2>/dev/null
    while IFS= read -r path; do
        [[ -d "$path" && "$path" != "$HOME" && "$path" != "$HOME"/* ]] || continue
        mdfind -onlyin "$path" 'kMDItemContentTypeTree == "public.item"' 2>/dev/null
    done < <(macos_spotlight_exclusion_paths)
}

# Print "<count>\t<path>" for each existing exclusion path that still has items
# in the Spotlight listing read from stdin.
macos_spotlight_indexed_exclusions() {
    awk '
        NR == FNR { if ($0 != "") prefixes[++n] = $0; next }
        { for (i = 1; i <= n; i++) if ($0 == prefixes[i] || index($0, prefixes[i] "/") == 1) { hits[i]++; break } }
        END { for (i = 1; i <= n; i++) if (hits[i]) printf "%d\t%s\n", hits[i], prefixes[i] }
    ' <(while IFS= read -r path; do [[ -d "$path" ]] && printf '%s\n' "$path"; done < <(macos_spotlight_exclusion_paths)) -
}

# True when no numeric entry in the Apple Intelligence opt-in dict is on.
# The dict mixes bools (a per-account numeric key, auto_opt_in,
# opted_in_buddy) with an OS-version string, so any remaining "= 1;" entry
# means opted in.
macos_ai_opted_out() {
    local dict=""

    dict="$(defaults read com.apple.CloudSubscriptionFeatures.optIn 2>/dev/null)" || return 1
    [[ -n "$dict" ]] || return 1
    ! grep -q '= 1;' <<<"$dict"
}

# True when no app feeds CoreSpotlight. An absent dict means nothing has
# registered as a receiver yet, which counts as off.
macos_spotlight_receivers_off() {
    local dict=""

    dict="$(defaults read com.apple.corespotlightui CSReceiverBundleIdentifierState 2>/dev/null)" || return 0
    ! grep -q '= 1;' <<<"$dict"
}

# True when Spotlight clipboard history stays off. The wipe flag is a
# one-shot (corespotlightd clears it after wiping), so only the durable
# enabled key counts here.
macos_spotlight_history_off() {
    [[ "$(defaults read com.apple.Spotlight PasteboardHistoryEnabled 2>/dev/null)" == "0" ]]
}

# True when the opt-in, receivers and clipboard history are off and every
# AI background agent is disabled in the user domain.
macos_ai_indexing_off() {
    macos_ai_opted_out &&
        macos_spotlight_receivers_off &&
        macos_spotlight_history_off &&
        macos_agents_disabled "${MACOS_AI_AGENTS[@]}"
}

# True on Apple Silicon, including under Rosetta (unlike `uname -m`).
macos_apple_silicon() {
    [[ "$(sysctl -n hw.optional.arm64 2>/dev/null)" == "1" ]]
}

# Set MACOS_BREW_PREFIX once. Call it in the current shell, never inside $(...),
# or the cache is lost to the subshell. Returns 1 while brew is unavailable.
MACOS_BREW_PREFIX=""
macos_brew_prefix() {
    if [[ -z "$MACOS_BREW_PREFIX" ]]; then
        MACOS_BREW_PREFIX="${HOMEBREW_PREFIX:-}"
    fi
    if [[ -z "$MACOS_BREW_PREFIX" ]]; then
        MACOS_BREW_PREFIX="$(brew --prefix 2>/dev/null)" || MACOS_BREW_PREFIX=""
    fi
    [[ -n "$MACOS_BREW_PREFIX" ]]
}

# True when the fuse-t cask is installed. Slow (runs brew), so call it once.
macos_fuse_t_cask_installed() {
    brew list --cask "$FUSE_T_CASK" >/dev/null 2>&1
}

# The cask can be listed while the privileged pkg copy of the library is missing.
macos_fuse_t_lib_present() {
    [[ -f "$FUSE_T_LIB" ]]
}

macos_macfuse_present() {
    [[ -e "$MACFUSE_FS" ]]
}

macos_omnimount_app_version() {
    local version=""

    version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$OMNIMOUNT_APP/Contents/Info.plist" 2>/dev/null)" || return 1
    [[ -n "$version" ]] || return 1
    printf '%s\n' "$version"
}

# First line of `$1 --version`, without using a pipe (pipefail + head).
macos_omnimount_cli_version() {
    local version=""

    version="$("$1" --version 2>/dev/null)" || return 1
    version="${version%%$'\n'*}"
    version="${version//$'\r'/}"
    [[ -n "$version" ]] || return 1
    printf '%s\n' "$version"
}

# simslim's Homebrew service only reads its profile from Homebrew's etc, so
# that path links to the stowed file.
SIMSLIM_PROFILE="$HOME/.config/simslim/profile.json"
SIMSLIM_SERVICE="sh.brew.simslim"
readonly SIMSLIM_PROFILE SIMSLIM_SERVICE

# True when Homebrew's simslim.json leads to the stowed profile. Needs
# macos_brew_prefix to have run.
macos_simslim_profile_linked() {
    [[ -n "$MACOS_BREW_PREFIX" && "$MACOS_BREW_PREFIX/etc/simslim.json" -ef "$SIMSLIM_PROFILE" ]]
}

# True when the service runs with the profile. Homebrew leaves the argument
# out if the file was missing when the service was set up, and simslim then
# turns off everything it can.
macos_simslim_service_running() {
    local job=""

    job="$(launchctl print "gui/$(id -u)/$SIMSLIM_SERVICE" 2>/dev/null)" || return 1
    [[ "$job" == *"state = running"* && "$job" == *"/etc/simslim.json"* ]]
}

macos_simslim_configured() {
    macos_simslim_profile_linked && macos_simslim_service_running
}

# On a managed Mac, a profile can reject or later revert a setting that looked applied.
macos_mdm_managed() {
    profiles status -type enrollment 2>/dev/null | grep -qi 'MDM enrollment: Yes'
}

# True when a configuration profile sets key $2 in preference domain $1,
# machine-wide or for this user. These files are world-readable.
macos_managed_pref_set() {
    local dir=""

    for dir in "/Library/Managed Preferences" "/Library/Managed Preferences/$(id -un)"; do
        defaults read "$dir/$1" "$2" >/dev/null 2>&1 && return 0
    done
    return 1
}

macos_firewall_available() {
    [[ -x "$MACOS_FIREWALL" ]]
}

macos_firewall_enabled() {
    macos_firewall_available || return 1
    "$MACOS_FIREWALL" --getglobalstate 2>/dev/null | grep -q "enabled"
}

macos_firewall_stealth_mode_enabled() {
    macos_firewall_available || return 1
    "$MACOS_FIREWALL" --getstealthmode 2>/dev/null | grep -qi "stealth mode is on"
}

# True when the firewall lets neither built-in nor downloaded signed software
# accept connections without asking.
macos_firewall_signed_allowlist_off() {
    local state=""

    macos_firewall_available || return 1
    state="$("$MACOS_FIREWALL" --getallowsigned 2>/dev/null)" || return 1
    [[ "$state" == *DISABLED* && "$state" != *ENABLED* ]]
}

macos_gatekeeper_enabled() {
    spctl --status 2>/dev/null | grep -q "assessments enabled"
}

macos_filevault_enabled() {
    fdesetup status 2>/dev/null | grep -q "FileVault is On"
}

# A custom configuration prints "enabled (Custom Configuration)" or
# "unknown (Custom Configuration)", so match the full, unqualified status.
macos_sip_enabled() {
    csrutil status 2>/dev/null | grep -q 'status: enabled\.'
}

# ConfigDataInstall (XProtect data) and CriticalUpdateInstall (security
# responses) only take effect when macOS also checks for and downloads updates.
macos_automatic_security_updates_enabled() {
    local domain="/Library/Preferences/com.apple.SoftwareUpdate" key=""

    # AutomaticCheckEnabled is often absent, which means the default (on), so
    # ask softwareupdate itself about checking.
    softwareupdate --schedule 2>/dev/null | grep -q 'turned on' || return 1
    for key in AutomaticDownload ConfigDataInstall CriticalUpdateInstall; do
        [[ "$(defaults read "$domain" "$key" 2>/dev/null)" == "1" ]] || return 1
    done
}

# ARDAgent runs only while Remote Management is on.
macos_remote_management_active() {
    pgrep -qx ARDAgent
}

macos_auto_login_enabled() {
    defaults read /Library/Preferences/com.apple.loginwindow autoLoginUser >/dev/null 2>&1 ||
        [[ -e /etc/kcpassword ]]
}

# True when launchd job $1, which ships disabled in its plist, has been turned
# on. Turning a sharing service on adds an override that `print-disabled`
# lists as enabled (false on older macOS); turning it off removes the override
# or lists it as disabled.
macos_launchd_job_enabled() {
    grep -qE "\"${1//./\\.}\" => (enabled|false)" <<<"$(launchctl print-disabled system 2>/dev/null)"
}

macos_file_sharing_enabled() {
    macos_launchd_job_enabled com.apple.smbd
}

# True when launchd job $1 is disabled in the user's gui domain. The override
# database prints disabled jobs as "label" => disabled (true on older macOS).
macos_launchd_agent_disabled() {
    grep -qE "\"${1//./\\.}\" => (disabled|true)" <<<"$(launchctl print-disabled "gui/$(id -u)" 2>/dev/null)"
}

# True when every label in "$@" is disabled in the user's gui domain.
macos_agents_disabled() {
    local label=""

    for label in "$@"; do
        macos_launchd_agent_disabled "$label" || return 1
    done
}

# Print how many labels in "$@" are not disabled in the user's gui domain.
macos_agents_enabled_count() {
    local label="" count=0

    for label in "$@"; do
        macos_launchd_agent_disabled "$label" || count=$((count + 1))
    done
    printf '%s\n' "$count"
}

# Disable user-domain agents in "$@" and unload them. The override database
# keeps them off across reboots and blocks on-demand starts; undo with
# `launchctl enable gui/<uid>/<label>`.
macos_disable_agents() {
    local uid="" label=""

    uid="$(id -u)"
    for label in "$@"; do
        launchctl disable "gui/$uid/$label" 2>/dev/null || true
        launchctl bootout "gui/$uid/$label" 2>/dev/null || true
    done
}

# Disable the Apple Intelligence and Siri agents. Shared by macos-hardening.sh
# and macos-spotlight.sh; returns 1 if any agent stays enabled.
macos_disable_ai_agents() {
    local label="" skipped=0
    local -a labels=()

    for label in "${MACOS_AI_AGENTS[@]}"; do
        # On macOS 27, campo (the Siri AI app hosting Spotlight) retries
        # generative-model lookups in a tight loop while it runs. Leave the
        # daemon alone until campo stops (macos-spotlight.sh disables its
        # feature flag; a reboot then takes effect).
        if [[ "$label" == "com.apple.generativeexperiencesd" ]] &&
            launchctl print "gui/$(id -u)/com.apple.campo" >/dev/null 2>&1; then
            warn "com.apple.campo is still loaded; leaving $label enabled until it stops (reboot after macos-spotlight.sh, then re-run)"
            skipped=1
            continue
        fi
        labels+=("$label")
    done
    macos_disable_agents "${labels[@]}"

    ((skipped == 0)) && macos_agents_disabled "${MACOS_AI_AGENTS[@]}"
}

macos_guest_account_enabled() {
    [[ "$(defaults read /Library/Preferences/com.apple.loginwindow GuestEnabled 2>/dev/null)" == "1" ]]
}

macos_guest_account_off() {
    ! macos_guest_account_enabled
}

macos_airdrop_contacts_only() {
    [[ "$(defaults read com.apple.sharingd DiscoverableMode 2>/dev/null)" == "Contacts Only" ]]
}

macos_wake_for_network_enabled() {
    pmset -g 2>/dev/null | grep -Eq '^ *womp +1'
}

macos_wake_for_network_disabled() {
    ! macos_wake_for_network_enabled
}

macos_remote_login_enabled() {
    macos_launchd_job_enabled com.openssh.sshd
}

macos_screen_sharing_enabled() {
    macos_launchd_job_enabled com.apple.screensharing
}

macos_remote_apple_events_enabled() {
    macos_launchd_job_enabled com.apple.AEServer
}

macos_printer_sharing_enabled() {
    cupsctl 2>/dev/null | grep -qx '_share_printers=1'
}

macos_internet_sharing_enabled() {
    local value=""

    value="$(/usr/libexec/PlistBuddy -c 'Print :NAT:Enabled' /Library/Preferences/SystemConfiguration/com.apple.nat.plist 2>/dev/null)" || return 1
    [[ "$value" == "1" || "$value" == "true" ]]
}

macos_media_sharing_enabled() {
    [[ "$(defaults read com.apple.amp.mediasharingd home-sharing-enabled 2>/dev/null)" == "1" ]]
}

macos_touch_id_sudo_enabled() {
    [[ -f /etc/pam.d/sudo_local ]] &&
        grep -qE '^[[:space:]]*auth.*pam_tid\.so' /etc/pam.d/sudo_local
}

macos_xcode_cli_tools_installed() {
    xcode-select -p >/dev/null 2>&1
}

# Install the Xcode Command Line Tools via the GUI installer if missing.
ensure_xcode_cli_tools() {
    local waited=0

    if macos_xcode_cli_tools_installed; then
        info "Xcode Command Line Tools already installed"
        return 0
    fi

    info "Requesting Xcode Command Line Tools installation..."
    # --install opens a GUI installer and returns at once (non-zero if a dialog
    # is already open), so wait on `xcode-select -p` instead.
    xcode-select --install 2>/dev/null || true

    info "Waiting for the Command Line Tools installer to finish..."
    info "Complete the installer dialog if it is still open."
    while ! macos_xcode_cli_tools_installed; do
        if ((waited >= XCODE_CLI_TOOLS_WAIT_TIMEOUT)); then
            error "Timed out after ${XCODE_CLI_TOOLS_WAIT_TIMEOUT}s waiting for Command Line Tools"
            return 1
        fi
        sleep 5
        ((waited += 5))
    done

    success "Xcode Command Line Tools installed"
}

macos_full_xcode_installed() {
    [[ -d "$XCODE_APP" ]] && xcodebuild -version >/dev/null 2>&1
}
