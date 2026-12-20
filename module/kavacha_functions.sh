#!/system/bin/sh

# Kavacha core functions
# Sourced by kavacha.sh and service.sh.
# shellcheck disable=SC3043,SC3009,SC2068

# Guard: only run when sourced from the main script
[ -z "${kavachaExec:-}" ] && exit 1

KAVACHA_REPO_RAW="https://raw.githubusercontent.com/Kagachi21/Kavacha/main"
KAVACHA_MODULE_PATH="/data/adb/modules/Kavacha"

kavacha_banner() {
    [ "${quiet_mode:-0}" -eq 1 ] && return
    if [ -t 1 ] && command -v clear >/dev/null 2>&1; then
        clear 2>/dev/null || true
    fi
    printf '\033[0;31m'
    if [ "$(date +%m%d)" = "0401" ]; then
        printf "██╗  ██╗ █████╗ ██╗   ██╗ █████╗  ██████╗██╗  ██╗ █████╗ \n"
        printf "██║ ██╔╝██╔══██╗██║   ██║██╔══██╗██╔════╝██║  ██║██╔══██╗\n"
        printf "█████╔╝ ███████║██║   ██║███████║██║     ███████║███████║\n"
        printf "██╔═██╗ ██╔══██║╚██╗ ██╔╝██╔══██║██║     ██╔══██║██╔══██║\n"
        printf "██║  ██╗██║  ██║ ╚████╔╝ ██║  ██║╚██████╗██║  ██║██║  ██║\n"
        printf "╚═╝  ╚═╝╚═╝  ╚═╝  ╚═══╝  ╚═╝  ╚═╝ ╚═════╝╚═╝  ╚═╝╚═╝  ╚═╝\n"
    else
        printf "██╗  ██╗ █████╗ ██╗   ██╗ █████╗  ██████╗██╗  ██╗ █████╗ \n"
        printf "██║ ██╔╝██╔══██╗██║   ██║██╔══██╗██╔════╝██║  ██║██╔══██╗\n"
        printf "█████╔╝ ███████║██║   ██║███████║██║     ███████║███████║\n"
        printf "██╔═██╗ ██╔══██║╚██╗ ██╔╝██╔══██║██║     ██╔══██║██╔══██║\n"
        printf "██║  ██╗██║  ██║ ╚████╔╝ ██║  ██║╚██████╗██║  ██║██║  ██║\n"
        printf "╚═╝  ╚═╝╚═╝  ╚═╝  ╚═══╝  ╚═╝  ╚═╝ ╚═════╝╚═╝  ╚═╝╚═╝  ╚═╝\n"
    fi
    printf '\033[0m\n\n'
    echo "${version:-unknown} - ${status_msg:-Ready}"
    printf '\033[0;31m=================================================================\033[0m\n'
}

# Strip scheme, path, credentials and :port from a URL/domain input.
# IPv6 literals are preserved (multiple colons are not treated as a port).
sanitize_domain() {
    local input="$1"
    input=$(printf '%s' "$input" | tr -d '\r' | tr -d '[:space:]' | sed \
        -e 's|^[a-zA-Z][a-zA-Z0-9+.-]*://||' \
        -e 's|/.*$||' \
        -e 's|^.*@||')
    case "$input" in
        \[*\]:*) input="${input%%]*}"; input="${input#\[}" ;;  # [IPv6]:port
        \[*\])   input="${input#\[}"; input="${input%\]}" ;;    # [IPv6]
        *:*:*)   : ;;                                            # bare IPv6 literal
        *:*)     input="${input%%:*}" ;;                         # strip :port
    esac
    printf '%s' "$input" | tr '[:upper:]' '[:lower:]'
}

# Escape a literal string for use in a POSIX extended regex (grep -E / awk).
regex_escape() {
    printf '%s' "$1" | sed 's/[][\.^$+?(){}|]/\\&/g'
}

# Make sure a non-empty file ends with a newline.
ensure_trailing_newline() {
    local f="$1"
    [ -s "$f" ] || return 0
    if [ "$(tail -c 1 "$f" | wc -l)" -eq 0 ]; then
        printf '\n' >> "$f"
    fi
}

# Returns 0 when hosts file has no blocked entries, or only blacklisted ones.
is_default_hosts() {
    local bm="${blocked_mod:-0}" bs="${blocked_sys:-0}" bc="${blacklist_count:-0}"
    [ "$bm" -eq 0 ] && [ "$bs" -eq 0 ] && return 0
    [ "$bm" -eq "$bc" ] && [ "$bs" -eq "$bc" ] && return 0
    return 1
}

# Normalise a downloaded hosts file:
#  - strip CR, comments and blank lines
#  - split lines that carry several hostnames
#  - map 127.0.0.1 -> 0.0.0.0
#  - keep localhost entries untouched
host_process() {
    local file="$1"
    [ -f "$file" ] || return 0
    log_message "Filtering $file..."
    awk '
        { sub(/\r$/, "") }
        /^[[:space:]]*#/ || /^[[:space:]]*$/ { next }
        {
            ip = $1
            host = $2
            if (host == "") next
            lh = tolower(host)
            if (lh == "localhost" || lh == "localhost.localdomain" || lh == "ip6-localhost" || lh == "ip6-loopback") {
                if (!seen_localhost++) {
                    print "127.0.0.1 localhost"
                    print "::1 localhost"
                }
                next
            }
            if (ip == "127.0.0.1") ip = "0.0.0.0"
            for (i = 2; i <= NF; i++) {
                h = $i
                if (h ~ /^#/) break
                if (h == "") continue
                if (h == "localhost" || h == "localhost.localdomain") continue
                print ip, h
            }
        }
    ' "$file" > "${file}.tmp" && mv -f "${file}.tmp" "$file"
}

# Append lines from a file to the active hosts file, skipping exact duplicates.
# Uses cat >> so the inode of hosts_file is preserved (important for bind mounts).
_append_hosts_file() {
    local src="$1" line
    [ -s "$src" ] || return 0
    ensure_trailing_newline "$hosts_file"
    while IFS= read -r line; do
        [ -n "$line" ] || continue
        if ! grep -Fqx -- "$line" "$hosts_file" 2>/dev/null; then
            printf '%s\n' "$line" >> "$hosts_file"
        fi
    done < "$src"
}

# Re-apply user custom rules (IP domain) on top of the active hosts file.
apply_custom_rules() {
    [ -s "$persist_dir/custom_rules.txt" ] || return 0
    log_message "Re-applying custom rules..."
    echo "[*] Re-applying custom rules..."
    awk 'NF && $1 !~ /^#/ { print $1 " " $2 }' "$persist_dir/custom_rules.txt" > "${tmp_hosts}_rules.$$"
    _append_hosts_file "${tmp_hosts}_rules.$$"
    rm -f "${tmp_hosts}_rules.$$"
}

# Re-apply blacklist entries on top of the active hosts file.
apply_blacklist() {
    [ -s "$persist_dir/blacklist.txt" ] || return 0
    log_message "Applying blacklist..."
    awk 'NF && $1 !~ /^#/ { print "0.0.0.0 " $1 }' "$persist_dir/blacklist.txt" > "${tmp_hosts}_bl.$$"
    _append_hosts_file "${tmp_hosts}_bl.$$"
    rm -f "${tmp_hosts}_bl.$$"
}

# Count blocked entries and persist the numbers used by status/WebUI.
refresh_blocked_counts() {
    mkdir -p "$persist_dir/counts"
    log_message INFO "Refreshing blocked entries counts"
    blocked_mod=$(grep -cE '^[[:space:]]*0\.0\.0\.0[[:space:]]' "$hosts_file" 2>/dev/null || true)
    blocked_sys=$(grep -cE '^[[:space:]]*0\.0\.0\.0[[:space:]]' "$system_hosts" 2>/dev/null || true)
    [ -n "$blocked_mod" ] || blocked_mod=0
    [ -n "$blocked_sys" ] || blocked_sys=0
    echo "$blocked_sys" > "$persist_dir/counts/blocked_sys.count"
    echo "$blocked_mod" > "$persist_dir/counts/blocked_mod.count"
    log_message "Module hosts: $blocked_mod entries, System hosts: $blocked_sys entries"
}

# Safely set a key=value in a config-style file (creates the key if missing,
# handles values containing &, /, |, = and quotes).
setConfigProperty() {
    local key="$1" value="$2" file="${3:-$persist_dir/config.sh}"
    local tmpf
    [ -f "$file" ] || : > "$file"
    tmpf="${file}.tmp.$$"
    awk -v k="$key" -v v="$value" '
        BEGIN { prefix = k "="; found = 0 }
        index($0, prefix) == 1 { print prefix v; found = 1; next }
        { print }
        END { if (!found) print prefix v }
    ' "$file" > "$tmpf" && mv -f "$tmpf" "$file"
}

getConfigProperty() {
    local file="${2:-$persist_dir/config.sh}"
    grep -m 1 "^$1=" "$file" 2>/dev/null | cut -d= -f2- | tr -d '\r'
}

is_protection_paused() {
    [ -f "$persist_dir/hosts.bak" ]
}

is_builtin_profile() {
    local p="${1:-${profile:-default}}"
    [ -f "$MODDIR/profiles/${p}.txt" ]
}

is_user_profile() {
    local p="${1:-${profile:-default}}"
    [ -f "$persist_dir/profiles/${p}.txt" ] && ! is_builtin_profile "$p"
}

# Pause / resume protections (toggles)
pause_protections() {
    if is_protection_paused; then
        resume_protections
        return 0
    fi
    if is_default_hosts; then
        abort "You cannot pause protections while hosts is reset."
    fi
    local start_time end_time
    start_time=$(get_current_time)
    log_message "Pausing Protections"
    echo "[*] Pausing Protections"
    cp -f "$hosts_file" "$persist_dir/hosts.bak"
    printf "127.0.0.1 localhost\n::1 localhost\n" > "$hosts_file"
    setConfigProperty "adblock_switch" "1"
    refresh_blocked_counts
    update_status
    log_message SUCCESS "Protection has been paused."
    end_time=$(get_current_time)
    log_duration "Pausing protections" "$start_time" "$end_time"
    echo "[✓] Protection has been paused."
}

resume_protections() {
    local start_time end_time
    start_time=$(get_current_time)
    log_message "Resuming protection."
    echo "[*] Resuming protection"
    if [ -f "$persist_dir/hosts.bak" ]; then
        cat "$persist_dir/hosts.bak" > "$hosts_file"
        rm -f "$persist_dir/hosts.bak"
        setConfigProperty "adblock_switch" "0"
        refresh_blocked_counts
        update_status
        log_message SUCCESS "Protection has been resumed."
        end_time=$(get_current_time)
        log_duration "Resuming protections" "$start_time" "$end_time"
        echo "[✓] Protection has been resumed."
    else
        log_message WARN "No backup hosts file found to resume"
        log_message "Force resuming protection and running hosts update as a fallback action"
        echo "[!] No backup hosts file found to resume."
        echo "[i] Force resuming protection and running hosts update as a fallback action"
        setConfigProperty "adblock_switch" "0"
        check_internet
        exec "$REALPATH" --quiet --update-hosts
    fi
}

log_message() {
    local level msg
    case "$1" in
        INFO|WARN|ERROR|SUCCESS)
            level="$1"
            shift
            ;;
        *)
            level="INFO"
            ;;
    esac
    msg="$*"
    [ -n "${LOGFILE:-}" ] || return 0
    echo "[$(date +"%Y-%m-%d %I:%M:%S %p")] - [$level] - $msg" >> "$LOGFILE"
}

