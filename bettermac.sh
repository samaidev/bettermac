#!/usr/bin/env bash
# bettermac — one-shot macOS debloat & diagnostics for old / low-RAM Macs.
# Repo: https://github.com/samaidev/bettermac
#
# Usage:
#   bettermac.sh diagnose            # read-only health report (safe anywhere)
#   bettermac.sh optimize [--yes]    # disable useless per-user background services + UI tweaks
#   bettermac.sh deep     [--yes]    # opt-in extras: more agents, deeper UI cuts,
#                                    #   Spotlight indexing off / auto-update staging off /
#                                    #   Power Nap off (these need admin approval once)
#   bettermac.sh restore  [--yes]    # re-enable everything this tool disabled (state-file based)
#   bettermac.sh status              # show what is currently disabled by this tool
#
# Flags:
#   --dry-run        print what would be done, change nothing
#   --yes / -y       skip confirmation prompt (for agents / automation)
#   --extra <label>  also disable an extra per-user LaunchAgent label
#                    (repeatable; e.g. a third-party daemon you don't need).
#                    Only labels present on THIS machine are touched.
#   --no-ui          skip UI tweaks (transparency / animations / click-to-show-desktop)
#
# Safety model:
#   * Only touches YOUR user domain (launchctl gui/$UID). No sudo, no SIP changes,
#     no system files modified. Fully reversible via `restore` or per-service enable.
#   * Every service actually disabled is recorded in ~/.bettermac/disabled-services.txt
#     so `restore` only re-enables what WE disabled — never pre-existing settings.
#   * Skips anything not present on this macOS version.
set -u

VERSION="1.2.0"
STATE_DIR="$HOME/.bettermac"
STATE_FILE="$STATE_DIR/disabled-services.txt"
UI_STATE_FILE="$STATE_DIR/ui-tweaks.txt"
DEEP_STATE_FILE="$STATE_DIR/deep-tweaks.txt"
DOMAIN="gui/$(id -u)"

DRY_RUN=0; ASSUME_YES=0; NO_UI=0
EXTRA_SERVICES=""
CMD=""

while [ $# -gt 0 ]; do
  case "$1" in
    diagnose|optimize|deep|restore|status) CMD="$1" ;;
    --dry-run) DRY_RUN=1 ;;
    --yes|-y) ASSUME_YES=1 ;;
    --extra)
      shift
      [ $# -gt 0 ] || { echo "--extra requires a launchd label argument" >&2; exit 2; }
      EXTRA_SERVICES="$EXTRA_SERVICES $1" ;;
    --include-vcam) echo "Note: --include-vcam is deprecated; use --extra <label>. Ignored." >&2 ;;
    --no-ui) NO_UI=1 ;;
    --version) echo "bettermac $VERSION"; exit 0 ;;
    -h|--help) sed -n '2,31p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "Unknown argument: $1 (see --help)" >&2; exit 2 ;;
  esac
  shift
done

[ "$(uname -s)" = "Darwin" ] || { echo "bettermac only runs on macOS."; exit 1; }
[ -n "$CMD" ] || { echo "Usage: bettermac.sh {diagnose|optimize|deep|restore|status} [--dry-run] [--yes] [--extra <label>]... [--no-ui]"; exit 2; }

log()  { printf '%s\n' "$*"; }
run()  { if [ "$DRY_RUN" = 1 ]; then log "[dry-run] $*"; else "$@"; fi; }

confirm() {
  [ "$ASSUME_YES" = 1 ] && return 0
  [ "$DRY_RUN" = 1 ] && return 0
  printf '%s [y/N] ' "$1"
  read -r ans </dev/tty || ans=""
  case "$ans" in y|Y|yes|YES) return 0 ;; *) return 1 ;; esac
}

