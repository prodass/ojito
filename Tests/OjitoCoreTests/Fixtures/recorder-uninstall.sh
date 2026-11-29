set -e
line='*/2 * * * * nice -n 19 sh "$HOME/.local/share/ojito/recorder.sh" >/dev/null 2>&1'
current=$(LC_ALL=C crontab -l 2>&1) || case $current in *"no crontab"*) current= ;; *) exit 4 ;; esac
if printf '%s\n' "$current" | grep -qxF "$line"; then
    printf '%s\n' "$current" | grep -vxF "$line" | crontab -
fi
dir="$HOME/.local/share/ojito"
if [ -n "$HOME" ] && [ -d "$dir" ] && [ ! -L "$dir" ]; then rm -rf "$dir"; fi