get_current_time() {
    local time_ns time_ms
    if time_ns=$(date +%s%N 2>/dev/null) && [ "$time_ns" != "%s%N" ] && [ -n "$time_ns" ]; then
        time_ms=$((time_ns / 1000000))
    else
        time_ms=$(($(date +%s) * 1000))
    fi
    echo "$time_ms"
}

format_duration() {
    local duration_ms=$1
    local minutes=$(( duration_ms / 60000 ))
    local remainder=$(( duration_ms % 60000 ))
    local seconds=$(( remainder / 1000 ))
    local milliseconds=$(( remainder % 1000 ))
    local parts=""

    if [ "$minutes" -gt 0 ]; then
        parts="${minutes}m"
    fi
    if [ "$seconds" -gt 0 ]; then
        if [ -z "$parts" ]; then
            parts="${seconds}s"
        else
            parts="$parts, ${seconds}s"
        fi
    fi
    if [ "$milliseconds" -gt 0 ] || [ -z "$parts" ]; then
        if [ -z "$parts" ]; then
            parts="${milliseconds}ms"
        else
            parts="$parts and ${milliseconds}ms"
        fi
    fi
    echo "$parts"
}

log_duration() {
    local job_name="$1" start_time="$2" end_time="$3"
    local duration_ms=$(( end_time - start_time ))
    local formatted_time
    [ "$duration_ms" -lt 0 ] && duration_ms=$(( -duration_ms ))
    formatted_time=$(format_duration "$duration_ms")
    log_message SUCCESS "Task [$job_name] took $formatted_time"
}

export_logs() {
    local log_date tar_name download_dir="/sdcard/Download"
    log_message "Exporting logs..."
    log_date="$(date +%Y-%m-%d__%H%M%S)"
    if echo "$version" | grep -q "\-test.*(.*@.*)"; then
        base_version=$(echo "$version" | sed 's/-test.*//')
        build_id=$(echo "$version" | sed 's/.*(\(.*\)).*/\1/' | sed 's/\//_/g')
        tar_name="Kavacha_${base_version}-${build_id}_logs_${log_date}.tgz"
    else
        clean_version=$(echo "$version" | sed 's/\//_/g')
        tar_name="Kavacha_${clean_version}_logs_${log_date}.tgz"
    fi
    mkdir -p "$download_dir" 2>/dev/null || true
    log_message SUCCESS "Logs are going to be saved in: $download_dir/$tar_name"
    if tar -czf "$download_dir/$tar_name" -C "$persist_dir" logs; then
        echo "Log saved to: $download_dir/$tar_name"
    else
        log_message ERROR "Failed to export logs"
        echo "[!] Failed to export logs"
        return 1
    fi
}

# Stage cached blocklist files into tmp_hosts1..9 for install_hosts().
stage_blocklist_files() {
    local block_type="$1" i=1 file
    for file in "$persist_dir/cache/$block_type"/hosts*; do
        [ -f "$file" ] || continue
        cp -f "$file" "${tmp_hosts}${i}"
        i=$((i + 1))
    done
}

# Build exact + wildcard whitelist matchers from all whitelist sources.
_build_whitelist_matchers() {
    local type="$1"
    local raw="${tmp_hosts}w.raw" exact="${tmp_hosts}w.exact" patterns="${tmp_hosts}w.patterns"
    local f
    : > "$raw"
    for f in "$persist_dir/cache/whitelist/whitelist.txt" "$persist_dir/whitelist.txt"; do
        [ -s "$f" ] || continue
        tr -d '\r' < "$f" | sed 's/#.*$//' >> "$raw"
    done
    if [ "${block_social:-0}" -eq 0 ] && [ "$type" != "social" ]; then
        f="$persist_dir/cache/whitelist/social_whitelist.txt"
        [ -s "$f" ] && tr -d '\r' < "$f" | sed 's/#.*$//' >> "$raw"
    else
        log_message WARN "Social Block triggered, Social whitelist won't be applied"
    fi
    awk 'NF { gsub(/[[:space:]]+/, ""); print tolower($0) }' "$raw" > "${raw}.clean"
    mv -f "${raw}.clean" "$raw"
    awk '!/\*/ { print "0.0.0.0 " $0 }' "$raw" > "$exact"
    sed 's/[][\.^$+?(){}|]/\\&/g' "$raw" | awk '
        /\*/ {
            line = $0
            gsub(/\*/, ".*", line)
            print "^" line "$"
        }
    ' > "$patterns"
}

