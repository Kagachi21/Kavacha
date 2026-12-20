#!/system/bin/sh
# Checking and disabling other hosts modules
# Some nerds are installing multiple adblock modules after installing Kavacha
# Thinking that will push adblocking to max, but it only causes conflicts and issues 😭
MODDIR="${0%/*}"
for module in /data/adb/modules/*; do
    [ -d "$module" ] || continue
    [ "$module" = "$MODDIR" ] && continue
    [ -f "$module/module.prop" ] || continue
    module_id="$(grep '^id=' "$module/module.prop" 2>/dev/null | head -n 1 | cut -d= -f2- | tr -d '\r')"
    case "$module_id" in
        ""|Kavacha|Re-Malwack) continue ;;
    esac
    if [ -f "$module/system/etc/hosts" ] && [ ! -f "$module/disable" ] && [ ! -f "$module/remove" ]; then
        touch "$module/disable"
    fi
done