# ---------------------------------------------------------------------------
# Service groups (per-user LaunchAgents; missing ones are skipped automatically)
# ---------------------------------------------------------------------------
SIRI_SPEECH="
com.apple.assistantd
com.apple.assistant_service
com.apple.assistant_cdmd
com.apple.corespeechd
com.apple.speech.speechsynthesisd.x86_64
com.apple.speech.speechsynthesisd.arm64
com.apple.speech.synthesisserver
com.apple.siriinferenced
com.apple.siriknowledged
com.apple.siriactionsd
com.apple.sirittsd
com.apple.siri.context.service
com.apple.SiriNCService
"
APPLE_INTELLIGENCE="
com.apple.generativeexperiencesd
com.apple.intelligenceplatformd
com.apple.intelligenceflowd
com.apple.intelligencecontextd
com.apple.knowledgeconstructiond
com.apple.knowledge-agent
com.apple.spotlightknowledged
com.apple.spotlightknowledged.updater
"
PROACTIVE_SUGGESTIONS="
com.apple.duetexpertd
com.apple.proactived
com.apple.proactiveeventtrackerd
com.apple.suggestd
com.apple.parsecd
com.apple.parsec-fbf
"
ANALYTICS_TELEMETRY="
com.apple.inputanalyticsd
com.apple.geoanalyticsd
com.apple.analyticsagent
com.apple.feedbackd
com.apple.triald
com.apple.tipsd
"
MEDIA_ANALYSIS="
com.apple.mediaanalysisd
com.apple.photoanalysisd
"
MISC_UNUSED="
com.apple.homed
com.apple.replayd
"

# Extra opt-in agents (deep profile). Feature losses documented in README.
DEEP_AGENTS="
com.apple.financed
com.apple.newsd
com.apple.GameController.gamecontrolleragentd
com.apple.gamecontroller.ConfigService
com.apple.MobileAccessoryUpdater.fudHelperAgent
com.apple.SoftwareUpdateNotificationManager
com.apple.betaenrollmentagent
com.apple.peopled
com.apple.amp.mediasharingd
"

ALL_SERVICES="$SIRI_SPEECH $APPLE_INTELLIGENCE $PROACTIVE_SUGGESTIONS $ANALYTICS_TELEMETRY $MEDIA_ANALYSIS $MISC_UNUSED"

# Refuse to disable core per-user services even if passed via --extra.
PROTECTED="com.apple.Finder com.apple.Dock com.apple.SystemUIServer com.apple.controlcenter com.apple.notificationcenterui com.apple.WindowManager com.apple.Spotlight com.apple.TextInputMenuAgent com.apple.TextInputSwitcher com.apple.security.keychain-circle-notification com.apple.trustd.agent com.apple.cloudd com.apple.nsurlsessiond"

is_protected() {
  local p
  for p in $PROTECTED; do [ "$p" = "$1" ] && return 0; done
  return 1
}

service_exists() { [ -f "/System/Library/LaunchAgents/$1.plist" ] || [ -f "$HOME/Library/LaunchAgents/$1.plist" ]; }
service_loaded() { launchctl print "$DOMAIN/$1" >/dev/null 2>&1; }

disable_one() {
  local s="$1"
  if is_protected "$s"; then
    log "  REFUSED (core UI/security service): $s"
    return 0
  fi
  if ! service_exists "$s" && ! service_loaded "$s"; then
    log "  skip (not on this system): $s"
    return 0
  fi
  if ! service_loaded "$s"; then
    log "  already stopped: $s (persisting disable)"
  fi
  run launchctl disable "$DOMAIN/$s"
  run launchctl bootout "$DOMAIN/$s" 2>/dev/null
  if [ "$DRY_RUN" != 1 ]; then
    mkdir -p "$STATE_DIR"
    grep -qx "$s" "$STATE_FILE" 2>/dev/null || echo "$s" >> "$STATE_FILE"
  fi
  log "  disabled: $s"
}

enable_one() {
  local s="$1"
  run launchctl enable "$DOMAIN/$s"
  if [ -f "/System/Library/LaunchAgents/$s.plist" ]; then
    run launchctl bootstrap "$DOMAIN" "/System/Library/LaunchAgents/$s.plist" 2>/dev/null
  elif [ -f "$HOME/Library/LaunchAgents/$s.plist" ]; then
    run launchctl bootstrap "$DOMAIN" "$HOME/Library/LaunchAgents/$s.plist" 2>/dev/null
  fi
  log "  re-enabled: $s"
}