# Install/replace the active hosts file.
# type = "all" (full update) or a blocklist name (single blocklist toggle).
install_hosts() {
    local type="$1" start_time end_time
    local merge_inputs="" i
    start_time=$(get_current_time)
    log_message "Fetching module's repo whitelist files"
    mkdir -p "$persist_dir/cache/whitelist"
    fetch "$persist_dir/cache/whitelist/whitelist.txt" "${KAVACHA_REPO_RAW}/whitelist.txt" list || true
    fetch "$persist_dir/cache/whitelist/social_whitelist.txt" "${KAVACHA_REPO_RAW}/social_whitelist.txt" list || true

    log_message "Starting to install $type hosts."
    cp -f "$hosts_file" "${tmp_hosts}0"

    log_message "Processing Whitelist..."
    _build_whitelist_matchers "$type"

    log_message "Detected unified hosts, merging and sorting..."
    if [ -n "${combined_file:-}" ] && [ -f "$combined_file" ]; then
        cat "${tmp_hosts}0" >> "$combined_file"
        awk '!seen[$0]++' "$combined_file" > "${tmp_hosts}merged.sorted"
    else
        for i in 1 2 3 4 5 6 7 8 9; do
            [ -f "${tmp_hosts}${i}" ] && merge_inputs="$merge_inputs ${tmp_hosts}${i}"
        done
        LC_ALL=C sort -u $merge_inputs "${tmp_hosts}0" > "${tmp_hosts}merged.sorted"
    fi

    log_message "Filtering hosts"
    if [ -s "${tmp_hosts}w.exact" ]; then
        grep -Fvxf "${tmp_hosts}w.exact" "${tmp_hosts}merged.sorted" > "${tmp_hosts}filtered" || true
    else
        cp -f "${tmp_hosts}merged.sorted" "${tmp_hosts}filtered"
    fi
    if [ -s "${tmp_hosts}w.patterns" ]; then
        awk '
            NR == FNR { pat[++n] = $0; next }
            {
                dom = tolower($2)
                for (i = 1; i <= n; i++) if (dom ~ pat[i]) next
                print
            }
        ' "${tmp_hosts}w.patterns" "${tmp_hosts}filtered" > "${tmp_hosts}filtered2" \
            && mv -f "${tmp_hosts}filtered2" "${tmp_hosts}filtered"
    fi
    cat "${tmp_hosts}filtered" > "$hosts_file"

    # Blacklist and custom rules always win over blocklists/whitelist
    apply_blacklist
    apply_custom_rules

    chmod 644 "$hosts_file"
    log_message "Cleaning up..."
    rm -f "${tmp_hosts}"* 2>/dev/null
    log_message SUCCESS "Successfully installed $type hosts."
    end_time=$(get_current_time)
    log_duration "Installing hosts (Type: $type)" "$start_time" "$end_time"
}

# Remove the currently cached blocklist (used when disabling a blocklist).
remove_hosts() {
    local start_time end_time
    start_time=$(get_current_time)
    log_message "Starting to remove hosts."
    cp -f "$hosts_file" "${tmp_hosts}0"
    if ls "$cache_hosts"* >/dev/null 2>&1; then
        cat "$cache_hosts"* | awk 'NF && $1 !~ /^#/ { print $1 " " $2 }' | sort -u > "${tmp_hosts}1"
        awk 'NR == FNR { seen[$0] = 1; next } !seen[$0]' "${tmp_hosts}1" "${tmp_hosts}0" > "${tmp_hosts}removed"
        cat "${tmp_hosts}removed" > "$hosts_file"
    fi
    if [ ! -s "$hosts_file" ]; then
        echo "[!] Hosts file is empty. Restoring default entries."
        log_message WARN "Detected empty hosts file, restoring default entries..."
        printf "127.0.0.1 localhost\n::1 localhost\n" > "$hosts_file"
    fi
    apply_blacklist
    apply_custom_rules
    chmod 644 "$hosts_file"
    log_message "Cleaning up..."
    rm -f "${tmp_hosts}"* 2>/dev/null
    log_message SUCCESS "Successfully removed hosts."
    end_time=$(get_current_time)
    log_duration "Removing hosts" "$start_time" "$end_time"
}

# Enable (1) or disable (0) a blocklist category.
block_content() {
    local block_type="$1" enable="$2"
    local cache_dir="$persist_dir/cache/$block_type"
    local cache_hosts="$cache_dir/hosts"
    local file file_count bl_count=0
    mkdir -p "$cache_dir" "$persist_dir/counts"

    if [ "$enable" = "0" ]; then
        if [ ! -s "${cache_hosts}1" ]; then
            log_message WARN "No cached $block_type blocklist found, redownloading to disable properly."
            echo "[!] No cached $block_type blocklist found, redownloading to disable properly"
            check_internet
            fetch_blocklist "$block_type"
            for file in "$cache_dir"/hosts*; do
                [ -f "$file" ] && host_process "$file"
            done
        fi
        remove_hosts
        setConfigProperty "block_${block_type}" "0"
        sed -i "/^${block_type}|/d" "$persist_dir/counts/blocklists.counts" 2>/dev/null || true
        log_message SUCCESS "Disabled $block_type blocklist."
    else
        if [ ! -s "${cache_hosts}1" ]; then
            check_internet
            echo "[*] Downloading hosts for $block_type block."
            log_message "Fetching blocklist: $block_type"
            fetch_blocklist "$block_type"
            for file in "$cache_dir"/hosts*; do
                [ -f "$file" ] && host_process "$file"
            done
        fi
        if ! ls "$cache_dir"/hosts* >/dev/null 2>&1; then
            abort "Failed to download $block_type blocklist."
        fi
        stage_blocklist_files "$block_type"
        install_hosts "$block_type"
        setConfigProperty "block_${block_type}" "1"

        bl_count=0
        for file in "$cache_dir"/hosts*; do
            if [ -s "$file" ]; then
                file_count=$(wc -l < "$file")
                bl_count=$((bl_count + file_count))
            fi
        done
        sed -i "/^${block_type}|/d" "$persist_dir/counts/blocklists.counts" 2>/dev/null || true
        echo "${block_type}|${bl_count}" >> "$persist_dir/counts/blocklists.counts"
        log_message SUCCESS "Enabled $block_type blocklist ($bl_count entries)."
    fi
}

remount_hosts() {
    if [ "${is_zn_detected:-0}" -eq 1 ]; then
        log_message "zn-hostsredirect detected, skipping mount operation"
        return 0
    fi
    log_message "Attempting to remount hosts..."
    echo "[*] Attempting to remount hosts..."
    umount -l "$system_hosts" 2>/dev/null || log_message WARN "Failed to unmount $system_hosts"
    if ! mount --bind "$hosts_file" "$system_hosts"; then
        log_message ERROR "Failed to bind mount $hosts_file to $system_hosts"
        return 1
    fi
    log_message SUCCESS "Hosts remounted successfully."
    echo "[✓] Hosts remounted successfully."
    return 0
}

fetch_blocklist() {
    local bl="$1" cache_hosts brand url=""
    mkdir -p "$persist_dir/cache/$bl"
    cache_hosts="$persist_dir/cache/$bl/hosts"

    case "$bl" in
        porn)
            fetch "${cache_hosts}1" "https://raw.githubusercontent.com/StevenBlack/hosts/master/alternates/porn-only/hosts" hosts || true
            fetch "${cache_hosts}2" "https://raw.githubusercontent.com/4skinSkywalker/Anti-Porn-HOSTS-File/refs/heads/master/HOSTS.txt" hosts || true
            ;;
        gambling)
            fetch "${cache_hosts}1" "https://raw.githubusercontent.com/StevenBlack/hosts/master/alternates/gambling-only/hosts" hosts || true
            fetch "${cache_hosts}2" "https://blocklistproject.github.io/Lists/gambling.txt" hosts || true
            ;;
        fakenews|social)
            fetch "${cache_hosts}1" \
                "https://raw.githubusercontent.com/StevenBlack/hosts/master/alternates/${bl}-only/hosts" hosts || true
            ;;
        trackers)
            fetch "${cache_hosts}1" "https://raw.githubusercontent.com/r-a-y/mobile-hosts/refs/heads/master/AdguardTracking.txt" hosts || true
            fetch "${cache_hosts}2" "https://blocklistproject.github.io/Lists/tracking.txt" hosts || true

            brand=$(getprop ro.product.brand 2>/dev/null | tr '[:upper:]' '[:lower:]')
            case "$brand" in
                xiaomi|redmi|poco) url="https://hagezi-mirror.dnsbunker.org/hosts/native.xiaomi.txt" ;;
                samsung)           url="https://hagezi-mirror.dnsbunker.org/hosts/native.samsung.txt" ;;
                oppo|realme)       url="https://hagezi-mirror.dnsbunker.org/hosts/native.oppo-realme.txt" ;;
                vivo)              url="https://hagezi-mirror.dnsbunker.org/hosts/native.vivo.txt" ;;
                huawei)            url="https://hagezi-mirror.dnsbunker.org/hosts/native.huawei.txt" ;;
                *) url="" ;;
            esac
            [ -n "$url" ] && fetch "${cache_hosts}3" "$url" hosts || true
            ;;
        safebrowsing)
            fetch "${cache_hosts}1" "https://raw.githubusercontent.com/Re-Malwack/hosts/refs/heads/main/blocklists/safebrowsing.txt" hosts || true
            ;;
    esac
    wait
}

