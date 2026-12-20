#!/system/bin/sh
# This is the service script of Kavacha
# It is executed during device boot

# ==================== Variables ====================
MODDIR="${0%/*}"
persist_dir="/data/adb/Kavacha"
legacy_persist_dir="/data/adb/Re-Malwack"
zn_module_dir="/data/adb/modules/hostsredirect"
system_hosts="/system/etc/hosts"
is_zn_detected=0
FALLBACK_SCRIPT="$persist_dir/auto_update_fallback.sh"
PATH=/data/adb/ap/bin:/data/adb/ksu/bin:/data/adb/magisk:/data/data/com.termux/files/usr/bin:$PATH
JOB_DIR="$persist_dir/auto_update"
JOB_FILE="$JOB_DIR/root"
LOGFILE="$persist_dir/logs/service.log"
kavachaExec=true

# Migrate legacy Re-Malwack data directory if kavacha.sh has not run yet
if [ ! -d "$persist_dir" ] && [ -d "$legacy_persist_dir" ]; then
    mv "$legacy_persist_dir" "$persist_dir" 2>/dev/null || cp -a "$legacy_persist_dir" "$persist_dir" 2>/dev/null || true
fi

# ==================== Preparation ====================
# Load Kavacha core functions
. "$MODDIR/kavacha_functions.sh"

# Creating runtime directories in case they do not exist
mkdir -p "$persist_dir/logs" "$persist_dir/counts" "$persist_dir/profiles" "$persist_dir/cache"

# Remove previous logs (preserve dns.log, Zygisk companion may already have it open)
find "$persist_dir/logs" -maxdepth 1 -type f ! -name 'dns.log' -delete 2>/dev/null

# Log errors
exec 2>>"$persist_dir/logs/service.log"

# Sourcing config file and applying safe defaults
[ -f "$persist_dir/config.sh" ] && . "$persist_dir/config.sh"
profile="${profile:-default}"
daily_update="${daily_update:-0}"
auto_update_interval="${auto_update_interval:-12}"
dns_logging="${dns_logging:-0}"
action_mode="${action_mode:-0}"
adblock_switch="${adblock_switch:-0}"
for bl in porn gambling fakenews social trackers safebrowsing; do
    eval "block_${bl}=\${block_${bl}:-0}"
done

# Log module version and service start
version=$(grep '^version=' "$MODDIR/module.prop" 2>/dev/null | cut -d= -f2-)
log_message INFO "service.sh Started"
log_message INFO "Kavacha Version: $version"

# Check if zygisk host redirect module is enabled
if [ -d "$zn_module_dir" ] && [ ! -f "$zn_module_dir/disable" ] && [ ! -f "$zn_module_dir/remove" ]; then
    is_zn_detected=1
    hosts_file="/data/adb/hostsredirect/hosts"
    log_message INFO "Zygisk host redirect module detected, using /data/adb/hostsredirect/hosts as target hosts file"
else
    hosts_file="$MODDIR/system/etc/hosts"
    log_message INFO "Using standard mount method with $MODDIR/system/etc/hosts"
fi

# Module status determination preparations
mount_failed=0
remount_hosts || mount_failed=1
mkdir -p "$persist_dir/counts"
refresh_blocked_counts
last_mod=$(stat -c '%y' "$hosts_file" 2>/dev/null | cut -d'.' -f1)
log_message INFO "System hosts entries count: $blocked_sys"
log_message INFO "Module hosts entries count: $blocked_mod"
log_message INFO "Last hosts file update was in: $last_mod"
if [ -s "$persist_dir/custom_rules.txt" ]; then
    custom_entries=$(awk 'NF && $1 !~ /^#/ { n++ } END { print n + 0 }' "$persist_dir/custom_rules.txt")
else
    custom_entries=0
fi
log_message INFO "Custom rules entries count: $custom_entries"
if [ -s "$persist_dir/blacklist.txt" ]; then
    blacklist_count=$(awk 'NF && $1 !~ /^#/ { n++ } END { print n + 0 }' "$persist_dir/blacklist.txt")
else
    blacklist_count=0
fi
log_message INFO "Blacklist entries count: $blacklist_count"
if [ -s "$persist_dir/whitelist.txt" ]; then
    whitelist_count=$(awk 'NF && $1 !~ /^#/ { n++ } END { print n + 0 }' "$persist_dir/whitelist.txt")
else
    whitelist_count=0
fi
log_message INFO "Whitelist entries count: $whitelist_count"
if [ -f "$persist_dir/counts/sources.counts" ]; then
    while IFS="|" read -r src count; do
        if [ -n "$src" ] && [ -n "$count" ]; then
            log_message INFO "Host source $src has $count entries"
        fi
    done < "$persist_dir/counts/sources.counts"
fi

identify_enabled_blocklists