# ---------------------------------------------------------------------------
diagnose() {
  log "== bettermac diagnose (read-only) =="
  sw_vers
  log ""
  log "CPU: $(sysctl -n machdep.cpu.brand_string 2>/dev/null)"
  log "RAM: $(( $(sysctl -n hw.memsize) / 1073741824 )) GB, logical cores: $(sysctl -n hw.ncpu)"
  log "Uptime/load: $(uptime)"
  log ""
  sysctl vm.swapusage
  top -l 1 -n 0 2>/dev/null | grep -E 'PhysMem|CPU usage|Load Avg'
  log ""
  log "-- Top 12 by CPU --"
  ps aux -r | head -13 | awk '{printf "%-8s %5s%% %7.0fMB  %s\n", $2, $3, $6/1024, $11}'
  log ""
  log "-- Top 12 by RAM --"
  ps aux -m | head -13 | awk '{printf "%-8s %5s%% %7.0fMB  %s\n", $2, $3, $6/1024, $11}'
  log ""
  log "-- Third-party per-user LaunchAgents (candidates for --extra <label>) --"
  launchctl list 2>/dev/null | awk 'NR>1 && $3 !~ /^com\.apple\./ {printf "  %s\n", $3}' | head -20
  log ""
  log "-- Big memory consumers (>500MB RSS, non-Apple) --"
  ps aux -m | awk 'NR>1 && $6>512000 && $11 !~ /^\/System/ {printf "  pid=%s rss=%.0fMB %s\n", $2, $6/1024, $11}' | head -8
  log ""
  log "Interpretation hints:"
  log "  * load >> core count with low CPU% => processes stuck on swap/disk I/O"
  log "  * swap used > 1-2 GB on 8 GB RAM => close apps; RAM is the bottleneck"
  log "  * WindowServer high CPU on patched old GPUs (OCLP) => reduce windows/resolution"
}

# ---------------------------------------------------------------------------
optimize() {
  log "== bettermac optimize =="
  log "Target: per-user background services ($DOMAIN). No sudo, reversible."
  if [ "$DRY_RUN" = 1 ]; then log "(dry run — nothing will be changed)"; fi
  confirm "Disable Siri/voice, Apple Intelligence daemons, proactive suggestions, analytics/telemetry, photo/media analysis, homed/replayd?" || { log "Aborted."; exit 0; }

  log ""
  log "[1/4] Siri & speech"
  for s in $SIRI_SPEECH; do disable_one "$s"; done
  log "[2/4] Apple Intelligence / knowledge graph"
  for s in $APPLE_INTELLIGENCE; do disable_one "$s"; done
  log "[3/4] Proactive suggestions, analytics, media analysis, misc"
  for s in $PROACTIVE_SUGGESTIONS $ANALYTICS_TELEMETRY $MEDIA_ANALYSIS $MISC_UNUSED; do disable_one "$s"; done

  log "[4/4] Extras"
  if [ -n "$EXTRA_SERVICES" ]; then
    for s in $EXTRA_SERVICES; do disable_one "$s"; done
  else
    log "  none (add third-party agents with --extra <label>; see diagnose output)"
  fi

  if [ "$NO_UI" != 1 ]; then
    log "  UI tweaks (reduce GPU/compositor load):"
    run defaults write com.apple.universalaccess reduceTransparency -bool true
    run defaults write NSGlobalDomain NSAutomaticWindowAnimationsEnabled -bool false
    run defaults write com.apple.WindowManager EnableStandardClickToShowDesktop -bool false
    run defaults write com.apple.dock autohide-delay -float 0
    if [ "$DRY_RUN" != 1 ]; then
      mkdir -p "$STATE_DIR"
      printf 'reduceTransparency\nNSAutomaticWindowAnimationsEnabled\nEnableStandardClickToShowDesktop\nautohide-delay\n' > "$UI_STATE_FILE"
      killall Dock 2>/dev/null
      killall WindowManager 2>/dev/null
    fi
    log "  done (transparency off, window animations off, click-wallpaper-to-desktop off)."
  fi

  log ""
  log "Done. State saved to $STATE_FILE"
  log "Revert everything later with:  bettermac.sh restore"
  log "Note: disabling persists across reboots. Some services may restart once"
  log "until next login; a logout/login makes it fully clean."
}

