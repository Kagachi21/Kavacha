#!/system/bin/sh

# Kavacha main script
# Everything in this module relies on this script: customize.sh, action.sh and WebUI.
# Based on Re-Malwack by ZG089, reworked as Kavacha.

# shellcheck disable=SC3043,SC3009,SC2068,SC2112

# ==================== Global vars ====================
quiet_mode=0
is_zn_detected=0
MODID="Kavacha"
persist_dir="/data/adb/Kavacha"
legacy_persist_dir="/data/adb/Re-Malwack"
zn_module_dir="/data/adb/modules/hostsredirect"
REALPATH=$(readlink -f "$0")
MODDIR=$(dirname "$REALPATH")
system_hosts="/system/etc/hosts"
tmp_hosts="/data/local/tmp/hosts"
version=$(grep '^version=' "$MODDIR/module.prop" 2>/dev/null | cut -d= -f2-)

# Migrate data from legacy Re-Malwack install (if any)
if [ ! -d "$persist_dir" ] && [ -d "$legacy_persist_dir" ]; then
    mv "$legacy_persist_dir" "$persist_dir" 2>/dev/null || cp -a "$legacy_persist_dir" "$persist_dir" 2>/dev/null || true
fi

# Determine action name for the log file
action_name="unknown"
if [ $# -gt 0 ]; then
    raw_arg1="$1"
    raw_arg2="${2:-}"
    arg1_clean="${raw_arg1##-}"
    arg1_clean="${arg1_clean##-}"
    if [ -n "$raw_arg2" ] && ! printf '%s' "$raw_arg2" | grep -q '^-'; then
        case "$raw_arg1" in
            --block-*|-bp|-bg|-bf|-bs|-bt|-bsb)
                case "$raw_arg1" in
                    --block-*) block_name="${arg1_clean#block-}" ;;
                    -bp) block_name="porn" ;;
                    -bg) block_name="gambling" ;;
                    -bf) block_name="fakenews" ;;
                    -bs) block_name="social" ;;
                    -bt) block_name="trackers" ;;
                    -bsb) block_name="safebrowsing" ;;
                esac
                action_name="blocklist-${raw_arg2}-${block_name}"
                ;;
            *)
                arg2_clean=$(printf '%s' "$raw_arg2" | cut -c 1-15 | tr -d '[:space:]/\\*?"<>|')
                action_name="${arg1_clean}-${arg2_clean}"
                ;;
        esac
    else
        action_name="${arg1_clean}"
    fi
fi

LOGFILE="$persist_dir/logs/kavacha_${action_name}_$(date +%Y-%m-%d_%H%M%S).log"
kavachaExec=true

# ==================== Bootstrap ====================
mkdir -p "$persist_dir/logs" "$persist_dir/profiles" "$persist_dir/counts" "$persist_dir/cache"

# Source config (if present) and fill safe defaults for missing keys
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

# Source core functions
. "$MODDIR/kavacha_functions.sh"

# Determine target hosts (zn-hostsredirect / default)
if [ -d "$zn_module_dir" ] && [ ! -f "$zn_module_dir/disable" ] && [ ! -f "$zn_module_dir/remove" ]; then
    is_zn_detected=1
    hosts_file="/data/adb/hostsredirect/hosts"
    log_message "Zygisk host redirect module detected, using /data/adb/hostsredirect/hosts as target hosts file"
else
    hosts_file="$MODDIR/system/etc/hosts"
    log_message "Using standard mount method with $hosts_file"
fi

# Refresh module status
if [ "$WEBUI" = "true" ]; then
    refresh_blocked_counts
fi
update_status

# Log module version and user profiles
log_message "Running Kavacha version $version"

user_profiles=""
for p in "$persist_dir/profiles/"*.txt; do
    [ -f "$p" ] || continue
    name=$(basename "$p" .txt)
    case "$name" in *_added|*_removed) continue ;; esac
    user_profiles="$user_profiles $name"
done
if [ -n "$user_profiles" ]; then
    log_message "Found user profile(s):${user_profiles}"
fi

# ==================== Error logging ====================
exec 2>>"$LOGFILE"

set -e
trap '
exit_code=$?
timestamp=$(date +"%Y-%m-%d %I:%M:%S %p")

if [ "$exit_code" -ne 0 ] && [ -f "$LOGFILE" ]; then
    NEW_LOGFILE="${LOGFILE%.log}_ERROR.log"
    mv "$LOGFILE" "$NEW_LOGFILE" 2>/dev/null || true
    LOGFILE="$NEW_LOGFILE"
fi

case $exit_code in
    0)   msg="Script ran successfully ✅ - No errors" ;;
    1)   msg="General error at line $LINENO ❌" ;;
    126) msg="Command at line $LINENO invoked cannot execute ❌" ;;
    127) msg="Command at line $LINENO not found ❌" ;;
    137) msg="Killed (SIGKILL / OOM) ❌" ;;
    *)   msg="Unknown error at line $LINENO ❌ (code $exit_code)" ;;
esac

rm -f "${tmp_hosts}"* "${persist_dir}"/.sources.* "${persist_dir}"/.whitelist.* 2>/dev/null || true
echo "[$timestamp] - [$msg]" >> "$LOGFILE" 2>/dev/null || true
' EXIT

# Check for --quiet argument
for arg in "$@"; do
    if [ "$arg" = "--quiet" ]; then
        quiet_mode=1
        break
    fi
done

# Show banner if not running from Magisk Manager / quiet mode is disabled
if [ -z "$MAGISKTMP" ] && [ "$quiet_mode" = 0 ]; then
    kavacha_banner
fi

log_message INFO "========== End of pre-main logic =========="