if [ -f "$persist_dir/counts/blocklists.counts" ]; then
    while IFS="|" read -r bl count; do
        if [ -n "$bl" ] && [ -n "$count" ]; then
            log_message INFO "Blocklist $bl has $count entries"
        fi
    done < "$persist_dir/counts/blocklists.counts"
fi

# ==================== Main script logic ====================

# Helper: expose the CLI in a manager bin directory
link_cli() {
    local bindir="$1" name
    [ -n "$bindir" ] && [ -d "$bindir" ] || return 0
    for name in kavacha rmlwk; do
        if [ ! -e "$bindir/$name" ] && [ ! -L "$bindir/$name" ]; then
            ln -sf "$MODDIR/kavacha.sh" "$bindir/$name" 2>/dev/null && log_message SUCCESS "symlink created at $bindir/$name"
        fi
    done
}

# Symlink kavacha (and legacy rmlwk alias) to manager path
if [ "$KSU" = "true" ]; then
    log_message INFO "Root manager: KernelSU"
    link_cli "/data/adb/ksu/bin"
elif [ "$APATCH" = "true" ]; then
    log_message INFO "Root manager: APatch"
    link_cli "/data/adb/ap/bin"
else
    log_message INFO "Root manager: Magisk"
    magisktmp=""
    [ -w /sbin ] && magisktmp=/sbin
    [ -w /debug_ramdisk ] && magisktmp=/debug_ramdisk
    [ -n "$magisktmp" ] && link_cli "$magisktmp"
    link_cli "/data/adb/magisk"
fi

if [ "$dns_logging" = "1" ]; then
    # Ensure log file exists with proper permissions before Zygisk hooks init
    touch "$persist_dir/logs/dns.log"
    chmod 0666 "$persist_dir/logs/dns.log"
    log_message SUCCESS "DNS logger initialized successfully."
else
    [ -f "$persist_dir/logs/dns.log" ] && rm -f "$persist_dir/logs/dns.log" 2>/dev/null
fi

# Clear one-shot flags
rm -f "$persist_dir/reboot_required"

# Apply module status into module.prop
update_status

# Check if auto-update is enabled
if [ "$daily_update" = "1" ]; then
    if [ -f "$FALLBACK_SCRIPT" ]; then
        log_message INFO "Auto update enabled (fallback mode), ensuring fallback script is running."
        fallback_pid=$(cat "$persist_dir/logs/auto_update.pid" 2>/dev/null)
        if [ -n "$fallback_pid" ] && kill -0 "$fallback_pid" 2>/dev/null; then
            log_message INFO "Fallback auto update script already running (PID: $fallback_pid)."
        else
            if command -v nohup >/dev/null 2>&1; then
                nohup sh "$FALLBACK_SCRIPT" >/dev/null 2>&1 &
            else
                sh "$FALLBACK_SCRIPT" >/dev/null 2>&1 &
            fi
            sleep 1
            fallback_pid=$(cat "$persist_dir/logs/auto_update.pid" 2>/dev/null)
            if [ -z "$fallback_pid" ] || ! kill -0 "$fallback_pid" 2>/dev/null; then
                # In case the fallback script failed to start again after a reboot,
                # disable auto update to prevent further issues.
                log_message ERROR "Failed to start fallback auto update script, disabling auto update completely..."
                rm -f "$FALLBACK_SCRIPT"
                setConfigProperty "daily_update" "0"
            fi
        fi
    elif [ -f "$JOB_FILE" ]; then
        log_message INFO "Auto update enabled (cron mode), verifying crond existence."
        if CRON_PROVIDER=$(detect_cron_provider); then
            if [ -n "$(find_our_crond_pids "$JOB_DIR" | head -n 1)" ]; then
                log_message INFO "crond is already running for $JOB_DIR"
            else
                CROND=$(cron_cmd crond)
                log_message INFO "Using $CRON_PROVIDER applets."
                $CROND -b -c "$JOB_DIR" -L "$persist_dir/logs/auto_update-cron.log"
                sleep 1.5
                CROND_PID="$(find_our_crond_pids "$JOB_DIR" | head -n 1 || true)"
                if [ -n "$CROND_PID" ]; then
                    log_message SUCCESS "Crond started! PID: $CROND_PID"
                else
                    log_message ERROR "Failed to start crond."
                fi
            fi
        else
            log_message WARN "No cron provider detected at boot."
        fi
    else
        # Config says enabled but no scheduler artifact exists (e.g. after update) - recreate fallback loop
        log_message WARN "Auto update enabled but scheduler is missing, recreating fallback scheduler."
        case "$auto_update_interval" in ''|*[!0-9]*) auto_update_interval=12 ;; esac
        [ "$auto_update_interval" -ge 1 ] && [ "$auto_update_interval" -le 24 ] || auto_update_interval=12
        auto_update_fallback "$auto_update_interval" || log_message ERROR "Failed to recreate auto update scheduler."
    fi
fi

log_message INFO "$status_msg"
log_message INFO "service.sh Finished."