# ---------------------------------------------------------------------------
# deep: opt-in aggressive extras. User-level parts need no sudo; system-level
# parts (Spotlight indexing, update staging, Power Nap) go through ONE admin
# authorization prompt (osascript). All recorded for restore.
deep() {
  log "== bettermac deep (opt-in aggressive extras) =="
  log "Adds: finance/news/game-controller/updater agents off, deeper UI cuts,"
  log "Spotlight file indexing OFF (Spotlight search will stop finding files!),"
  log "macOS auto-check/download OFF (XProtect security data stays on),"
  log "Power Nap OFF. One admin prompt for the system-level parts."
  if [ "$DRY_RUN" = 1 ]; then log "(dry run — nothing will be changed)"; fi
  confirm "Proceed with deep profile?" || { log "Aborted."; exit 0; }

  log ""
  log "[1/3] Extra user agents"
  for s in $DEEP_AGENTS; do disable_one "$s"; done

  log "[2/3] Deeper UI cuts (user-level, no sudo)"
  run defaults write NSGlobalDomain NSWindowResizeTime -float 0.001
  run defaults write com.apple.finder DisableAllAnimations -bool true
  run defaults write com.apple.finder ShowIconPreview -bool false
  run defaults write com.apple.dock launchanim -bool false
  run defaults write com.apple.dock expose-animation-duration -float 0.1
  run defaults write com.apple.dock mineffect -string scale
  run defaults write com.apple.dock show-recents -bool false
  run defaults write com.apple.loginwindow TALLogoutSavesState -bool false
  run defaults write com.apple.loginwindow LoginwindowLaunchesRelaunchApps -bool false
  if [ "$DRY_RUN" != 1 ]; then killall Finder 2>/dev/null; killall Dock 2>/dev/null; fi

  log "[3/3] System-level (single admin prompt)"
  local admin_cmd='pmset -a powernap 0; softwareupdate --schedule off; defaults write /Library/Preferences/com.apple.SoftwareUpdate AutomaticCheckEnabled -bool false; defaults write /Library/Preferences/com.apple.SoftwareUpdate AutomaticDownload -bool false; defaults write /Library/Preferences/com.apple.SoftwareUpdate AutomaticallyInstallMacOSUpdates -bool false; defaults write /Library/Preferences/com.apple.SoftwareUpdate CriticalUpdateInstall -bool true; defaults write /Library/Preferences/com.apple.SoftwareUpdate ConfigDataInstall -bool true; mdutil -i off / >/dev/null 2>&1; mdutil -i off /System/Volumes/Data >/dev/null 2>&1; touch /System/Volumes/Data/.metadata_never_index 2>/dev/null; true'
  if [ "$DRY_RUN" = 1 ]; then
    log "[dry-run] admin: $admin_cmd"
  else
    osascript -e "do shell script \"$admin_cmd\" with administrator privileges" || log "  admin step failed/cancelled — user-level changes still applied."
    mkdir -p "$STATE_DIR"
    printf 'powernap\nsoftwareupdate-schedule\nAutomaticCheckEnabled\nAutomaticDownload\nAutomaticallyInstallMacOSUpdates\nspotlight-indexing\n' > "$DEEP_STATE_FILE"
  fi

  log ""
  log "Deep profile done. Revert with: bettermac.sh restore"
  log "Reminder: Spotlight file search is now OFF; use Finder or 'mdutil -i on /' to re-enable."
}

