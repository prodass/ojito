#!/bin/sh
export LC_ALL=C
PATH=/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:/snap/bin
umask 077
[ -n "$HOME" ] || exit 1
data=${OJITO_RECORDER_DATA:-$HOME/.local/share/ojito/data}
mode=${1:-record}
metrics_cap=41943040
events_cap=10485760
case $mode in
    record | check) ;;
    *) exit 2 ;;
esac

has() {
    command -v "$1" >/dev/null 2>&1
}

limit() {
    if has timeout; then
        timeout "$@"
    else
        shift
        "$@"
    fi
}

if [ "$mode" = record ]; then
    [ -d "$data" ] || exit 1
    if ! mkdir "$data/.lock" 2>/dev/null; then
        [ -n "$(find "$data/.lock" -maxdepth 0 -mmin +5 2>/dev/null)" ] || exit 0
        rmdir "$data/.lock" 2>/dev/null
        mkdir "$data/.lock" 2>/dev/null || exit 0
    fi
    trap 'rmdir "$data/.lock" 2>/dev/null' EXIT
    trap 'exit 1' HUP INT TERM
fi

set -- $(date -u '+%s %Y%m%d')
now=$1
day=$2
first=
[ -e "$data/m-$day" ] || first=1

rotated=
if [ "$mode" = record ]; then
    for file in "$data"/m-* "$data"/e-*; do
        case $file in
            *.gz | *-"$day" | *'*') continue ;;
        esac
        gzip -f "$file" 2>/dev/null && rotated=1
    done
fi

cgroups=
signature=
for dir in /sys/fs/cgroup/system.slice/docker-*.scope /sys/fs/cgroup/docker/*; do
    [ -r "$dir/cpu.stat" ] || continue
    id=${dir##*/}
    id=${id#docker-}
    id=${id%.scope}
    case $id in
        '' | *[!0-9a-f]*) continue ;;
    esac
    cgroups="$cgroups $dir"
    signature="$signature $id"
done

previous_full=
[ -r "$data/full" ] && IFS= read -r previous_full < "$data/full"

if [ "$mode" = record ]; then
    previous=
    [ -r "$data/cgroups" ] && IFS= read -r previous < "$data/cgroups"
    if [ "$signature" != "$previous" ]; then
        if ! has docker; then
            printf '%s\n' "$signature" > "$data/cgroups"
        elif limit 3 docker ps -a --no-trunc --format '{{.ID}} {{.Names}}' > "$data/names.new" 2>/dev/null; then
            mv -f "$data/names.new" "$data/names"
            gone=
            for id in $previous; do
                case "$signature " in
                    *" $id "*) ;;
                    *) gone="$gone $id" ;;
                esac
            done
            if [ -n "$gone" ] && [ "${previous_full#*e}" = "$previous_full" ]; then
                # shellcheck disable=SC2086
                limit 3 docker inspect --format '{{.Name}} {{.State.ExitCode}} {{.State.OOMKilled}}' $gone 2>/dev/null |
                    awk -v ts="$now" '{ sub(/^\//, "", $1); print substr(ts "\tx\t" $1 " " $2 " " $3, 1, 300) }' >> "$data/e-$day"
            fi
            printf '%s\n' "$signature" > "$data/cgroups"
        fi
    fi
fi

