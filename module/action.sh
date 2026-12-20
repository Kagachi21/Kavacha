#!/system/bin/sh
# ====== Kavacha Action script ======

# ====== Variables ======
MODDIR="/data/adb/modules/Kavacha"
persist_dir="/data/adb/Kavacha"

# Load config file
[ -f "$persist_dir/config.sh" ] && . "$persist_dir/config.sh"
action_mode="${action_mode:-0}"

# ====== Functions ======

# 1 - Abort function
abort() {
    echo "- $1"
    sleep 0.5
    exit 1
}

# 2 - April Fools prank function
april_fools() {
    touch "$persist_dir/get_pranked"
    clear
    echo "!!!!!!!!!!!!!!!!"
    echo "!!!  DANGER  !!!"
    echo "!!!!!!!!!!!!!!!!"
    sleep 3
    echo "- Your device is now hacked."
    sleep 1.5
    echo "- Bricking the device in"
    sleep 0.5
    echo "3..."
    sleep 1
    echo "2..."
    sleep 1
    echo "1..."
    sleep 3
    am start -a android.intent.action.VIEW -d "https://youtu.be/dQw4w9WgXcQ" >/dev/null 2>&1
    echo "- Happy April Fools!"
    exit
}

# Trigger April Fools prank :)
# Only starts at April 1st with 50% chance and if the prank hasn't been triggered yet.
if [ "$(date +%m%d)" = "0401" ] && [ $(( $(date +%S) % 2 )) -eq 0 ] && [ ! -f "$persist_dir/get_pranked" ]; then
    sleep 2
    echo ""
    echo "- FATAL ERROR OCCURED!"
    sleep 2
    april_fools
fi

# Clean up the prank flag after April 1st
[ "$(date +%m%d)" != "0401" ] && rm -f "$persist_dir/get_pranked" 2>/dev/null

# ====== Main Script ======
echo '██╗  ██╗ █████╗ ██╗   ██╗ █████╗  ██████╗██╗  ██╗ █████╗ '
echo '██║ ██╔╝██╔══██╗██║   ██║██╔══██╗██╔════╝██║  ██║██╔══██╗'
echo '█████╔╝ ███████║██║   ██║███████║██║     ███████║███████║'
echo '██╔═██╗ ██╔══██║╚██╗ ██╔╝██╔══██║██║     ██╔══██║██╔══██║'
echo '██║  ██╗██║  ██║ ╚████╔╝ ██║  ██║╚██████╗██║  ██║██║  ██║'
echo '╚═╝  ╚═╝╚═╝  ╚═╝  ╚═══╝  ╚═╝  ╚═╝ ╚═════╝╚═╝  ╚═╝╚═╝  ╚═╝'
echo " "
echo "==================================="
if [ "$action_mode" = "1" ]; then
    # Pause & Resume
    sh "$MODDIR/kavacha.sh" --adblock-switch || abort "[!] Failed to Resume/Pause"
else
    # Update Hosts
    sh "$MODDIR/kavacha.sh" --update-hosts --quiet || abort "[!] Failed to update hosts."
fi
