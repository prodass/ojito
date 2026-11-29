set -e
dir="$HOME/.local/share/ojito"
if [ -L "$dir" ] || [ -L "$dir/data" ]; then exit 3; fi
mkdir -p "$dir/data"
chmod 700 "$dir" "$dir/data"
cat > "$dir/recorder.sh.new"
chmod 700 "$dir/recorder.sh.new"
mv -f "$dir/recorder.sh.new" "$dir/recorder.sh"
sha256sum "$dir/recorder.sh"
sh "$dir/recorder.sh" check
current=$(LC_ALL=C crontab -l 2>&1) || case $current in *"no crontab"*) current= ;; *) exit 4 ;; esac
{ [ -z "$current" ] || printf '%s\n' "$current" | grep -vF '.local/share/ojito/recorder.sh' || true; echo '*/2 * * * * nice -n 19 sh "$HOME/.local/share/ojito/recorder.sh" >/dev/null 2>&1'; } | crontab -
