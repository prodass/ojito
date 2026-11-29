current=$(LC_ALL=C crontab -l 2>&1) || case $current in *"no crontab"*) current= ;; *) exit 4 ;; esac
if printf '%s\n' "$current" | grep -qF '.local/share/ojito/recorder.sh'; then printf '%s\n' "$current" | grep -vF '.local/share/ojito/recorder.sh' | crontab -; fi
dir="$HOME/.local/share/ojito"
if [ -n "$HOME" ] && [ -d "$dir" ] && [ ! -L "$dir" ]; then rm -rf "$dir"; fi