tolower() {
    printf '%s' "$1" | tr '[:upper:]' '[:lower:]'
}

abort() {
    log_message "Aborting: $1"
    echo "[✗] $1"
    sleep 0.3
    exit 1
}

# Wait until connectivity is available (ICMP or HTTPS fallback).
check_internet() {
    local retry_count=0 max_retries=6
    while :; do
        if ping -c 1 -W 2 8.8.8.8 >/dev/null 2>&1; then
            return 0
        fi
        if command -v curl >/dev/null 2>&1 && \
           curl -sI --connect-timeout 5 --max-time 8 https://raw.githubusercontent.com >/dev/null 2>&1; then
            return 0
        fi
        retry_count=$((retry_count + 1))
        [ "$retry_count" -ge "$max_retries" ] && abort "No internet connection detected after $max_retries attempts, aborting..."
        log_message WARN "No internet connection detected, retrying... (Attempt $retry_count/$max_retries)"
        echo "[i] No internet connection detected, attempting to reconnect... (Attempt $retry_count/$max_retries)"
        sleep 1.5
    done
}

# Download a URL to output_file.
# $3 = mode: "hosts" (validate hosts entries) | "list" (plain list) | "auto"
# On failure the previous output_file (if any) is preserved.
fetch() {
    local start_time end_time output_file="$1" url="$2" mode="${3:-auto}"
    local part_file="${output_file}.part.$$" rc=0 dl_tool=""
    start_time=$(get_current_time)
    PATH=/data/adb/ap/bin:/data/adb/ksu/bin:/data/adb/magisk:/data/data/com.termux/files/usr/bin:$PATH

    mkdir -p "$(dirname "$output_file")" 2>/dev/null || true
    if command -v curl >/dev/null 2>&1; then
        dl_tool=curl
        curl -LfsS --connect-timeout 15 --max-time 180 "$url" -o "$part_file" || rc=$?
    elif command -v wget >/dev/null 2>&1; then
        dl_tool=wget
        wget -q -O "$part_file" "$url" || rc=$?
    elif command -v busybox >/dev/null 2>&1; then
        dl_tool=busybox-wget
        busybox wget --no-check-certificate -qO "$part_file" "$url" || rc=$?
    else
        log_message ERROR "No download tool available (curl/wget/busybox)"
        echo "[!] No download tool available"
        return 1
    fi

    if [ "$rc" -ne 0 ] || [ ! -s "$part_file" ]; then
        log_message ERROR "Failed to download from $url using $dl_tool"
        echo "[!] Failed to download from $url"
        rm -f "$part_file"
        return 1
    fi

    if grep -qiE '<!doctype|<html|<head|<body' "$part_file"; then
        log_message ERROR "Invalid content (HTML page) from $url"
        echo "[!] Invalid content from $url (looks like an HTML page)"
        rm -f "$part_file"
        return 1
    fi

    if [ "$mode" = "hosts" ]; then
        if ! grep -qE '^[[:space:]]*(0\.0\.0\.0|127\.0\.0\.1|::1?|::)[[:space:]]+[^[:space:]#]' "$part_file"; then
            log_message ERROR "No valid hosts entries in response from $url"
            echo "[!] No valid hosts entries from $url"
            rm -f "$part_file"
            return 1
        fi
    fi

    mv -f "$part_file" "$output_file"
    log_message SUCCESS "Downloaded from $url using $dl_tool, stored in $output_file"
    end_time=$(get_current_time)
    log_duration "Fetching process" "$start_time" "$end_time"
    return 0
}

identify_enabled_blocklists() {
    local bl enabled
    enabled_blocklists=""
    for bl in porn gambling fakenews social trackers safebrowsing; do
        eval enabled="\${block_${bl}:-0}"
        if [ "$enabled" = "1" ]; then
            if [ -z "$enabled_blocklists" ]; then
                enabled_blocklists="$bl"
            else
                enabled_blocklists="$enabled_blocklists, $bl"
            fi
        fi
    done
    if [ -n "$enabled_blocklists" ]; then
        log_message INFO "Enabled blocklists:$enabled_blocklists"
    else
        log_message INFO "No blocklists enabled"
    fi
}