set -- "$HOME/.ssh/authorized_keys" "$HOME/.ssh/authorized_keys2" "$HOME/.ssh/rc" "$HOME/.bashrc" "$HOME/.profile" \
    "$HOME/.config/systemd/user" "$HOME/.config/systemd/user/"*.service "$HOME/.config/systemd/user/"*.timer /etc/passwd /etc/group /etc/shadow /etc/gshadow \
    /etc/sudoers /etc/sudoers.d /etc/sudoers.d/* /etc/crontab /etc/cron.d /etc/cron.d/* \
    /etc/systemd/system /etc/systemd/system/*.service /etc/systemd/system/*.timer \
    /etc/ssh/sshd_config /etc/ssh/sshd_config.d /etc/ssh/sshd_config.d/* /etc/ld.so.preload \
    /var/log/dpkg.log /var/log/fail2ban.log "$data"/m-* "$data"/e-*

if has mawk; then
    awk=mawk
else
    awk=awk
fi

directives=$({
    limit 2 df -P -k -x tmpfs -x devtmpfs -x overlay -x squashfs
    echo '#'
    stat -c '%Y %Z %s %n' -- "$@"
} 2>/dev/null | "$awk" -v now="$now" -v day="$day" -v mode="$mode" -v data="$data" -v cgroups="$cgroups" -v mcap="$metrics_cap" -v ecap="$events_cap" '
    function first(path,   line) {
        if ((getline line < path) <= 0) line = ""
        close(path)
        return line
    }
    function key(path, name,   line, f, found) {
        found = ""
        while ((getline line < path) > 0) {
            split(line, f, " ")
            if (f[1] == name) { found = f[2]; break }
        }
        close(path)
        return found
    }
    function number(value) {
        return value ~ /^[0-9]+$/ ? value : "-"
    }
    function scaled(value, unit) {
        return value ~ /^[0-9]+$/ ? sprintf("%.0f", int(value / unit)) : "-"
    }
    function clean(value) {
        gsub(/[^A-Za-z0-9._:@+=\/-]/, "_", value)
        return value == "" ? "_" : value
    }
    function hex(value,   i, total) {
        total = 0
        for (i = 1; i <= length(value); i++) total = total * 16 + index("0123456789ABCDEF", toupper(substr(value, i, 1))) - 1
        return total
    }
    function pressure(path,   line, f, i, n, some, full) {
        some = "-"; full = "-"
        while ((getline line < path) > 0) {
            n = split(line, f, " ")
            for (i = 2; i <= n; i++) if (substr(f[i], 1, 6) == "total=") {
                if (f[1] == "full") full = scaled(substr(f[i], 7), 1000); else some = scaled(substr(f[i], 7), 1000)
            }
        }
        close(path)
        return some " " full
    }
    function event(tag, payload) {
        events = events substr(now "\t" tag "\t" payload, 1, 300) "\n"
    }
    function budget(class, cap, incoming,   total, oldest, newest, name) {
        if (today[class] + incoming > cap) return 1
        newest = ""
        for (name in archive) if (substr(name, 1, 1) == class && name > newest) newest = name
        total = used[class] + incoming
        while (total > cap) {
            oldest = ""
            for (name in archive) if (substr(name, 1, 1) == class && name != newest && (oldest == "" || name < oldest)) oldest = name
            if (oldest == "") break
            total -= archive[oldest]
            delete archive[oldest]
            drops = drops "drop " oldest "\n"
        }
        return 0
    }
    function server(   line, f, cpu, memory, iface, rx, tx, load) {
        cpu = "- - - - - - - -"
        while ((getline line < "/proc/stat") > 0) {
            split(line, f, " ")
            if (f[1] == "cpu") cpu = number(f[2]) " " number(f[3]) " " number(f[4]) " " number(f[5]) " " number(f[6]) " " number(f[7]) " " number(f[8]) " " number(f[9])
            else if (f[1] ~ /^cpu[0-9]+$/) cores++
            else if (f[1] == "btime") boot = number(f[2])
        }
        close("/proc/stat")
        while ((getline line < "/proc/meminfo") > 0) { split(line, f, " "); memory[f[1]] = f[2] }
        close("/proc/meminfo")
        iface = ""
        while ((getline line < "/proc/net/route") > 0) { split(line, f, " "); if (f[2] == "00000000" && iface == "") iface = f[1] }
        close("/proc/net/route")
        rx = "-"; tx = "-"
        while ((getline line < "/proc/net/dev") > 0) {
            sub(/:/, " ", line)
            if (split(line, f, " ") >= 10 && f[2] ~ /^[0-9]+$/) hostInterfaces = hostInterfaces " " f[1]
            if (iface != "" && f[1] == iface) { rx = scaled(f[2], 1024); tx = scaled(f[10], 1024) }
        }
        close("/proc/net/dev")
        split(first("/proc/loadavg"), load, " ")
        return "1 " now " " boot " " (cores + 0) " c " cpu \
            " m " number(memory["MemTotal:"]) " " number(memory["MemAvailable:"]) " " number(memory["SwapTotal:"]) " " number(memory["SwapFree:"]) \
            " n " rx " " tx " l " load[1] " " load[2] " " load[3] \
            " p " pressure("/proc/pressure/cpu") " " pressure("/proc/pressure/memory") " " pressure("/proc/pressure/io")
    }
    function containers(   out, line, f, name, dirs, n, a, dir, id, read, written, pid, rx, tx, path, i, m, interfaces) {
        out = ""
        while ((getline line < (data "/names")) > 0) { split(line, f, " "); name[f[1]] = f[2] }
        close(data "/names")
        n = split(cgroups, dirs, " ")
        for (a = 1; a <= n; a++) {
            dir = dirs[a]
            id = dir; sub(/.*\//, "", id); sub(/^docker-/, "", id); sub(/\.scope$/, "", id)
            read = 0; written = 0
            while ((getline line < (dir "/io.stat")) > 0) {
                m = split(line, f, " ")
                for (i = 2; i <= m; i++) {
                    if (substr(f[i], 1, 7) == "rbytes=") read += substr(f[i], 8)
                    else if (substr(f[i], 1, 7) == "wbytes=") written += substr(f[i], 8)
                }
            }
            close(dir "/io.stat")
            rx = 0; tx = 0; interfaces = ""
            pid = first(dir "/cgroup.procs")
            if (pid ~ /^[0-9]+$/) {
                path = "/proc/" pid "/net/dev"
                while ((getline line < path) > 0) {
                    sub(/:/, " ", line)
                    if (split(line, f, " ") < 10 || f[2] !~ /^[0-9]+$/) continue
                    interfaces = interfaces " " f[1]
                    if (f[1] != "lo") { rx += f[2]; tx += f[10] }
                }
                close(path)
                if (interfaces != "" && interfaces == hostInterfaces) { rx = "-"; tx = "-" }
            }
            out = out sprintf("\tk %s %s %s %s %s %s %s %s %s %s %s", scaled(key(dir "/cpu.stat", "usage_usec"), 1000), number(key(dir "/cpu.stat", "nr_throttled")),
                scaled(first(dir "/memory.current"), 1024), scaled(first(dir "/memory.peak"), 1024), number(key(dir "/memory.events", "oom_kill")),
                scaled(sprintf("%.0f", read), 1024), scaled(sprintf("%.0f", written), 1024), (rx == "-" ? "-" : scaled(sprintf("%.0f", rx), 1024)), (tx == "-" ? "-" : scaled(sprintf("%.0f", tx), 1024)), number(first(dir "/pids.current")), clean((id in name) ? name[id] : substr(id, 1, 12)))
        }
        return out
    }
    function processes(   a, line, left, right, rest, step, pid, f, n, list, comm, start, ticks, pages, used, interval, chosen, k, best, value, i, uid, rss, out, account, picked) {
        n = 0
        for (a = 1; a < ARGC; a++) {
            if ((getline line < ARGV[a]) <= 0) { close(ARGV[a]); continue }
            close(ARGV[a])
            left = index(line, "("); right = 0; rest = line
            while ((step = index(rest, ")")) > 0) { right += step; rest = substr(rest, step + 1) }
            if (left < 3 || right <= left) continue
            pid = substr(line, 1, left - 2)
            if (pid !~ /^[0-9]+$/ || split(substr(line, right + 2), f, " ") < 22) continue
            list[++n] = pid
            comm[pid] = substr(line, left + 1, right - left - 1)
            start[pid] = f[20]; ticks[pid] = f[12] + f[13]; pages[pid] = f[22] + 0
            state = state "P " pid " " f[20] " " ticks[pid] "\n"
        }
        interval = (lastRun ~ /^[0-9]+$/) ? now - lastRun : 0
        for (i = 1; i <= n; i++) {
            pid = list[i]
            used[pid] = (interval > 0 && (pid in oldStart) && oldStart[pid] == start[pid]) ? ticks[pid] - oldTicks[pid] : 0
        }
        for (k = 1; k <= 10; k++) {
            best = ""; value = -1
            for (i = 1; i <= n; i++) {
                pid = list[i]
                if (pid in picked) continue
                if (k <= 5 && used[pid] > value) { value = used[pid]; best = pid }
                if (k > 5 && pages[pid] > value) { value = pages[pid]; best = pid }
            }
            if (best != "") { picked[best] = 1; chosen[k] = best }
        }
        while ((getline line < "/etc/passwd") > 0) { split(line, f, ":"); account[f[3]] = f[1] }
        close("/etc/passwd")
        out = ""
        for (k = 1; k <= 10; k++) {
            if (!(k in chosen)) continue
            pid = chosen[k]; uid = ""; rss = ""
            while ((getline line < ("/proc/" pid "/status")) > 0) {
                split(line, f, " ")
                if (f[1] == "Uid:") uid = f[2]
                else if (f[1] == "VmRSS:") rss = f[2]
            }
            close("/proc/" pid "/status")
            if (uid == "") continue
            out = out sprintf("\tt %d %s %s %s", interval > 0 ? used[pid] * 10 / interval : 0, number(rss == "" ? 0 : rss), clean((uid in account) ? account[uid] : uid), clean(comm[pid]))
        }
        return out
    }
    function sockets(   files, n, i, line, f, kind, port) {
        n = split("tcp tcp6 udp udp6", files, " ")
        for (i = 1; i <= n; i++) {
            while ((getline line < ("/proc/net/" files[i])) > 0) {
                split(line, f, " ")
                if (substr(files[i], 1, 3) == "tcp" && f[4] == "0A") listening[files[i] " " f[2]] = 1
                else if (substr(files[i], 1, 3) == "udp" && f[4] == "07" && f[3] ~ /^0+:0000$/) {
                    port = hex(substr(f[2], index(f[2], ":") + 1))
                    if (port < 32768) listening[files[i] " " f[2]] = 1
                }
            }
            close("/proc/net/" files[i])
        }
        for (kind in listening) {
            state = state "S " kind "\n"
            if (known && !(kind in oldSocket)) event("p", "+ " kind)
        }
        for (kind in oldSocket) if (!(kind in listening)) event("p", "- " kind)
    }
    BEGIN {
        while ((getline line < (data "/state")) > 0) {
            split(line, f, " ")
            if (f[1] == "T") lastRun = f[2]
            else if (f[1] == "B") oldBoot = f[2]
            else if (f[1] == "P") { oldStart[f[2]] = f[3]; oldTicks[f[2]] = f[4] }
            else if (f[1] == "S") oldSocket[f[2] " " f[3]] = 1
            else if (f[1] == "I") { path = line; sub(/^I [^ ]+ [^ ]+ [^ ]+ /, "", path); oldFile[path] = f[2] " " f[3] " " f[4]; current = 1 }
            else if (f[1] == "F") { path = line; sub(/^F [^ ]+ /, "", path); oldMtime[path] = f[2]; legacy = 1 }
            else if (f[1] == "O") offset[f[2]] = f[3]
        }
        close(data "/state")
        known = lastRun != ""
        legacy = legacy && !current
        disks = ""; logs = ""
        stage = "df"
        while ((getline line < "/dev/stdin") > 0) {
            if (line == "#") { stage = "stat"; continue }
            n = split(line, f, " ")
            if (stage == "df") {
                if (n < 6 || f[2] !~ /^[0-9]+$/) continue
                mount = f[6]
                for (i = 7; i <= n; i++) mount = mount "_" f[i]
                disks = disks "\td " f[2] " " number(f[3]) " " number(f[4]) " " clean(mount)
                continue
            }
            path = line; sub(/^[^ ]+ [^ ]+ [^ ]+ /, "", path)
            if (index(path, data "/") == 1) {
                name = substr(path, length(data) + 2)
                class = substr(name, 1, 1)
                used[class] += f[3]
                if (name == class "-" day) today[class] = f[3]
                else archive[name] = f[3]
                continue
            }
            if (path == "/var/log/dpkg.log" || path == "/var/log/fail2ban.log") {
                state = state "O " path " " f[3] "\n"
                if (!(path in offset)) continue
                if (f[3] + 0 > offset[path] + 0) logs = logs "log " path " " offset[path] " " (f[3] - offset[path]) "\n"
                else if (f[3] + 0 < offset[path] + 0) logs = logs "log " path " 0 " f[3] "\n"
                continue
            }
            seen[path] = 1
            state = state "I " f[1] " " f[2] " " f[3] " " path "\n"
            if (!known) continue
            if (path in oldFile) { if (oldFile[path] != f[1] " " f[2] " " f[3]) event("f", f[1] " " path) }
            else if (path in oldMtime) { if (oldMtime[path] != f[1]) event("f", f[1] " " path) }
            else if (!legacy) event("f", f[1] " " path)
        }
        for (path in oldFile) if (!(path in seen)) event("f", "0 " path)
        for (path in oldMtime) if (!(path in seen)) event("f", "0 " path)
        line = server()
        line = line disks containers() processes()
        if (mode == "check") { print line; exit }
        state = "T " now "\nB " boot "\n" state
        if (known && oldBoot != "" && boot != oldBoot) event("r", boot)
        sockets()
        metricsFull = budget("m", mcap, length(line) + 1)
        eventsFull = budget("e", ecap, length(events) + 262144)
        print "full " metricsFull " " eventsFull
        printf "%s%s", drops, logs
        if (!metricsFull) print line >> (data "/m-" day)
        if (!eventsFull && events != "") printf "%s", events >> (data "/e-" day)
        printf "%s", state > (data "/state.new")
        exit
    }' /proc/[0-9]*/stat)