# ==================== Main Logic ====================
case "$(tolower "${1:-}")" in
    --profile|-p)
        profile_name="${2:-}"
        available_profiles=""
        for p in "$MODDIR/profiles/"*.txt "$persist_dir/profiles/"*.txt; do
            [ -f "$p" ] || continue
            name=$(basename "$p" .txt)
            case "$name" in *_added|*_removed) continue ;; esac
            case " $available_profiles " in *" $name "*) continue ;; esac
            available_profiles="$available_profiles $name"
        done

        valid=0
        if [ -n "$profile_name" ]; then
            case "$profile_name" in
                *[!A-Za-z0-9_-]*) valid=0 ;;
                *) case " $available_profiles " in *" $profile_name "*) valid=1 ;; esac ;;
            esac
        fi
        if [ "$valid" -ne 1 ]; then
            echo "[!] Invalid profile or missing argument."
            echo "[i] Available profiles:$available_profiles"
            exit 1
        fi

        apply_profile_sources "$profile_name" 1 || abort "Failed to load profile $profile_name."
        setConfigProperty "profile" "$profile_name"
        profile="$profile_name"
        log_message SUCCESS "Profile switched to $profile_name."
        echo "[✓] Profile switched to $profile_name. Please update hosts to apply changes."
        update_status
        ;;

    --reset-profile|-rp)
        profile_name="${2:-}"
        if [ -z "$profile_name" ]; then
            echo "[!] Missing argument. Usage: kavacha --reset-profile <profile_name>"
            exit 1
        fi
        case "$profile_name" in
            *[!A-Za-z0-9_-]*) abort "Invalid profile name: $profile_name" ;;
        esac
        rm -f "$persist_dir/profiles/${profile_name}_added.txt" "$persist_dir/profiles/${profile_name}_removed.txt"
        if [ "${profile:-}" = "$profile_name" ]; then
            apply_profile_sources "$profile_name" 0 || true
            update_status
        fi
        log_message SUCCESS "Reset customizations for profile $profile_name."
        echo "[✓] Reset customizations for profile $profile_name."
        ;;

    --adblock-switch|-as)
        pause_protections
        ;;

    --reset|-r)
        start_time=$(get_current_time)
        is_protection_paused && abort "Ad-block is paused. Please resume before running this command."
        is_default_hosts && abort "Hosts has been already reset."
        log_message "Resetting hosts command triggered, resetting..."
        echo "[*] Reverting the changes..."
        printf "127.0.0.1 localhost\n::1 localhost\n" > "$hosts_file"

        # Re-add blacklist entries and custom rules after reset if they exist
        if [ -s "$persist_dir/blacklist.txt" ]; then
            echo "[*] Reinserting blacklist entries after reset..."
            apply_blacklist
        fi
        apply_custom_rules
        chmod 644 "$hosts_file"

        # Reset blocklist flags and counts to 0
        sed -i 's/^block_\(.*\)=.*/block_\1=0/' "$persist_dir/config.sh"
        : > "$persist_dir/counts/blocklists.counts"
        for bl in porn gambling fakenews social trackers safebrowsing; do
            eval "block_${bl}=0"
        done
        refresh_blocked_counts
        update_status
        log_message SUCCESS "Successfully reset hosts."
        end_time=$(get_current_time)
        log_duration "Resetting hosts" "$start_time" "$end_time"
        echo "[✓] Successfully reverted hosts."
        ;;

    --export-logs|-e)
        export_logs
        ;;

    --dns-logging|-dl)
        status="${2:-}"
        case "$status" in
            enable)
                if [ "${dns_logging:-0}" = "1" ]; then
                    echo "[i] DNS logging is already enabled"
                    exit 0
                fi
                echo "[*] Enabling DNS Logging..."
                log_message "Enabling DNS Logging"
                setConfigProperty "dns_logging" "1"
                if [ -d "$MODDIR/zygisk_opt" ]; then
                    mv "$MODDIR/zygisk_opt" "$MODDIR/zygisk"
                elif [ ! -d "$MODDIR/zygisk" ]; then
                    echo "[!] Zygisk binaries are not bundled in this build; DNS logging needs a build with Zygisk support."
                    log_message WARN "Zygisk binaries missing, DNS logging will not work until they are installed."
                fi
                mkdir -p "$persist_dir/logs" "$persist_dir/counts"
                touch "$persist_dir/logs/dns.log"
                chmod 666 "$persist_dir/logs/dns.log"
                touch "$persist_dir/reboot_required"
                echo "[✓] DNS logging enabled. Please reboot your device."
                log_message SUCCESS "DNS logging enabled, zygisk setup complete."
                update_status
                ;;
            disable)
                if [ "${dns_logging:-0}" = "0" ]; then
                    echo "[i] DNS logging is already disabled"
                    exit 0
                fi
                echo "[*] Disabling DNS Logging..."
                log_message "Disabling DNS Logging"
                setConfigProperty "dns_logging" "0"
                if [ -d "$MODDIR/zygisk" ]; then
                    mv "$MODDIR/zygisk" "$MODDIR/zygisk_opt"
                fi
                touch "$persist_dir/reboot_required"
                echo "[✓] DNS logging disabled. Please reboot your device."
                log_message SUCCESS "DNS logging disabled, zygisk components removed."
                update_status
                ;;
            *)
                echo "[!] Invalid argument for --dns-logging. Please use 'enable' or 'disable'."
                exit 1
                ;;
        esac
        ;;

    --block-porn|-bp|--block-gambling|-bg|--block-fakenews|-bf|--block-social|-bs|--block-trackers|-bt|--block-safebrowsing|-bsb)
        is_protection_paused && abort "Ad-block is paused. Please resume before running this command."
        start_time=$(get_current_time)
        case "$1" in
            --block-porn|-bp) block_type="porn" ;;
            --block-gambling|-bg) block_type="gambling" ;;
            --block-fakenews|-bf) block_type="fakenews" ;;
            --block-social|-bs) block_type="social" ;;
            --block-trackers|-bt) block_type="trackers" ;;
            --block-safebrowsing|-bsb) block_type="safebrowsing" ;;
        esac
        status="${2:-enable}"
        case "$status" in
            disable|0|off|false) enable_flag=0 ;;
            enable|1|on|true)    enable_flag=1 ;;
            *)
                echo "[!] Invalid argument '$status' for $1. Use 'enable' or 'disable'."
                exit 1
                ;;
        esac
        eval "block_toggle=\${block_${block_type}:-0}"
        if [ "$enable_flag" = "0" ] && [ "$block_toggle" = "0" ]; then
            echo "[i] $block_type block is already disabled"
            exit 0
        fi
        if [ "$enable_flag" = "1" ] && [ "$block_toggle" = "1" ]; then
            echo "[!] $block_type block is already enabled"
            exit 0
        fi

        if [ "$enable_flag" = "0" ]; then
            log_message "Disabling ${block_type} blocklist has been initiated."
            echo "[*] Disabling ${block_type} blocklist has been initiated."
            block_content "$block_type" 0
            log_message SUCCESS "Disabled ${block_type} blocklist successfully."
            echo "[✓] Disabled ${block_type} blocklist successfully."
        else
            log_message "Enabling block entries for $block_type has been initiated."
            echo "[*] Enabling block entries for ${block_type} has been initiated."
            block_content "$block_type" 1
            log_message SUCCESS "Enabled ${block_type} blocklist successfully."
            echo "[✓] Enabled ${block_type} blocklist successfully."
        fi
        eval "block_${block_type}=\$enable_flag"
        refresh_blocked_counts
        update_status
        end_time=$(get_current_time)
        log_duration "Toggling ${block_type} blocklist" "$start_time" "$end_time"
        ;;

    --whitelist|-w)
        start_time=$(get_current_time)
        is_protection_paused && abort "Ad-block is paused. Please resume before running this command."
        [ -f "$persist_dir/mode_ready" ] && abort "Idle protection is active. Please update hosts to apply changes and disable idle mode."
        is_default_hosts && abort "You cannot whitelist links while hosts is reset."
        if [ $# -lt 3 ] || { [ "${2:-}" != "add" ] && [ "${2:-}" != "remove" ]; }; then
            echo "[!] Invalid arguments for --whitelist|-w"
            echo "[i] Usage: kavacha --whitelist|-w <add|remove> [domain1] [domain2] ..."
            echo "[i] Examples:"
            echo "  kavacha -w add example.com           # Add domain to the whitelist"
            echo "  kavacha --whitelist add *.example.com # Add subdomain wildcard to whitelist"
            echo "  kavacha -w add *something            # Add suffix wildcard to whitelist"
            echo "  kavacha --whitelist add something*   # Add prefix wildcard to whitelist"
            echo "  kavacha --whitelist remove example.com # Remove domain from whitelist"
            echo "  kavacha -w add domain1.com domain2.com domain3.com # Add multiple domains to whitelist"
            display_whitelist=$(cat "$persist_dir/whitelist.txt" 2>/dev/null || true)
            [ -n "$display_whitelist" ] && echo -e "Current whitelist:\n$display_whitelist" || echo "Current whitelist: no saved whitelist"
            exit 1
        fi
        action="$2"
        shift 2
        touch "$persist_dir/whitelist.txt"

        if [ "$action" = "add" ]; then
            added_total=""
            for raw_input in "$@"; do
                host=$(sanitize_domain "$raw_input")
                case "$host" in
                    *.*|*\**) : ;;
                    *)
                        echo "[!] Invalid domain input: $raw_input"
                        echo "[i] Valid domain input examples: 'domain.com', '*.domain.com', '*something', 'something*'"
                        continue
                        ;;
                esac

                # Ensure the domain is not already blacklisted
                if grep -Fxq -- "$host" "$persist_dir/blacklist.txt" 2>/dev/null; then
                    echo "[!] Cannot whitelist $raw_input, it already exists in blacklist."
                    continue
                fi

                # Already whitelisted (exact)
                if grep -Fxq -- "$host" "$persist_dir/whitelist.txt" 2>/dev/null; then
                    echo "[i] $raw_input is already whitelisted"
                    continue
                fi

                case "$host" in
                    \*\.*) # Subdomain: *.domain.com
                        domain="${host#*.}"
                        esc_domain=$(regex_escape "$domain")
                        pattern="^[^.]+\\.${esc_domain}\$"
                        match_type="subdomain"
                        ;;
                    \**) # Suffix: *something
                        suffix="${host#\*}"
                        esc_suffix=$(regex_escape "$suffix")
                        pattern="^.*${esc_suffix}\$"
                        match_type="suffix"
                        ;;
                    *\*) # Prefix: something*
                        prefix="${host%\*}"
                        esc_prefix=$(regex_escape "$prefix")
                        pattern="^${esc_prefix}.*\$"
                        match_type="prefix"
                        ;;
                    *) # Exact
                        domain="$host"
                        match_type="exact"
                        ;;
                esac

                if [ "$match_type" = "exact" ]; then
                    matched_domains=$(awk -v d="$domain" '$1 == "0.0.0.0" && NF >= 2 && tolower($2) == tolower(d) { print $2 }' "$hosts_file" | sort -u)
                    ensure_trailing_newline "$persist_dir/whitelist.txt"
                    printf '%s\n' "$domain" >> "$persist_dir/whitelist.txt"
                    if [ -z "$matched_domains" ]; then
                        echo "[i] $raw_input is not found in hosts, adding to whitelist anyway."
                        log_message "Whitelisted (exact): $raw_input - (not found in hosts)"
                        echo "[*] Whitelisting (exact): $raw_input"
                    else
                        wl_tmp="$persist_dir/tmp.hosts.$$"
                        awk -v d="$domain" '!($1 == "0.0.0.0" && NF >= 2 && tolower($2) == tolower(d))' "$hosts_file" > "$wl_tmp" \
                            && cat "$wl_tmp" > "$hosts_file"
                        rm -f "$wl_tmp"
                        apply_custom_rules
                        log_message "Whitelisted (exact): $raw_input."
                        echo "[*] Whitelisting (exact): $raw_input"
                        echo "[i] Removed from hosts and added to whitelist: $domain"
                    fi
                    added_total="$added_total $raw_input"
                else
                    matched_domains=$(awk -v re="$pattern" '$1 == "0.0.0.0" && NF >= 2 && tolower($2) ~ re { print $2 }' "$hosts_file" | sort -u)

                    # Remove blacklisted entries from the match set
                    if [ -n "$matched_domains" ] && [ -s "$persist_dir/blacklist.txt" ]; then
                        matched_domains=$(printf '%s\n' "$matched_domains" | grep -Fvxf "$persist_dir/blacklist.txt" || true)
                    fi

                    # Always persist the wildcard pattern so future hosts updates honour it
                    ensure_trailing_newline "$persist_dir/whitelist.txt"
                    printf '%s\n' "$host" >> "$persist_dir/whitelist.txt"

                    if [ -z "$matched_domains" ]; then
                        echo "[i] No matches found for $raw_input in current hosts, added wildcard pattern to whitelist anyway."
                        log_message "Whitelisted ($match_type): $raw_input - (no current matches)"
                        echo "[*] Whitelisting ($match_type): $raw_input"
                        added_total="$added_total $raw_input"
                        continue
                    fi

                    echo "[*] Whitelisting ($match_type): $raw_input"
                    matches_tmp="$persist_dir/tmp.matches.$$"
                    wl_tmp="$persist_dir/tmp.hosts.$$"
                    printf '%s\n' "$matched_domains" | awk '{ print "0.0.0.0 " $0 }' > "$matches_tmp"
                    grep -Fvxf "$matches_tmp" "$hosts_file" > "$wl_tmp" || true
                    cat "$wl_tmp" > "$hosts_file"
                    rm -f "$wl_tmp" "$matches_tmp"
                    apply_custom_rules

                    added_total="$added_total $raw_input"
                    log_message "Whitelisted ($match_type): $raw_input. Domains: $matched_domains"
                    echo "[i] Added the following domain(s) to whitelist and removed from hosts:"
                    printf " - %s\n" $matched_domains
                fi
            done

            if [ -z "$added_total" ]; then
                abort "No domains were whitelisted. Each domain was either already whitelisted, blacklisted, or not found in hosts."
            fi

            # Deduplicate whitelist file
            tmpf="$persist_dir/.whitelist.sorted.$$"
            sort -u "$persist_dir/whitelist.txt" > "$tmpf" && mv -f "$tmpf" "$persist_dir/whitelist.txt"

            added_count=$(echo "$added_total" | wc -w)
            log_message SUCCESS "Whitelisted $added_count entries:$added_total"
            echo "[✓] Whitelisted $added_count domain(s)."
            update_status
            end_time=$(get_current_time)
            log_duration "Adding to whitelist bulk" "$start_time" "$end_time"
        else
            if [ $# -lt 1 ]; then
                echo "[!] No domains/patterns provided to remove."
                exit 1
            fi

            removed_total=""
            for raw in "$@"; do
                host=$(sanitize_domain "$raw")
                if [ -z "$host" ]; then
                    echo "[!] Invalid input: $raw"
                    continue
                fi

                suffix_wildcard=0
                glob_mode=0
                case "$host" in
                    \*\.*|.*) suffix_wildcard=1 ;;
                    *\**) glob_mode=1 ;;
                esac

                base="$host"
                [ "$suffix_wildcard" -eq 1 ] && base="${base#*.}"
                esc_base=$(regex_escape "$base")

                if [ "$suffix_wildcard" -eq 1 ]; then
                    dom_re="^[^.]+\\.${esc_base}$"
                elif [ "$glob_mode" -eq 1 ]; then
                    dom_re="^$(printf '%s' "$esc_base" | sed 's/\\\*/.*/g')$"
                else
                    dom_re="^${esc_base}$"
                fi

                matches=$(awk -v re="$dom_re" -v h="$host" 'tolower($0) ~ re || tolower($0) == tolower(h)' "$persist_dir/whitelist.txt" || true)
                if [ -z "$matches" ]; then
                    echo "[i] No whitelist matches for: $raw"
                    continue
                fi

                echo "[*] Removing from whitelist: $raw"
                removed_total="$removed_total $matches"

                tmpf="$persist_dir/.whitelist.$$"
                awk -v re="$dom_re" -v h="$host" 'tolower($0) !~ re && tolower($0) != tolower(h)' "$persist_dir/whitelist.txt" > "$tmpf" \
                    && mv -f "$tmpf" "$persist_dir/whitelist.txt"
            done

            if [ -z "$removed_total" ]; then
                echo "[!] Nothing was removed from whitelist."
                exit 1
            fi

            # Re-block once at the end (preserving hosts file inode)
            wl_tmp="$persist_dir/tmp.hosts.$$"
            cp -f "$hosts_file" "$wl_tmp"
            for dom in $removed_total; do
                case "$dom" in *\**) continue ;; esac
                if ! awk -v d="$dom" '$1 == "0.0.0.0" && NF >= 2 && tolower($2) == tolower(d) { f = 1 } END { exit(f ? 0 : 1) }' "$wl_tmp"; then
                    printf '0.0.0.0 %s\n' "$dom" >> "$wl_tmp"
                fi
            done
            cat "$wl_tmp" > "$hosts_file"
            rm -f "$wl_tmp"

            removed_count=$(echo "$removed_total" | wc -w)
            log_message SUCCESS "Unwhitelisted $removed_count entries: $removed_total"
            echo "[✓] Removed $removed_count domain(s) from whitelist and re-blocked them."
            update_status
            end_time=$(get_current_time)
            log_duration "Removing from whitelist:$removed_total" "$start_time" "$end_time"
        fi
        ;;

    --blacklist|-b)
        start_time=$(get_current_time)
        is_protection_paused && abort "Ad-block is paused. Please resume before running this command."
        option="${2:-}"
        shift $(( $# < 2 ? $# : 2 ))
        touch "$persist_dir/blacklist.txt"

        if { [ "$option" != "add" ] && [ "$option" != "remove" ]; } || [ $# -eq 0 ]; then
            echo "Usage: kavacha --blacklist, -b <add/remove> <domain1> [domain2] [domain3] ..."
            display_blacklist=$(cat "$persist_dir/blacklist.txt" 2>/dev/null || true)
            [ -n "$display_blacklist" ] && echo -e "Current blacklist:\n$display_blacklist" || echo "Current blacklist: no saved blacklist"
            exit 1
        fi

        if [ "$option" = "add" ]; then
            added_total=""
            for raw_input in "$@"; do
                domain=$(sanitize_domain "$raw_input")
                if ! printf '%s' "$domain" | grep -qiE '^[a-z0-9.-]+\.[a-z]{2,}$'; then
                    echo "[!] Invalid domain: $domain"
                    echo "Example valid domain: example.com"
                    continue
                fi

                if grep -Fxq -- "$domain" "$persist_dir/whitelist.txt" 2>/dev/null; then
                    echo "[!] Cannot blacklist $domain, it already exists in whitelist."
                    continue
                fi

                already_pinned=0
                grep -Fxq -- "$domain" "$persist_dir/blacklist.txt" 2>/dev/null && already_pinned=1
                already_in_hosts=0
                awk -v d="$domain" '$1 == "0.0.0.0" && NF >= 2 && tolower($2) == tolower(d) { f = 1 } END { exit(f ? 0 : 1) }' "$hosts_file" && already_in_hosts=1

                if [ "$already_in_hosts" -eq 1 ]; then
                    if [ "$already_pinned" -eq 0 ]; then
                        ensure_trailing_newline "$persist_dir/blacklist.txt"
                        printf '%s\n' "$domain" >> "$persist_dir/blacklist.txt"
                        log_message "Pinned $domain to blacklist for persistence"
                        echo "[*] $domain is already blocked (now pinned to blacklist for persistence)."
                        added_total="$added_total $domain"
                    else
                        log_message "$domain is already blocked and pinned"
                        echo "[i] $domain is already blocked and pinned."
                    fi
                    continue
                fi

                echo "[*] Blacklisting $domain..."
                log_message "Blacklisting $domain..."
                if [ "$already_pinned" -eq 0 ]; then
                    ensure_trailing_newline "$persist_dir/blacklist.txt"
                    printf '%s\n' "$domain" >> "$persist_dir/blacklist.txt"
                fi
                ensure_trailing_newline "$hosts_file"
                printf '0.0.0.0 %s\n' "$domain" >> "$hosts_file"
                echo "[*] Blacklisted $domain."
                added_total="$added_total $domain"
            done

            if [ -z "$added_total" ]; then
                echo "[!] No domains were blacklisted."
                exit 1
            fi

            added_count=$(echo "$added_total" | wc -w)
            log_message SUCCESS "Done added $added_count entries to hosts file and blacklist."
            echo "[✓] Blacklisted $added_count domain(s)."
            update_status
            end_time=$(get_current_time)
            log_duration "Adding to blacklist bulk" "$start_time" "$end_time"
        else
            log_message "Removing multiple domains from blacklist: $*"
            total_removed=0
            failed_removals=""

            for domain_to_remove in "$@"; do
                domain=$(sanitize_domain "$domain_to_remove")
                echo "[*] Removing $domain from blacklist..."
                log_message "Removing $domain from blacklist..."
                if grep -Fxq -- "$domain" "$persist_dir/blacklist.txt" 2>/dev/null; then
                    bl_tmp="$persist_dir/tmp.blacklist.$$"
                    awk -v d="$domain" 'tolower($1) != tolower(d)' "$persist_dir/blacklist.txt" > "$bl_tmp" \
                        && mv -f "$bl_tmp" "$persist_dir/blacklist.txt"
                    bl_tmp="$persist_dir/tmp.hosts.$$"
                    awk -v d="$domain" '!($1 == "0.0.0.0" && NF >= 2 && tolower($2) == tolower(d))' "$hosts_file" > "$bl_tmp" \
                        && cat "$bl_tmp" > "$hosts_file"
                    rm -f "$bl_tmp"
                    apply_custom_rules

                    log_message "Removed $domain from blacklist and unblocked."
                    echo "[*] $domain has been removed from blacklist and unblocked."
                    total_removed=$((total_removed + 1))
                else
                    echo "[!] $domain isn't found in blacklist."
                    failed_removals="$failed_removals $domain_to_remove"
                    log_message WARN "$domain not found in blacklist"
                fi
            done

            if [ $total_removed -gt 0 ]; then
                echo "[✓] Successfully removed $total_removed domain(s) from blacklist."
                log_message SUCCESS "Successfully removed $total_removed domains from blacklist"
                update_status
                end_time=$(get_current_time)
                log_duration "Removing from blacklist: $*" "$start_time" "$end_time"
            fi
            if [ -n "$failed_removals" ]; then
                echo "[i] Failed to remove:$failed_removals"
                log_message WARN "Failed to remove domains:$failed_removals"
            fi
            if [ $total_removed -eq 0 ]; then
                echo "[!] No domains were removed from blacklist"
                exit 1
            fi
        fi
        ;;

    --custom-source|-c)
        option="${2:-}"
        shift $(( $# < 2 ? $# : 2 ))
        if [ -z "$option" ] || [ $# -eq 0 ]; then
            echo "[!] Missing arguments."
            echo "Usage: kavacha --custom-source <add/remove/enable/disable/edit> ..."
            display_sources=$(cat "$persist_dir/sources.txt" 2>/dev/null)
            [ -n "$display_sources" ] && echo -e "Current sources:\n$display_sources" || echo "Current sources: no saved sources"
            exit 1
        fi

        case "$option" in
            add|remove|enable|disable|edit) : ;;
            *)
                echo "[!] Invalid option: Use 'add', 'remove', 'edit', 'enable', or 'disable'."
                echo "Usage: kavacha --custom-source <add/remove/edit/enable/disable> ..."
                exit 1
                ;;
        esac
        touch "$persist_dir/sources.txt"

        if [ "$option" = "add" ]; then
            domain="$1"
            shift
            name="$*"
            name=$(printf '%s' "$name" | sed 's/^#[[:space:]]*//')
            if ! printf '%s' "$domain" | grep -qiE '^(https?://[a-z0-9.-]+\.[a-z]{2,}(/.*)?|[a-z0-9.-]+\.[a-z]{2,})'; then
                echo "[!] Invalid domain: $domain"
                echo "Example valid domain: example.com, https://example.com or https://example.com/hosts.txt"
                exit 1
            fi
            if awk -v dom="$domain" '
                function actual(line, a) {
                    n = split(line, a, " ")
                    if (a[1] == "#" && a[2] == "OFF" && a[3] == "#") return a[4]
                    if (a[1] ~ /^#/) return ""
                    return a[1]
                }
                actual($0) == dom { found = 1 }
                END { exit(found ? 0 : 1) }
            ' "$persist_dir/sources.txt"; then
                echo "[!] $domain is already in sources."
            else
                ensure_trailing_newline "$persist_dir/sources.txt"
                if [ -n "$name" ]; then
                    printf '%s # %s\n' "$domain" "$name" >> "$persist_dir/sources.txt"
                    if is_builtin_profile "$profile"; then
                        ensure_trailing_newline "$persist_dir/profiles/${profile}_added.txt"
                        printf '%s # %s\n' "$domain" "$name" >> "$persist_dir/profiles/${profile}_added.txt"
                    fi
                    log_message SUCCESS "Added $domain ($name) to sources."
                    echo "[✓] Added $domain ($name) to sources."
                else
                    printf '%s\n' "$domain" >> "$persist_dir/sources.txt"
                    if is_builtin_profile "$profile"; then
                        ensure_trailing_newline "$persist_dir/profiles/${profile}_added.txt"
                        printf '%s\n' "$domain" >> "$persist_dir/profiles/${profile}_added.txt"
                    fi
                    log_message SUCCESS "Added $domain to sources."
                    echo "[✓] Added $domain to sources."
                fi
            fi
        elif [ "$option" = "edit" ]; then
            old_url="${1:-}"
            new_url="${2:-}"
            shift $(( $# < 2 ? $# : 2 ))
            new_name="$*"
            old_url=$(printf '%s' "$old_url" | tr -d '\r' | sed 's/[[:space:]]*$//')
            new_url=$(printf '%s' "$new_url" | tr -d '\r' | sed 's/[[:space:]]*$//')
            new_name=$(printf '%s' "$new_name" | tr -d '\r' | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')
            if [ -z "$old_url" ] || [ -z "$new_url" ]; then
                echo "[!] Missing arguments for edit."
                echo "Usage: kavacha --custom-source edit <old_url> <new_url> [new_name]"
                exit 1
            fi
            if [ -n "$new_name" ]; then
                new_line="$new_url # $new_name"
            else
                new_line="$new_url"
            fi
            if source_edit_url "$old_url" "$new_line"; then
                log_message SUCCESS "Edited source: $old_url -> $new_line"
                echo "[✓] Edited source entry."
            else
                echo "[!] $old_url was not found in sources."
                exit 1
            fi
        elif [ "$option" = "enable" ] || [ "$option" = "disable" ]; then
            total_processed=0
            failed_process=""
            for domain in "$@"; do
                if ! printf '%s' "$domain" | grep -qiE '^(https?://[a-z0-9.-]+\.[a-z]{2,}(/.*)?|[a-z0-9.-]+\.[a-z]{2,})'; then
                    echo "[!] Invalid domain: $domain"
                    failed_process="$failed_process $domain"
                    continue
                fi
                if source_state_apply "$option" "$domain"; then
                    if [ "$option" = "enable" ]; then
                        log_message SUCCESS "Enabled $domain in sources."
                        echo "[*] Enabled $domain in sources."
                    else
                        log_message SUCCESS "Disabled $domain in sources."
                        echo "[*] Disabled $domain in sources."
                    fi
                    total_processed=$((total_processed + 1))
                else
                    echo "[!] $domain was not found in sources."
                    log_message WARN "$domain not found in sources"
                    failed_process="$failed_process $domain"
                fi
            done
            if [ "$option" = "enable" ]; then
                [ $total_processed -gt 0 ] && echo "[✓] Enabled $total_processed source(s)."
            else
                [ $total_processed -gt 0 ] && echo "[✓] Disabled $total_processed source(s)."
            fi
            [ -n "$failed_process" ] && echo "[i] Failed to process:$failed_process"
            if [ $total_processed -eq 0 ]; then
                echo "[!] No sources were processed"
                exit 1
            fi
        else
            log_message "Removing multiple domains from sources: $*"
            total_removed=0
            failed_removals=""
            for domain_to_remove in "$@"; do
                if ! printf '%s' "$domain_to_remove" | grep -qiE '^(https?://[a-z0-9.-]+\.[a-z]{2,}(/.*)?|[a-z0-9.-]+\.[a-z]{2,})'; then
                    echo "[!] Invalid domain format: $domain_to_remove"
                    failed_removals="$failed_removals $domain_to_remove"
                    continue
                fi
                if source_remove_url "$domain_to_remove"; then
                    log_message SUCCESS "Removed $domain_to_remove from sources."
                    echo "[*] Removed $domain_to_remove from sources."
                    total_removed=$((total_removed + 1))
                else
                    echo "[!] $domain_to_remove was not found in sources."
                    failed_removals="$failed_removals $domain_to_remove"
                    log_message WARN "$domain_to_remove not found in sources"
                fi
            done
            if [ $total_removed -gt 0 ]; then
                echo "[✓] Successfully removed $total_removed source(s)."
                log_message SUCCESS "Successfully removed $total_removed sources"
            fi
            if [ -n "$failed_removals" ]; then
                echo "[i] Failed to remove:$failed_removals"
                log_message WARN "Failed to remove sources:$failed_removals"
            fi
            if [ $total_removed -eq 0 ]; then
                echo "[!] No sources were removed"
                exit 1
            fi
        fi

        # Sync user profile changes directly
        if is_user_profile; then
            cp -f "$persist_dir/sources.txt" "$persist_dir/profiles/${profile}.txt"
            log_message SUCCESS "Synced changes directly to user profile $profile."
        fi
        ;;

    --custom-rule|-cr)
        start_time=$(get_current_time)
        is_protection_paused && abort "Ad-block is paused. Please resume before running this command."
        option="${2:-}"
        shift $(( $# < 2 ? $# : 2 ))

        if [ -z "$option" ] || [ $# -eq 0 ]; then
            echo "[!] Missing arguments."
            echo "Usage: kavacha --custom-rule <add|remove> <IP> <domain>"
            display_rules=$(cat "$persist_dir/custom_rules.txt" 2>/dev/null)
            [ -n "$display_rules" ] && echo -e "Current custom rules:\n$display_rules" || echo "Current custom rules: no saved custom rules"
            exit 1
        fi
        if [ "$option" != "add" ] && [ "$option" != "remove" ]; then
            echo "[!] Invalid option: Use 'add' or 'remove'."
            echo "Usage: kavacha --custom-rule <add/remove> <IP> <domain>"
            exit 1
        fi

        touch "$persist_dir/custom_rules.txt"
        if [ "$option" = "add" ]; then
            if [ $# -lt 2 ]; then
                echo "[!] Incomplete input."
                echo "[i] Usage: kavacha --custom-rule add <IP> <domain>"
                exit 1
            fi
            ip="$1"
            domain=$(sanitize_domain "$2")

            # Validate IPv4 (0-255 per octet) or IPv6
            if printf '%s' "$ip" | grep -qE '^([0-9]{1,3}\.){3}[0-9]{1,3}$'; then
                if ! printf '%s' "$ip" | awk -F. '{ for (i = 1; i <= 4; i++) if ($i + 0 < 0 || $i + 0 > 255) exit 1 }'; then
                    echo "[!] Invalid IP format: $ip"
                    exit 1
                fi
            elif ! printf '%s' "$ip" | grep -qE '^[0-9a-fA-F]*:[0-9a-fA-F:]*$'; then
                echo "[!] Invalid IP format: $ip"
                exit 1
            fi

            if ! printf '%s' "$domain" | grep -qiE '^[a-z0-9.-]+\.[a-z]{2,}$|^([0-9]{1,3}\.){3}[0-9]{1,3}$|^[0-9a-fA-F:]+$'; then
                echo "[!] Invalid domain or IP format: $domain"
                exit 1
            fi

            if awk -v d="$domain" '$1 !~ /^#/ && NF >= 2 && tolower($2) == tolower(d) { found = 1 } END { exit(found ? 0 : 1) }' "$persist_dir/custom_rules.txt"; then
                echo "[!] Domain $domain already has a custom rule."
                exit 1
            fi

            ensure_trailing_newline "$persist_dir/custom_rules.txt"
            printf '%s %s\n' "$ip" "$domain" >> "$persist_dir/custom_rules.txt"
            log_message SUCCESS "Added custom rule: $ip $domain"
            echo "[✓] Added custom rule: $ip $domain"
            ensure_trailing_newline "$hosts_file"
            printf '%s %s\n' "$ip" "$domain" >> "$hosts_file"
        else
            log_message "Removing multiple domains from custom rules: $*"
            total_removed=0
            failed_removals=""
            for raw_rule_domain in "$@"; do
                domain_to_remove=$(sanitize_domain "$raw_rule_domain")
                if awk -v d="$domain_to_remove" '$1 !~ /^#/ && NF >= 2 && tolower($2) == tolower(d) { found = 1 } END { exit(found ? 0 : 1) }' "$persist_dir/custom_rules.txt"; then
                    cr_tmp="$persist_dir/tmp.customrules.$$"
                    awk -v d="$domain_to_remove" '$1 !~ /^#/ && NF >= 2 && tolower($2) == tolower(d) { next } { print }' "$persist_dir/custom_rules.txt" > "$cr_tmp" \
                        && mv -f "$cr_tmp" "$persist_dir/custom_rules.txt"
                    cr_tmp="$persist_dir/tmp.hosts.$$"
                    awk -v d="$domain_to_remove" '!($1 !~ /^#/ && NF >= 2 && tolower($2) == tolower(d))' "$hosts_file" > "$cr_tmp" \
                        && cat "$cr_tmp" > "$hosts_file"
                    rm -f "$cr_tmp"
                    apply_blacklist
                    apply_custom_rules
                    log_message SUCCESS "Removed custom rule for $domain_to_remove."
                    echo "[*] Removed custom rule for $domain_to_remove."
                    total_removed=$((total_removed + 1))
                else
                    echo "[!] $domain_to_remove was not found in custom rules."
                    failed_removals="$failed_removals $raw_rule_domain"
                    log_message WARN "$domain_to_remove not found in custom rules"
                fi
            done
            if [ $total_removed -gt 0 ]; then
                echo "[✓] Successfully removed $total_removed custom rule(s)."
            fi
            if [ -n "$failed_removals" ]; then
                echo "[i] Failed to remove rules for:$failed_removals"
            fi
            if [ $total_removed -eq 0 ]; then
                echo "[!] No custom rules were removed"
                exit 1
            fi
        fi

        update_status
        end_time=$(get_current_time)
        log_duration "Custom rule action: $option" "$start_time" "$end_time"
        ;;

    --auto-update|-a)
        case "${2:-}" in
            enable)
                enable_auto_update "${3:-}"
                ;;
            disable)
                disable_auto_update
                ;;
            interval|set)
                interval_arg="${3:-}"
                if [ -z "$interval_arg" ]; then
                    echo "[!] Missing interval. Usage: kavacha --auto-update interval <hours>"
                    exit 1
                fi
                hours=$(parse_interval "$interval_arg") || abort "Invalid interval '$interval_arg'. Use 1-24 hours (e.g. 6h, 12, 24h, daily)."
                if [ "${daily_update:-0}" = "1" ]; then
                    enable_auto_update "$hours"
                else
                    setConfigProperty "auto_update_interval" "$hours"
                    echo "[✓] Auto-update interval set to every ${hours}h (auto-update is currently disabled)."
                fi
                ;;
            *)
                echo "[!] Invalid option for --auto-update / -a"
                echo "Usage: kavacha <--auto-update|-a> <enable|disable|interval> [hours]"
                exit 1
                ;;
        esac
        ;;

    --query-domain|-q)
        shift
        rc=0
        query_domain "$@" || rc=$?
        exit "$rc"
        ;;

    --status|-st)
        show_status
        ;;

    --action-mode|-am)
        case "${2:-}" in
            update|0) mode_val=0; mode_label="Update Hosts" ;;
            pause|resume|1) mode_val=1; mode_label="Pause & Resume" ;;
            *)
                echo "[!] Invalid action mode: ${2:-}"
                echo "Usage: kavacha --action-mode <update|pause>"
                exit 1
                ;;
        esac
        setConfigProperty "action_mode" "$mode_val"
        echo "[✓] Action mode set to $mode_label."
        ;;

    --update-hosts|-u)
        start_time=$(get_current_time)
        awk '!/^[[:space:]]*#/ && NF { print $1 }' "$persist_dir/sources.txt" 2>/dev/null | grep -q '^https\?://' || abort "No hosts sources were found, Aborting."
        is_protection_paused && abort "Ad-block is paused. Please resume before running this command."

        echo "[*] Updating hosts..."
        log_message "Updating protections..."
        check_internet
        combined_file="${tmp_hosts}_all"
        : > "$combined_file"

        # 1 - Download base hosts from sources.txt with limited parallelism
        customized_label=""
        { [ -s "$persist_dir/profiles/${profile}_added.txt" ] || [ -s "$persist_dir/profiles/${profile}_removed.txt" ]; } && customized_label=" (customized)"
        echo "[i] Using profile: $profile${customized_label}"
        echo "[*] Fetching base hosts..."
        log_message "Starting download of base hosts"
        hosts_list=$(awk '!/^[[:space:]]*#/ && NF { print $1 }' "$persist_dir/sources.txt" | sort -u)
        counter=0
        download_limit=3
        download_count=0
        rm -f "${tmp_hosts}"[0-9]*.url "${tmp_hosts}"[0-9]*.count 2>/dev/null || true
        for host in $hosts_list; do
            counter=$((counter + 1))
            printf '%s\n' "$host" > "${tmp_hosts}${counter}.url"
            fetch "${tmp_hosts}${counter}" "$host" hosts &
            download_count=$((download_count + 1))
            if [ "$download_count" -ge "$download_limit" ]; then
                wait
                download_count=0
            fi
        done
        wait
        log_message SUCCESS "Completed download hosts from $counter source(s)"

        # 1.1 - Process downloaded files (parallel, conservative limits)
        job_limit=3
        job_count=0
        mkdir -p "$persist_dir/counts"
        i=1
        while [ "$i" -le "$counter" ]; do
            (
                host_url=$(cat "${tmp_hosts}${i}.url" 2>/dev/null)
                if [ -s "${tmp_hosts}${i}" ]; then
                    host_process "${tmp_hosts}${i}"
                    entries_count=$(wc -l < "${tmp_hosts}${i}")
                    printf '%s|%s\n' "$host_url" "$entries_count" > "${tmp_hosts}${i}.count"
                    log_message SUCCESS "Downloaded $entries_count entries from $host_url"
                else
                    printf '%s|0\n' "$host_url" > "${tmp_hosts}${i}.count"
                    log_message WARN "Failed to download hosts from $host_url"
                fi
            ) &
            job_count=$((job_count + 1))
            if [ "$job_count" -ge "$job_limit" ]; then
                wait
                job_count=0
            fi
            i=$((i + 1))
        done
        wait

        # Concatenate processed sources in a deterministic order
        i=1
        while [ "$i" -le "$counter" ]; do
            [ -s "${tmp_hosts}${i}" ] && cat "${tmp_hosts}${i}" >> "$combined_file"
            i=$((i + 1))
        done
        cat "${tmp_hosts}"[0-9]*.count 2>/dev/null | sort -t'|' -k1,1 > "$persist_dir/counts/sources.counts" || true
        log_message "Completed processing of all base source files"

        # 2 - Download & process enabled blocklists
        : > "$persist_dir/counts/blocklists.counts"
        for bl in porn gambling fakenews social trackers safebrowsing; do
            eval enabled="\${block_${bl}:-0}"
            [ "$enabled" = "1" ] || continue

            echo "[*] Fetching blocklist: $bl"
            log_message "Fetching blocklist: $bl"
            mkdir -p "$persist_dir/cache/$bl"
            fetch_blocklist "$bl"

            bl_count=0
            for file in "$persist_dir/cache/$bl"/hosts*; do
                if [ -s "$file" ]; then
                    host_process "$file"
                    file_count=$(wc -l < "$file")
                    bl_count=$((bl_count + file_count))
                    cat "$file" >> "$combined_file"
                fi
            done
            echo "${bl}|${bl_count}" >> "$persist_dir/counts/blocklists.counts"
            log_message "Added $bl ($bl_count) hosts entries to combined hosts"
        done

        # 3 - Install hosts
        echo "[*] Installing hosts"
        log_message "Writing new hosts file"
        printf "127.0.0.1 localhost\n::1 localhost\n" > "$hosts_file"
        install_hosts "all"

        # 4 - Done
        refresh_blocked_counts
        update_status
        log_message SUCCESS "Successfully updated all hosts."
        case "$MODDIR" in
            */modules_update/*) : ;;
            *) echo "[✓] Everything is now Good!" ;;
        esac
        end_time=$(get_current_time)
        log_duration "Updating hosts" "$start_time" "$end_time"
        ;;

    --remount-hosts)
        start_time=$(get_current_time)
        remount_hosts || abort "Failed to remount hosts."
        end_time=$(get_current_time)
        log_duration "Remounting hosts" "$start_time" "$end_time"
        ;;

    --version|-v)
        echo "Kavacha $version"
        ;;

    --help|-h)
        help_menu
        exit 0
        ;;

    *)
        help_menu
        exit 1
        ;;
esac