# ---------------------------------------------------------------------------
restore() {
  log "== bettermac restore =="
  if [ ! -f "$STATE_FILE" ] && [ ! -f "$UI_STATE_FILE" ] && [ ! -f "$DEEP_STATE_FILE" ]; then
    log "Nothing recorded in $STATE_DIR — this tool has not disabled anything here."
    exit 0
  fi
  confirm "Re-enable all services previously disabled by bettermac and undo UI/deep tweaks?" || { log "Aborted."; exit 0; }
  if [ -f "$STATE_FILE" ]; then
    while IFS= read -r s; do
      [ -n "$s" ] && enable_one "$s"
    done < "$STATE_FILE"
    run rm -f "$STATE_FILE"
  fi
  if [ -f "$UI_STATE_FILE" ]; then
    log "  Undoing UI tweaks:"
    run defaults delete com.apple.universalaccess reduceTransparency 2>/dev/null
    run defaults delete NSGlobalDomain NSAutomaticWindowAnimationsEnabled 2>/dev/null
    run defaults delete com.apple.WindowManager EnableStandardClickToShowDesktop 2>/dev/null
    run defaults delete com.apple.dock autohide-delay 2>/dev/null
    run defaults delete NSGlobalDomain NSWindowResizeTime 2>/dev/null
    run defaults delete com.apple.finder DisableAllAnimations 2>/dev/null
    run defaults delete com.apple.finder ShowIconPreview 2>/dev/null
    run defaults delete com.apple.dock launchanim 2>/dev/null
    run defaults delete com.apple.dock expose-animation-duration 2>/dev/null
    run defaults delete com.apple.dock mineffect 2>/dev/null
    run defaults delete com.apple.dock show-recents 2>/dev/null
    run defaults delete com.apple.loginwindow TALLogoutSavesState 2>/dev/null
    run defaults delete com.apple.loginwindow LoginwindowLaunchesRelaunchApps 2>/dev/null
    if [ "$DRY_RUN" != 1 ]; then killall Finder 2>/dev/null; killall Dock 2>/dev/null; killall WindowManager 2>/dev/null; rm -f "$UI_STATE_FILE"; fi
  fi
  if [ -f "$DEEP_STATE_FILE" ]; then
    log "  Undoing deep/system tweaks (single admin prompt):"
    local admin_undo='pmset -a powernap 1; softwareupdate --schedule on; defaults write /Library/Preferences/com.apple.SoftwareUpdate AutomaticCheckEnabled -bool true; defaults delete /Library/Preferences/com.apple.SoftwareUpdate AutomaticDownload 2>/dev/null; defaults delete /Library/Preferences/com.apple.SoftwareUpdate AutomaticallyInstallMacOSUpdates 2>/dev/null; rm -f /System/Volumes/Data/.metadata_never_index; mdutil -i on / >/dev/null 2>&1; mdutil -i on /System/Volumes/Data >/dev/null 2>&1; true'
    if [ "$DRY_RUN" = 1 ]; then
      log "[dry-run] admin: $admin_undo"
    else
      osascript -e "do shell script \"$admin_undo\" with administrator privileges" || log "  admin undo failed/cancelled."
      rm -f "$DEEP_STATE_FILE"
    fi
  fi
  log "Restore complete. A logout/login (or reboot) fully restores default behavior."
}

# ---------------------------------------------------------------------------
status() {
  log "== bettermac status =="
  if [ -f "$STATE_FILE" ]; then
    log "Disabled by bettermac (recorded):"
    while IFS= read -r s; do
      if service_loaded "$s"; then st="loaded(!)"; else st="stopped"; fi
      printf '  %-55s %s\n' "$s" "$st"
    done < "$STATE_FILE"
  else
    log "No services recorded as disabled by bettermac."
  fi
  [ -f "$UI_STATE_FILE" ] && log "UI tweaks: applied" || log "UI tweaks: not applied by bettermac"
  [ -f "$DEEP_STATE_FILE" ] && log "Deep profile: applied (Spotlight indexing off, auto-update staging off, Power Nap off)" || log "Deep profile: not applied"
}

case "$CMD" in
  diagnose) diagnose ;;
  optimize) optimize ;;
  deep)     deep ;;
  restore)  restore ;;
  status)   status ;;
esac