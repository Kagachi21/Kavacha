#!/system/bin/sh
# Kavacha uninstaller
rm -rf /data/adb/Kavacha
# Remove legacy data only when no legacy Re-Malwack module is installed anymore
[ -d /data/adb/modules/Re-Malwack ] || rm -rf /data/adb/Re-Malwack
for bindir in /data/adb/ksu/bin /data/adb/ap/bin /data/adb/magisk; do
    rm -f "$bindir/kavacha" "$bindir/rmlwk"
done
if [ -f "$INFO" ]; then
    while read -r LINE; do
        if [ "$(echo -n "$LINE" | tail -c 1)" = "~" ]; then
            continue
        elif [ -f "$LINE~" ]; then
            mv -f "$LINE~" "$LINE"
        else
            rm -f "$LINE"
            while true; do
                LINE=$(dirname "$LINE")
                [ "$(ls -A "$LINE" 2>/dev/null)" ] && break 1 || rm -rf "$LINE"
            done
        fi
    done < "$INFO"
    rm -f "$INFO"
fi