status=$?

if [ "$mode" = check ]; then
    printf '%s\n' "$directives"
    exit 0
fi

failed=
if [ "$status" -ne 0 ] || [ ! -s "$data/state.new" ]; then
    failed=1
    directives=
fi

metrics_full=1
events_full=1
while read -r kind path from count; do
    case $kind:$path in
        full:*)
            metrics_full=$path
            events_full=$from
            ;;
        drop:*/*) ;;
        drop:[me]-[0-9]*) rm -f "$data/$path" ;;
        log:/var/log/dpkg.log)
            [ "$events_full" = 0 ] && tail -c +"$((from + 1))" "$path" 2>/dev/null | head -c "$count" |
                awk -v ts="$now" '/ (install|upgrade|remove|purge) / && ++n <= 200 { print substr(ts "\td\t" $0, 1, 300) }' >> "$data/e-$day"
            ;;
        log:/var/log/fail2ban.log)
            [ "$events_full" = 0 ] && tail -c +"$((from + 1))" "$path" 2>/dev/null | head -c "$count" |
                awk -v ts="$now" '/ (Ban|Unban) / && ++n <= 200 { print substr(ts "\tb\t" $0, 1, 300) }' >> "$data/e-$day"
            ;;
    esac
done <<EOF
$directives
EOF

if [ "$events_full" = 0 ] && has journalctl; then
    if [ -s "$data/journal.cursor" ]; then
        set --
    else
        set -- --since=-2min
    fi
    limit 10 journalctl -q --no-pager -o short-unix --cursor-file="$data/journal.cursor" "$@" \
        SYSLOG_IDENTIFIER=sshd SYSLOG_IDENTIFIER=sshd-session SYSLOG_IDENTIFIER=sudo SYSLOG_IDENTIFIER=su \
        SYSLOG_IDENTIFIER=useradd SYSLOG_IDENTIFIER=userdel SYSLOG_IDENTIFIER=usermod SYSLOG_IDENTIFIER=groupadd \
        SYSLOG_IDENTIFIER=groupdel SYSLOG_IDENTIFIER=gpasswd SYSLOG_IDENTIFIER=passwd SYSLOG_IDENTIFIER=chpasswd \
        + _TRANSPORT=kernel PRIORITY=0 PRIORITY=1 PRIORITY=2 PRIORITY=3 \
        + _PID=1 PRIORITY=0 PRIORITY=1 PRIORITY=2 PRIORITY=3 PRIORITY=4 2>/dev/null |
        awk -v ts="$now" '
            function keep(class, limit, text,   stamp) {
                if (++kept[class] > limit) return
                stamp = $1; sub(/\..*/, "", stamp)
                print substr(stamp "\tj\t" text, 1, 300)
            }
            function overflow(class, limit) {
                if (kept[class] > limit) printf "%s\to\tjournal %s %d\n", ts, class, kept[class] - limit
            }
            {
                text = $0; sub(/^[^ ]+ [^ ]+ /, "", text)
                ident = $3; sub(/\[.*/, "", ident); sub(/:$/, "", ident)
            }
            ident == "sshd" || ident == "sshd-session" {
                if ($4 == "Accepted") keep("auth", 200, text)
                else if ($4 == "Failed" || $4 == "Invalid" || /authentication failure|maximum authentication|Did not receive identification/) keep("sshd", 50, text)
                next
            }
            ident == "sudo" && text ~ /^[^ ]+ +[^ ]+ : \(command continued\)/ { next }
            ident ~ /^(sudo|su|useradd|userdel|usermod|groupadd|groupdel|gpasswd|passwd|chpasswd)$/ {
                if (ident == "sudo" && (start = index(text, "COMMAND=")) > 0 && (space = index(substr(text, start + 8), " ")) > 0) text = substr(text, 1, start + 6 + space)
                keep("auth", 200, text)
                next
            }
            ident == "kernel" || $3 == "systemd[1]:" { keep("err", 40, text) }
            END { overflow("auth", 200); overflow("sshd", 50); overflow("err", 40) }' >> "$data/e-$day"
fi

if [ -n "$failed" ]; then
    rm -f "$data/state.new"
else
    mv -f "$data/state.new" "$data/state"
    marker=
    [ "$metrics_full" = 1 ] && marker=m
    [ "$events_full" = 1 ] && marker="${marker:+$marker }e"
    if [ -n "$marker" ]; then
        printf '%s\n' "$marker" > "$data/full"
    elif [ -e "$data/full" ]; then
        rm -f "$data/full"
    fi
fi

{ [ -n "$rotated" ] || [ -n "$first" ] || [ "$metrics_full$events_full" != 00 ]; } && find "$data" -maxdepth 1 -name '[me]-*.gz' -mtime +30 -delete 2>/dev/null
[ -z "$failed" ]