# Recompute and write module status/description.
update_status() {
    local start_time end_time last_mod capitalized_profile dns_count dns_status blocking_info plural
    local custom_entries=0 blacklist_count=0 whitelist_count=0
    start_time=$(get_current_time)
    status_msg=""
    [ -f "$persist_dir/config.sh" ] && . "$persist_dir/config.sh"
    log_message SUCCESS "loaded config file!"
    log_message "Selected profile: ${profile:-default}"
    log_message INFO "Updating module status"

    mkdir -p "$persist_dir/counts"
    if [ ! -f "$persist_dir/counts/blocked_mod.count" ] || [ ! -f "$persist_dir/counts/blocked_sys.count" ]; then
        refresh_blocked_counts
    fi
    last_mod=$(stat -c '%y' "$hosts_file" 2>/dev/null | cut -d'.' -f1)
    log_message "Last hosts file update was in: $last_mod"

    blocked_sys=$(cat "$persist_dir/counts/blocked_sys.count" 2>/dev/null)
    blocked_mod=$(cat "$persist_dir/counts/blocked_mod.count" 2>/dev/null)
    [ -n "$blocked_sys" ] || blocked_sys=0
    [ -n "$blocked_mod" ] || blocked_mod=0

    [ -s "$persist_dir/custom_rules.txt" ] && custom_entries=$(awk 'NF && $1 !~ /^#/ { n++ } END { print n + 0 }' "$persist_dir/custom_rules.txt")
    [ -s "$persist_dir/blacklist.txt" ] && blacklist_count=$(awk 'NF && $1 !~ /^#/ { n++ } END { print n + 0 }' "$persist_dir/blacklist.txt")
    [ -s "$persist_dir/whitelist.txt" ] && whitelist_count=$(awk 'NF && $1 !~ /^#/ { n++ } END { print n + 0 }' "$persist_dir/whitelist.txt")
    log_message "Blacklist entries count: $blacklist_count"
    log_message "Whitelist entries count: $whitelist_count"
    log_message "Custom rules count: $custom_entries"

    local mode="hosts mount mode: Standard mount"
    [ "${is_zn_detected:-0}" -ne 1 ] || mode="hosts mount mode: zn-hostsredirect"
    log_message "$mode"

    identify_enabled_blocklists

    if [ -f "$persist_dir/mode_ready" ] && [ "$blocked_mod" -gt 0 ]; then
        rm -f "$persist_dir/mode_ready"
        log_message "Cleared mode_ready flag, hosts file has $blocked_mod blocked entries"
    fi

    [ -z "${profile:-}" ] && profile="default"
    capitalized_profile="$(echo "$profile" | awk '{print toupper(substr($0,1,1)) substr($0,2)}')"
    if [ "${dns_logging:-0}" = "1" ]; then
        if [ -f "$persist_dir/counts/dns.count" ]; then
            dns_count=$(cat "$persist_dir/counts/dns.count" 2>/dev/null)
            [ -z "$dns_count" ] && dns_count="0"
            dns_status=" | 🔍 DNS Logging: ON ($dns_count blocked)"
        else
            dns_status=" | 🔍 DNS Logging: ON"
        fi
    else
        dns_status=""
    fi

    if [ -f "$persist_dir/reboot_required" ]; then
        status_msg="Status: Reboot required to apply changes 🔃 (DNS Logging) | ⚙️ Profile: $capitalized_profile${dns_status}"
    elif [ -f "$persist_dir/mode_ready" ]; then
        status_msg="Status: Protection is idle 💤 | ⚙️ Profile: $capitalized_profile${dns_status}"
    elif is_protection_paused; then
        status_msg="Status: Protection is paused ⏸️ | ⚙️ Profile: $capitalized_profile${dns_status}"
    elif is_default_hosts; then
        if [ "$blacklist_count" -gt 0 ]; then
            plural="entries are active"
            [ "$blacklist_count" -eq 1 ] && plural="entry is active"
            status_msg="Status: Protection is disabled due to reset ❌ | $blacklist_count blacklist $plural | ⚙️ Profile: $capitalized_profile${dns_status}"
        else
            status_msg="Status: Protection is disabled due to reset ❌ | ⚙️ Profile: $capitalized_profile${dns_status}"
        fi
    elif [ "${mount_failed:-0}" -eq 1 ]; then
        status_msg="Status: ❌ Critical Error Detected (Hosts Mount Failure). Please check your root manager settings and disable any conflicted module(s)."
    else
        # Only verify mounts for the actually installed module (not during install).
        if [ "$MODDIR" = "$KAVACHA_MODULE_PATH" ] && [ "${is_zn_detected:-0}" -ne 1 ]; then
            local system_hosts_lines module_hosts_lines
            system_hosts_lines=$(cat "$system_hosts" 2>/dev/null | wc -l)
            module_hosts_lines=$(cat "$hosts_file" 2>/dev/null | wc -l)
            if [ "$module_hosts_lines" -ne "$system_hosts_lines" ]; then
                remount_hosts || true
                refresh_blocked_counts
                system_hosts_lines=$(cat "$system_hosts" 2>/dev/null | wc -l)
                module_hosts_lines=$(cat "$hosts_file" 2>/dev/null | wc -l)
                if [ "$module_hosts_lines" -ne "$system_hosts_lines" ]; then
                    status_msg="Status: ❌ Critical Error Detected (Hosts Mount Failure). Please check your root manager settings and disable any conflicted module(s)."
                    echo "[!!!] Critical Error Detected (Hosts Mount Failure). Please check your root manager settings and disable any conflicted module(s)."
                    echo "[!!!] Module hosts blocks $blocked_mod domains, System hosts blocks $blocked_sys domains."
                fi
            fi
        fi
        if [ -z "$status_msg" ]; then
            if [ "$(date +%m%d)" = "0401" ]; then
                blocking_info="Loaded $blocked_mod malware"
                [ "$blacklist_count" -gt 0 ] && blocking_info="Loaded $((blocked_mod - blacklist_count)) malware + $blacklist_count (blacklist)"
                status_msg="Status: Protection is Vulnerable ✅ | $blocking_info | ⚙️ Profile: $capitalized_profile${dns_status}"
                [ "$whitelist_count" -gt 0 ] && status_msg="$status_msg | Whitelist: $whitelist_count"
                [ "$custom_entries" -gt 0 ] && status_msg="$status_msg | Custom rules: $custom_entries"
                [ -n "$enabled_blocklists" ] && status_msg="$status_msg | Enabled Allowlists:$enabled_blocklists"
                setConfigProperty "name" "Kavacha | Not just a normal malware module ✨" "$MODDIR/module.prop"
                setConfigProperty "banner" "banner_alt.png" "$MODDIR/module.prop"
            else
                blocking_info="Loaded $blocked_mod blocking rules"
                [ "$blacklist_count" -gt 0 ] && blocking_info="Loaded $((blocked_mod - blacklist_count)) blocking rules + $blacklist_count (blacklist)"
                status_msg="Status: Protection is enabled ✅ | $blocking_info | ⚙️ Profile: $capitalized_profile${dns_status}"
                [ "$whitelist_count" -gt 0 ] && status_msg="$status_msg | Whitelist: $whitelist_count"
                [ "$custom_entries" -gt 0 ] && status_msg="$status_msg | Custom rules: $custom_entries"
                [ -n "$enabled_blocklists" ] && status_msg="$status_msg | Enabled Blocklists:$enabled_blocklists"
                setConfigProperty "name" "Kavacha | Not just a normal ad-blocker module ✨" "$MODDIR/module.prop"
                setConfigProperty "banner" "banner.png" "$MODDIR/module.prop"
            fi
        fi
    fi

    setConfigProperty "description" "$status_msg" "$MODDIR/module.prop"
    log_message "$status_msg"
    end_time=$(get_current_time)
    log_duration "Updating module status" "$start_time" "$end_time"
}

# ==================== Profiles ====================

