set -e
dir="$HOME/.local/share/ojito"
line='*/2 * * * * nice -n 19 sh "$HOME/.local/share/ojito/recorder.sh" >/dev/null 2>&1'
if [ -L "$dir" ] || [ -L "$dir/data" ]; then exit 3; fi
current=$(LC_ALL=C crontab -l 2>&1) || case $current in *"no crontab"*) current= ;; *) exit 4 ;; esac
mkdir -p "$dir/data"
chmod 700 "$dir" "$dir/data"
rm -f "$dir/recorder.sh.new"
cat > "$dir/recorder.sh.new"
chmod 700 "$dir/recorder.sh.new"
actual=$(sha256sum < "$dir/recorder.sh.new") || actual=
[ "${actual%% *}" = <expected-hash> ] || { rm -f "$dir/recorder.sh.new"; exit 6; }
check=$(sh "$dir/recorder.sh.new" check) || { rm -f "$dir/recorder.sh.new"; exit 5; }
case $check in "1 "*" c "*) ;; *) rm -f "$dir/recorder.sh.new"; exit 5 ;; esac
mv -f "$dir/recorder.sh.new" "$dir/recorder.sh"
sha256sum "$dir/recorder.sh"
printf '%s\n' "$check"
if ! printf '%s\n' "$current" | grep -qxF "$line"; then
    { [ -z "$current" ] || printf '%s\n' "$current"; printf '%s\n' "$line"; } | crontab -
fi
