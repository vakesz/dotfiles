#!/bin/zsh
# Manage a blocklist section in /etc/hosts (defaults to Ableton Live hosts).
#
# Only the region between MARK_BEGIN and MARK_END is modified; the rest of
# /etc/hosts is preserved. Writes are idempotent and keep the 5 newest backups.
#
# Dry run without root (no sudo, no backups, no DNS flush):
#   HOSTS=/tmp/hosts ./hosts-block.zsh add

emulate -L zsh
setopt err_exit no_unset pipe_fail

# ---- Hosts to block (bare hostnames or URLs) --------------------------
readonly -a BLOCK=(
  ableton.com
  www.ableton.com
  updates.ableton.com            # Live's update check
  help.ableton.com               # support site (zendesk)
  ableton.force.com              # support / account portal
  cycling74.com                  # Max / Cycling '74
  www.cycling74.com
)
# -----------------------------------------------------------------------

readonly SELF="${0:A}"
readonly SELF_NAME="${SELF:t}"
readonly HOSTS="${HOSTS:-/etc/hosts}"
readonly MARK_BEGIN='# >>> ableton hosts block >>>'
readonly MARK_END='# <<< ableton hosts block <<<'
readonly MAX_BACKUPS=5

die()  { print -u2 -r -- "hosts-block: $*"; exit 1; }
note() { print -r -- "hosts-block: $*"; }

usage() {
  cat <<EOF
Usage: $SELF_NAME [add|remove|show|check|help]

Commands:
  add     Write or refresh the block in $HOSTS (default; uses sudo)
  remove  Remove the block from $HOSTS (uses sudo)
  show    Print the current block from $HOSTS
  check   Resolve each configured host and show whether it is blocked
  help    Show this help

Edit the BLOCK array in $SELF_NAME to change blocked hostnames.
Set HOSTS=/tmp/hosts to test without root or DNS flushing.
EOF
  exit "${1:-0}"
}

require_root() {
  if [[ "$HOSTS" == /etc/hosts ]] && (( EUID != 0 )); then
    exec sudo -p 'sudo password: ' -- "$SELF" "$@"
  fi
}

has_block() {
  [[ -f "$HOSTS" ]] && grep -qF -- "$MARK_BEGIN" "$HOSTS"
}

# Normalize BLOCK into the global unique array `hosts_list`.
typeset -gaU hosts_list
load_hosts() {
  hosts_list=()
  local raw host
  local -r host_re='^[a-z0-9]([a-z0-9.-]*[a-z0-9])?$'

  for raw in "${BLOCK[@]}"; do
    host="${raw:l}"
    host="${host//[[:space:]]/}"
    host="${host#*://}"
    host="${host%%/*}"
    host="${host%%:*}"
    host="${host%.}"

    [[ -z "$host" ]] && continue
    if [[ ! "$host" =~ $host_re ]]; then
      print -u2 -r -- "hosts-block: skip '$raw' (not a hostname)"
      continue
    fi
    hosts_list+=("$host")
  done

  (( ${#hosts_list} > 0 )) || die "nothing to block — the BLOCK list is empty"
}

# Output $HOSTS without the marked block and without trailing blank lines.
strip_block() {
  [[ -f "$HOSTS" ]] || return 0
  awk -v b="$MARK_BEGIN" -v e="$MARK_END" '
    $0 == b { skip = 1; next }
    $0 == e { skip = 0; next }
    !skip   { lines[++n] = $0; if (NF) last = n }
    END     { for (i = 1; i <= last; i++) print lines[i] }
  ' "$HOSTS"
}

render_block() {
  local host
  print -r -- "$MARK_BEGIN"
  print -r -- "# $(date '+%F %T'), ${#hosts_list} hosts — edit BLOCK in $SELF_NAME, not this section"
  for host in "${hosts_list[@]}"; do
    print -r -- "0.0.0.0 $host"
    print -r -- ":: $host"
  done
  print -r -- "$MARK_END"
}

backup_hosts() {
  [[ "$HOSTS" == /etc/hosts && -f "$HOSTS" ]] || return 0
  local bak="${HOSTS}.bak.$(date +%s)"
  /bin/cp -p "$HOSTS" "$bak" 2>/dev/null || return 0
  note "backup $bak"

  local -a backups=( "${HOSTS}".bak.*(NOn) )
  if (( ${#backups} > MAX_BACKUPS )); then
    rm -f -- "${backups[@]:$MAX_BACKUPS}"
  fi
}

flush_dns() {
  [[ "$HOSTS" == /etc/hosts ]] || return 0
  dscacheutil -flushcache
  killall -HUP mDNSResponder 2>/dev/null || true
}

# Atomically replace $HOSTS with stdin, backing up and flushing DNS for /etc/hosts.
write_hosts() {
  local tmp
  tmp="$(mktemp)" || die "mktemp failed"
  {
    cat > "$tmp"
    backup_hosts
    /usr/bin/install -m 0644 "$tmp" "$HOSTS" || die "could not write $HOSTS"
    flush_dns
  } always {
    rm -f -- "$tmp"
  }
}

cmd_add() {
  load_hosts
  local base
  base="$(strip_block)"

  {
    if [[ -n "$base" ]]; then
      print -r -- "$base"
      print -r -- ''
    fi
    render_block
  } | write_hosts

  note "blocked ${#hosts_list} hosts in $HOSTS"
}

cmd_remove() {
  if ! has_block; then
    note "no block in $HOSTS, nothing to do"
    return 0
  fi

  strip_block | write_hosts
  note "block removed from $HOSTS"
}

cmd_show() {
  if ! has_block; then
    note "no block in $HOSTS"
    return 1
  fi

  awk -v b="$MARK_BEGIN" -v e="$MARK_END" '
    $0 == b { on = 1 }
    on      { print }
    $0 == e { on = 0 }
  ' "$HOSTS"
}

cmd_check() {
  load_hosts
  local host ip
  for host in "${hosts_list[@]}"; do
    ip="$(dscacheutil -q host -a name "$host" 2>/dev/null | awk '/^ip_address/ { print $2; exit }' || true)"
    case "$ip" in
      0.0.0.0|::) printf '  blocked  %s\n' "$host" ;;
      '')         printf '  no DNS   %-32s (name does not resolve)\n' "$host" ;;
      *)          printf '  OPEN     %-32s %s\n' "$host" "$ip" ;;
    esac
  done
}

main() {
  local cmd="${1:-add}"
  case "$cmd" in
    add)
      require_root "$@"
      cmd_add
      ;;
    remove)
      require_root "$@"
      cmd_remove
      ;;
    show)
      cmd_show
      ;;
    check)
      cmd_check
      ;;
    -h|--help|help)
      usage 0
      ;;
    *)
      usage 2
      ;;
  esac
}

main "$@"