# Apply a profile (base + _removed + _added) into $persist_dir/sources.txt.
# preserve_off=1 keeps # OFF # state of URLs that exist in the current sources.txt.
apply_profile_sources() {
    local pname="$1" preserve_off="${2:-1}"
    local base="" src="$persist_dir/sources.txt" work="${persist_dir}/.sources.apply.$$"
    if [ -f "$persist_dir/profiles/${pname}.txt" ]; then
        base="$persist_dir/profiles/${pname}.txt"
    elif [ -f "$MODDIR/profiles/${pname}.txt" ]; then
        base="$MODDIR/profiles/${pname}.txt"
    else
        return 1
    fi
    mkdir -p "$persist_dir/profiles"
    cp -f "$base" "$work"

    if [ "$preserve_off" = "1" ] && [ -s "$src" ]; then
        awk '
            function actual(line, a) {
                n = split(line, a, " ")
                if (a[1] == "#" && a[2] == "OFF" && a[3] == "#") return a[4]
                if (a[1] ~ /^#/) return ""
                return a[1]
            }
            NR == FNR {
                if ($0 ~ /^# OFF # /) off[actual($0)] = 1
                next
            }
            {
                if ($0 ~ /^# OFF # /) { print; next }
                u = actual($0)
                if (u == "") { print; next }
                if (u in off) print "# OFF # " $0; else print
            }
        ' "$src" "$work" > "${work}.tmp" && mv -f "${work}.tmp" "$work"
    fi

    if [ -s "$persist_dir/profiles/${pname}_removed.txt" ]; then
        awk '
            function actual(line, a) {
                n = split(line, a, " ")
                if (a[1] == "#" && a[2] == "OFF" && a[3] == "#") return a[4]
                if (a[1] ~ /^#/) return ""
                return a[1]
            }
            NR == FNR { rem[actual($0)] = 1; next }
            { u = actual($0); if (u == "" || !(u in rem)) print }
        ' "$persist_dir/profiles/${pname}_removed.txt" "$work" > "${work}.tmp" && mv -f "${work}.tmp" "$work"
    fi

    if [ -s "$persist_dir/profiles/${pname}_added.txt" ]; then
        awk '
            function actual(line, a) {
                n = split(line, a, " ")
                if (a[1] == "#" && a[2] == "OFF" && a[3] == "#") return a[4]
                if (a[1] ~ /^#/) return ""
                return a[1]
            }
            NR == FNR {
                u = actual($0)
                if (u != "" && !(u in user)) { user[u] = $0; order[++cnt] = u }
                next
            }
            {
                u = actual($0)
                if (u != "" && (u in user)) { print user[u]; delete user[u]; next }
                print
            }
            END {
                for (i = 1; i <= cnt; i++) {
                    u = order[i]
                    if (u in user) { print user[u]; delete user[u] }
                }
            }
        ' "$persist_dir/profiles/${pname}_added.txt" "$work" > "${work}.tmp" && mv -f "${work}.tmp" "$work"
    fi

    awk '
        function actual(line, a) {
            n = split(line, a, " ")
            if (a[1] == "#" && a[2] == "OFF" && a[3] == "#") return a[4]
            if (a[1] ~ /^#/) return ""
            return a[1]
        }
        {
            u = actual($0)
            if (u == "") { print; next }
            if (!seen[u]++) print
        }
    ' "$work" > "${work}.tmp" && mv -f "${work}.tmp" "$work"
    mv -f "$work" "$src"
    return 0
}

# Enable/disable a source URL in sources.txt (and keep profile tracking in sync).
source_state_apply() {
    local option="$1" domain="$2" tmpf="${persist_dir}/.sources.state.$$"
    local src="$persist_dir/sources.txt" added="$persist_dir/profiles/${profile}_added.txt" line

    if awk -v opt="$option" -v dom="$domain" '
        function actual(line, a) {
            n = split(line, a, " ")
            if (a[1] == "#" && a[2] == "OFF" && a[3] == "#") return a[4]
            if (a[1] ~ /^#/) return ""
            return a[1]
        }
        {
            if (NF && actual($0) == dom) {
                found = 1
                if (opt == "disable") { if ($0 !~ /^# OFF # /) $0 = "# OFF # " $0 }
                else { sub(/^# OFF # /, "", $0) }
            }
            print
        }
        END { exit(found ? 0 : 1) }
    ' "$src" > "$tmpf"; then
        mv -f "$tmpf" "$src"
    else
        rm -f "$tmpf"
        return 1
    fi

    if is_builtin_profile "$profile"; then
        if [ -s "$added" ] && awk -v dom="$domain" '
            function actual(line, a) {
                n = split(line, a, " ")
                if (a[1] == "#" && a[2] == "OFF" && a[3] == "#") return a[4]
                if (a[1] ~ /^#/) return ""
                return a[1]
            }
            actual($0) == dom { found = 1 }
            END { exit(found ? 0 : 1) }
        ' "$added"; then
            awk -v opt="$option" -v dom="$domain" '
                function actual(line, a) {
                    n = split(line, a, " ")
                    if (a[1] == "#" && a[2] == "OFF" && a[3] == "#") return a[4]
                    if (a[1] ~ /^#/) return ""
                    return a[1]
                }
                {
                    if (NF && actual($0) == dom) {
                        if (opt == "disable") { if ($0 !~ /^# OFF # /) $0 = "# OFF # " $0 }
                        else { sub(/^# OFF # /, "", $0) }
                    }
                    print
                }
            ' "$added" > "$tmpf" && mv -f "$tmpf" "$added"
        elif [ "$option" = "disable" ]; then
            # Remember disabled state of a base-profile source for future profile applies.
            line=$(awk -v dom="$domain" '
                function actual(line, a) {
                    n = split(line, a, " ")
                    if (a[1] == "#" && a[2] == "OFF" && a[3] == "#") return a[4]
                    if (a[1] ~ /^#/) return ""
                    return a[1]
                }
                actual($0) == dom { print; exit }
            ' "$src")
            if [ -n "$line" ]; then
                ensure_trailing_newline "$added"
                printf '%s\n' "$line" >> "$added"
            fi
        fi
    fi
    return 0
}

# Remove a source URL from sources.txt and keep profile tracking in sync.
source_remove_url() {
    local domain="$1" tmpf="${persist_dir}/.sources.rm.$$"
    local src="$persist_dir/sources.txt" removed_line base_has=0
    removed_line=$(awk -v dom="$domain" '
        function actual(line, a) {
            n = split(line, a, " ")
            if (a[1] == "#" && a[2] == "OFF" && a[3] == "#") return a[4]
            if (a[1] ~ /^#/) return ""
            return a[1]
        }
        actual($0) == dom { print; exit }
    ' "$src")
    [ -n "$removed_line" ] || return 1

    if is_builtin_profile "$profile"; then
        if [ -f "$MODDIR/profiles/${profile}.txt" ]; then
            base_has=$(awk -v dom="$domain" '
                function actual(line, a) {
                    n = split(line, a, " ")
                    if (a[1] == "#" && a[2] == "OFF" && a[3] == "#") return a[4]
                    if (a[1] ~ /^#/) return ""
                    return a[1]
                }
                actual($0) == dom { found = 1 }
                END { print found ? 1 : 0 }
            ' "$MODDIR/profiles/${profile}.txt")
        fi
        if [ "$base_has" = "1" ]; then
            ensure_trailing_newline "$persist_dir/profiles/${profile}_removed.txt"
            printf '%s\n' "$removed_line" >> "$persist_dir/profiles/${profile}_removed.txt"
        fi
        if [ -s "$persist_dir/profiles/${profile}_added.txt" ]; then
            awk -v dom="$domain" '
                function actual(line, a) {
                    n = split(line, a, " ")
                    if (a[1] == "#" && a[2] == "OFF" && a[3] == "#") return a[4]
                    if (a[1] ~ /^#/) return ""
                    return a[1]
                }
                actual($0) != dom
            ' "$persist_dir/profiles/${profile}_added.txt" > "$tmpf" && mv -f "$tmpf" "$persist_dir/profiles/${profile}_added.txt"
        fi
    fi

    awk -v dom="$domain" '
        function actual(line, a) {
            n = split(line, a, " ")
            if (a[1] == "#" && a[2] == "OFF" && a[3] == "#") return a[4]
            if (a[1] ~ /^#/) return ""
            return a[1]
        }
        actual($0) != dom
    ' "$src" > "$tmpf" && mv -f "$tmpf" "$src"
    return 0
}

# Edit a source URL (and its optional display name), preserving disabled state.
source_edit_url() {
    local old_url="$1" new_line="$2" tmpf="${persist_dir}/.sources.edit.$$"
    local src="$persist_dir/sources.txt" state base_has=0

    state=$(awk -v dom="$old_url" '
        function actual(line, a) {
            n = split(line, a, " ")
            if (a[1] == "#" && a[2] == "OFF" && a[3] == "#") return a[4]
            if (a[1] ~ /^#/) return ""
            return a[1]
        }
        actual($0) == dom { print ($0 ~ /^# OFF # /) ? "off" : "on"; exit }
    ' "$src")
    [ -n "$state" ] || return 1
    if [ "$state" = "off" ]; then
        case "$new_line" in
            "# OFF # "*) : ;;
            *) new_line="# OFF # $new_line" ;;
        esac
    fi

    awk -v dom="$old_url" -v nl="$new_line" '
        function actual(line, a) {
            n = split(line, a, " ")
            if (a[1] == "#" && a[2] == "OFF" && a[3] == "#") return a[4]
            if (a[1] ~ /^#/) return ""
            return a[1]
        }
        actual($0) == dom { print nl; next }
        { print }
    ' "$src" > "$tmpf" && mv -f "$tmpf" "$src"

    if is_builtin_profile "$profile"; then
        if [ -f "$MODDIR/profiles/${profile}.txt" ]; then
            base_has=$(awk -v dom="$old_url" '
                function actual(line, a) {
                    n = split(line, a, " ")
                    if (a[1] == "#" && a[2] == "OFF" && a[3] == "#") return a[4]
                    if (a[1] ~ /^#/) return ""
                    return a[1]
                }
                actual($0) == dom { found = 1 }
                END { print found ? 1 : 0 }
            ' "$MODDIR/profiles/${profile}.txt")
        fi
        if [ "$base_has" = "1" ]; then
            ensure_trailing_newline "$persist_dir/profiles/${profile}_removed.txt"
            printf '%s\n' "$old_url" >> "$persist_dir/profiles/${profile}_removed.txt"
        fi
        if [ -s "$persist_dir/profiles/${profile}_added.txt" ]; then
            awk -v dom="$old_url" -v nl="$new_line" '
                function actual(line, a) {
                    n = split(line, a, " ")
                    if (a[1] == "#" && a[2] == "OFF" && a[3] == "#") return a[4]
                    if (a[1] ~ /^#/) return ""
                    return a[1]
                }
                actual($0) == dom { print nl; next }
                { print }
            ' "$persist_dir/profiles/${profile}_added.txt" > "$tmpf" && mv -f "$tmpf" "$persist_dir/profiles/${profile}_added.txt"
        else
            ensure_trailing_newline "$persist_dir/profiles/${profile}_added.txt"
            printf '%s\n' "$new_line" >> "$persist_dir/profiles/${profile}_added.txt"
        fi
    fi
    return 0
}

# ==================== Query / Status ====================

query_domain() {
    [ $# -gt 0 ] || {
        echo "[!] Missing domain argument."
        echo "[i] Usage: kavacha --query-domain <domain> [domain2 ...]"
        return 1
    }
    if [ ! -f "$hosts_file" ]; then
        echo "[!] Hosts file not found: $hosts_file"
        return 1
    fi
    local raw query pattern ip dom status source found_any=0
    local qtmp="${tmp_hosts}_query.$$"
    local sb_domains="${tmp_hosts}_sb.$$"
    : > "$sb_domains"
    if ls "$persist_dir/cache/safebrowsing"/hosts* >/dev/null 2>&1; then
        cat "$persist_dir/cache/safebrowsing"/hosts* 2>/dev/null | awk 'NF >= 2 && $1 !~ /^#/ { print tolower($2) }' | sort -u > "$sb_domains"
    fi

    for raw in "$@"; do
        query=$(sanitize_domain "$raw")
        if [ -z "$query" ]; then
            echo "[!] Invalid query: $raw"
            continue
        fi
        case "$query" in
            *\**)
                pattern=$(printf '%s' "$query" | sed 's/[][\.^$+?(){}|]/\\&/g; s/\*/.*/g')
                awk -v pat="^${pattern}$" '$1 !~ /^#/ && NF >= 2 && tolower($2) ~ pat { print $1 " " $2 }' "$hosts_file" | head -n 50 > "$qtmp"
                ;;
            *)
                awk -v d="$query" '$1 !~ /^#/ && NF >= 2 && tolower($2) == tolower(d) { print $1 " " $2 }' "$hosts_file" | head -n 20 > "$qtmp"
                ;;
        esac
        if [ ! -s "$qtmp" ]; then
            echo "[i] $query: Not blocked"
            continue
        fi
        found_any=1
        while read -r ip dom; do
            case "$ip" in
                0.0.0.0|127.0.0.1) status="Blocked" ;;
                *) status="Redirected ($ip)" ;;
            esac
            source=""
            if [ -s "$persist_dir/blacklist.txt" ] && grep -qixF -- "$dom" "$persist_dir/blacklist.txt" 2>/dev/null; then
                source="blacklist"
            fi
            if [ -s "$persist_dir/custom_rules.txt" ] && awk -v d="$dom" '$1 !~ /^#/ && NF >= 2 && tolower($2) == tolower(d) { found = 1 } END { exit(found ? 0 : 1) }' "$persist_dir/custom_rules.txt"; then
                source="${source:+$source, }custom rule"
            fi
            if [ -s "$sb_domains" ] && grep -qxF -- "$(printf '%s' "$dom" | tr '[:upper:]' '[:lower:]')" "$sb_domains"; then
                source="${source:+$source, }safebrowsing"
            fi
            if [ -z "$source" ]; then
                source="blocklist"
            fi
            echo "[✓] $dom -> $status [$source]"
        done < "$qtmp"
    done
    rm -f "$qtmp" "$sb_domains"
    [ "$found_any" -eq 1 ]
}

show_status() {
    [ -f "$persist_dir/config.sh" ] && . "$persist_dir/config.sh"
    refresh_blocked_counts >/dev/null 2>&1
    local state profile_label sources_enabled sources_disabled last_mod
    [ -z "${profile:-}" ] && profile="default"
    profile_label="$(echo "$profile" | awk '{print toupper(substr($0,1,1)) substr($0,2)}')"
    if is_builtin_profile "$profile" && { [ -s "$persist_dir/profiles/${profile}_added.txt" ] || [ -s "$persist_dir/profiles/${profile}_removed.txt" ]; }; then
        profile_label="$profile_label (customized)"
    fi

    if [ -f "$persist_dir/reboot_required" ]; then
        state="Reboot required 🔃"
    elif [ -f "$persist_dir/mode_ready" ]; then
        state="Idle 💤 (awaiting hosts update)"
    elif is_protection_paused; then
        state="Paused ⏸️"
    elif is_default_hosts; then
        state="Disabled (hosts reset) ❌"
    elif [ "${mount_failed:-0}" -eq 1 ]; then
        state="Critical error (hosts mount failure) ❌"
    else
        state="Enabled ✅"
    fi

    sources_enabled=0
    sources_disabled=0
    if [ -s "$persist_dir/sources.txt" ]; then
        sources_enabled=$(awk 'NF && $1 !~ /^#/ { n++ } END { print n + 0 }' "$persist_dir/sources.txt")
        sources_disabled=$(grep -c '^# OFF # ' "$persist_dir/sources.txt" 2>/dev/null || true)
    fi
    last_mod=$(stat -c '%y' "$hosts_file" 2>/dev/null | cut -d'.' -f1)
    [ -n "$last_mod" ] || last_mod="-"

    identify_enabled_blocklists >/dev/null 2>&1
    echo "Kavacha ${version:-unknown}"
    echo "Protection  : $state"
    echo "Profile     : $profile_label"
    echo "Hosts mode  : $([ "${is_zn_detected:-0}" -eq 1 ] && echo 'zn-hostsredirect' || echo 'Standard mount')"
    echo "Blocked     : ${blocked_mod:-0} entries (module) / ${blocked_sys:-0} (system)"
    echo "Last update : $last_mod"
    echo "Blocklists  : ${enabled_blocklists:-none}"
    echo "Sources     : ${sources_enabled} enabled, ${sources_disabled} disabled"
    echo "Whitelist   : $(awk 'NF && $1 !~ /^#/ { n++ } END { print n + 0 }' "$persist_dir/whitelist.txt" 2>/dev/null) | Blacklist: $(awk 'NF && $1 !~ /^#/ { n++ } END { print n + 0 }' "$persist_dir/blacklist.txt" 2>/dev/null) | Custom rules: $(awk 'NF && $1 !~ /^#/ { n++ } END { print n + 0 }' "$persist_dir/custom_rules.txt" 2>/dev/null)"
    if [ "${daily_update:-0}" = "1" ]; then
        echo "Auto-update : enabled (every ${auto_update_interval:-12}h)"
    else
        echo "Auto-update : disabled"
    fi
    echo "DNS logging : $([ "${dns_logging:-0}" = "1" ] && echo enabled || echo disabled)"
    echo "Action mode : $([ "${action_mode:-0}" = "1" ] && echo 'Pause & Resume' || echo 'Update Hosts')"
}

# ==================== Auto update ====================

detect_cron_provider() {
    if command -v busybox >/dev/null 2>&1 && busybox crond --help >/dev/null 2>&1; then
        echo busybox
    elif command -v toybox >/dev/null 2>&1 && toybox crond --help >/dev/null 2>&1; then
        echo toybox
    else
        return 1
    fi
}

cron_cmd() {
    case "${CRON_PROVIDER:-}" in
        busybox) echo "busybox $1" ;;
        toybox)  echo "toybox $1" ;;
    esac
}

# Return PIDs of crond instances that serve our own job directory only.
find_our_crond_pids() {
    local job_dir="${1:-$persist_dir/auto_update}"
    if command -v busybox >/dev/null 2>&1 && busybox pgrep >/dev/null 2>&1; then
        busybox pgrep -f "crond.*${job_dir}" 2>/dev/null || true
    elif command -v toybox >/dev/null 2>&1 && toybox pgrep >/dev/null 2>&1; then
        toybox pgrep -f "crond.*${job_dir}" 2>/dev/null || true
    elif command -v pgrep >/dev/null 2>&1; then
        pgrep -f "crond.*${job_dir}" 2>/dev/null || true
    fi
}

# Parse auto-update interval: 6, 6h, 12H, 24, daily -> hours (1-24)
parse_interval() {
    local n="$1"
    case "$n" in
        daily|day) echo 24; return 0 ;;
    esac
    n="${n%h}"
    n="${n%H}"
    case "$n" in
        ''|*[!0-9]*) return 1 ;;
    esac
    [ "$n" -ge 1 ] && [ "$n" -le 24 ] || return 1
    echo "$n"
}

stop_auto_update_scheduler() {
    local pid
    if [ -f "$persist_dir/logs/auto_update.pid" ]; then
        pid=$(cat "$persist_dir/logs/auto_update.pid" 2>/dev/null)
        if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
            kill "$pid" >/dev/null 2>&1 || true
            sleep 0.2
            kill -0 "$pid" 2>/dev/null && kill -9 "$pid" >/dev/null 2>&1 || true
        fi
        rm -f "$persist_dir/logs/auto_update.pid"
    fi
    rm -f "$persist_dir/auto_update_fallback.sh"
    for pid in $(find_our_crond_pids "$persist_dir/auto_update"); do
        kill "$pid" >/dev/null 2>&1 || true
    done
    rm -rf "$persist_dir/auto_update"
}

auto_update_fallback() {
    local hours="${1:-${auto_update_interval:-12}}"
    local fallback_script="$persist_dir/auto_update_fallback.sh"
    local sleep_secs=$((hours * 3600))
    cat > "$fallback_script" << EOF
#!/system/bin/sh
LOGFILE="$persist_dir/logs/auto_update-fallback.log"
PID=\$\$
echo \$PID > "$persist_dir/logs/auto_update.pid"
echo "[\$(date '+%Y-%m-%d %H:%M:%S')] - Fallback auto update script started with PID \$PID" >> "\$LOGFILE" 2>&1
while true; do
    sleep $sleep_secs
    {
        echo "[\$(date '+%Y-%m-%d %H:%M:%S')] - Auto-update check started"
        if sh "$KAVACHA_MODULE_PATH/kavacha.sh" --update-hosts --quiet 2>&1; then
            echo "[\$(date '+%Y-%m-%d %H:%M:%S')] - Auto update completed successfully"
        else
            echo "[\$(date '+%Y-%m-%d %H:%M:%S')] - Auto update failed"
        fi
    } >> "\$LOGFILE" 2>&1
done
EOF
    chmod +x "$fallback_script"
    if command -v nohup >/dev/null 2>&1; then
        nohup sh "$fallback_script" >/dev/null 2>&1 &
    else
        sh "$fallback_script" >/dev/null 2>&1 &
    fi
    sleep 1

    if [ ! -f "$persist_dir/logs/auto_update.pid" ] || ! kill -0 "$(cat "$persist_dir/logs/auto_update.pid" 2>/dev/null)" 2>/dev/null; then
        echo "[!] Failed to start fallback auto update script."
        log_message ERROR "Fallback auto update script failed to stay alive"
        rm -f "$fallback_script"
        return 1
    fi
    return 0
}

enable_auto_update() {
    local interval_arg="${1:-}" hours start_time end_time
    local job_dir="$persist_dir/auto_update" job_file="$persist_dir/auto_update/root" cron_job
    PATH=/data/adb/ap/bin:/data/adb/ksu/bin:/data/adb/magisk:/data/data/com.termux/files/usr/bin:$PATH
    start_time=$(get_current_time)

    if [ -n "$interval_arg" ]; then
        hours=$(parse_interval "$interval_arg") || abort "Invalid interval '$interval_arg'. Use 1-24 hours (e.g. 6h, 12, 24h, daily)."
    else
        hours="${auto_update_interval:-12}"
        case "$hours" in ''|*[!0-9]*) hours=12 ;; esac
        [ "$hours" -ge 1 ] && [ "$hours" -le 24 ] || hours=12
    fi

    log_message "Enabling auto update has been initiated."
    if [ "${daily_update:-0}" = "1" ]; then
        echo "[*] Auto update already enabled, reconfiguring scheduler..."
        log_message "Auto update already enabled, reconfiguring scheduler."
        stop_auto_update_scheduler
    fi

    mkdir -p "$job_dir" "$persist_dir/logs"
    cron_job="0 */${hours} * * * ( sh ${KAVACHA_MODULE_PATH}/kavacha.sh --update-hosts --quiet >> ${persist_dir}/logs/auto_update-cron.log 2>&1 || echo \"Auto-update failed at \$(date)\" >> ${persist_dir}/logs/auto_update-cron.log )"

    if CRON_PROVIDER=$(detect_cron_provider); then
        local crond crontab crond_pid
        crond=$(cron_cmd crond)
        crontab=$(cron_cmd crontab)
        echo "[*] Enabling auto update via cron (every ${hours}h)."
        log_message "Enabling auto update via cron, Using $CRON_PROVIDER as cron provider."
        echo "$cron_job" > "$job_file"
        $crontab "$job_file" -c "$job_dir"
        log_message SUCCESS "Cron job added, running crond..."
        $crond -b -c "$job_dir" -L "$persist_dir/logs/auto_update-cron.log"
        log_message SUCCESS "Started crond successfully."
        sleep 1.5
        crond_pid=$(find_our_crond_pids "$job_dir" | head -n 1 || true)
        if [ -n "$crond_pid" ]; then
            log_message SUCCESS "crond started! (PID:$crond_pid)"
        else
            log_message WARN "crond process was not found, falling back to script loop method."
            echo "[!] Crond failed to run in the background, falling back to script loop method."
            rm -rf "$job_dir"
            auto_update_fallback "$hours" || abort "Failed to start auto update scheduler."
        fi
    else
        echo "[i] No cron provider detected, falling back to script loop method."
        log_message WARN "No cron provider detected, falling back to script loop method."
        auto_update_fallback "$hours" || abort "Failed to start auto update scheduler."
    fi
    setConfigProperty "auto_update_interval" "$hours"
    setConfigProperty "daily_update" "1"
    log_message SUCCESS "Auto update has been enabled (every ${hours}h)."
    end_time=$(get_current_time)
    log_duration "Enabling auto update" "$start_time" "$end_time"
    echo "[✓] Auto update has been enabled (every ${hours}h)."
}

disable_auto_update() {
    local start_time end_time
    PATH=/data/adb/ap/bin:/data/adb/ksu/bin:/data/adb/magisk:/data/data/com.termux/files/usr/bin:$PATH
    start_time=$(get_current_time)

    [ "${daily_update:-0}" = "0" ] && abort "Auto update is already disabled"
    log_message "Disabling auto update has been initiated."
    echo "[*] Disabling auto hosts update"
    stop_auto_update_scheduler
    setConfigProperty "daily_update" "0"
    end_time=$(get_current_time)
    log_message SUCCESS "Auto update has been disabled."
    log_duration "Disabling auto update" "$start_time" "$end_time"
    echo "[✓] Auto update has been disabled."
}

# ==================== Help ====================

help_menu() {
    echo ""
    echo "[i] Usage: kavacha [--argument] OPTIONAL: [--quiet]"
    echo "============= Hosts Management ============="
    echo "--adblock-switch, -as: Toggle protections on/off."
    echo "--profile, -p <default|lite|balanced|aggressive|custom>: Switch adblock level profile."
    echo "--reset-profile, -rp <profile>: Reset customizations of a profile."
    echo "--update-hosts, -u: Update the hosts file."
    echo "--reset, -r: Reset hosts file to default."
    echo "--auto-update, -a <enable|disable|interval> [hours]: Manage auto hosts update (1-24h, e.g. 6h/12/24/daily)."
    echo "--action-mode, -am <update|pause>: Set what the module action button does."
    echo ""
    echo "============= Customization ============="
    echo "--query-domain, -q <domain> [domain2 ...]: Query if a domain is blocked, redirected, or not blocked."
    echo "--dns-logging, -dl <enable|disable>: Enable or disable DNS logging."
    echo "--custom-rule, -cr <add|remove> <IP> <domain>: Add or remove custom hosts rules."
    echo ""
    echo "============= Sources Management ============="
    echo "--whitelist, -w <add|remove> <domain|pattern> <domain2> ...: Whitelist domain(s)."
    echo "--blacklist, -b <add|remove> <domain1> <domain2> ...: Blacklist domain(s)."
    echo "--custom-source, -c <add|remove|enable|disable|edit> ...: Manage custom hosts sources."
    echo ""
    echo "============= Block Lists Categories ============="
    echo "--block-porn, -bp <enable|disable>: Enable or disable porn domains blocking."
    echo "--block-gambling, -bg <enable|disable>: Enable or disable gambling domains blocking."
    echo "--block-fakenews, -bf <enable|disable>: Enable or disable fake news domains blocking."
    echo "--block-social, -bs <enable|disable>: Enable or disable social media domains blocking."
    echo "--block-trackers, -bt <enable|disable>: Enable or disable tracker domains blocking."
    echo "--block-safebrowsing, -bsb <enable|disable>: Enable or disable Google Safe Browsing domains blocking."
    echo ""
    echo "============= Information ============="
    echo "--status, -st: Show protection status summary."
    echo "--export-logs, -e: Export logs to a tarball in Download directory."
    echo "--version, -v: Display module version."
    echo "--help, -h: Display help."
    echo ""
    echo -e "\033[0;31m Example command: su -c kavacha --update-hosts\033[0m"
}
