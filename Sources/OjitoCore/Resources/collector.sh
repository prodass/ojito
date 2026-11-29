#!/bin/sh
sections=",${OJITO_SECTIONS:-core,disk,os,docker,restarts,services},"
cgroup_root=${OJITO_CGROUP_ROOT:-/sys/fs/cgroup}
proc_root=${OJITO_PROC_ROOT:-/proc}
docker_format='{"ID":{{json .ID}},"Names":{{json .Names}},"Image":{{json .Image}},"State":{{json .State}},"Status":{{json .Status}},"Ports":{{json .Ports}}}'

wants() {
    case $sections in
        *",$1,"*) return 0 ;;
    esac
    return 1
}

section() {
    printf '===%s===\n' "$1"
}

has() {
    command -v "$1" >/dev/null 2>&1
}

limit() {
    seconds=$1
    shift
    if has timeout; then
        timeout "$seconds" "$@"
        return
    fi
    "$@" &
    worker=$!
    (
        trap 'kill "$nap" 2>/dev/null; exit 0' TERM
        sleep "$seconds" &
        nap=$!
        wait "$nap" && kill "$worker" 2>/dev/null
    ) >/dev/null 2>&1 &
    watchdog=$!
    wait "$worker"
    outcome=$?
    kill "$watchdog" 2>/dev/null
    return $outcome
}

read_cgroups() {
    running=$(printf '%s\n' "$containers" | grep -e '"State":"running"' -e '"Status":"Up' |
        sed -n 's/.*"ID":"\([0-9a-f]\{12,64\}\)".*/\1/p')
    [ -n "$running" ] || return 0
    for id in $running; do
        for dir in "$cgroup_root/system.slice/docker-$id"*.scope "$cgroup_root/docker/$id"*; do
            if [ -r "$dir/cpu.stat" ]; then
                printf '%s %s\n' "$id" "$dir"
                break
            fi
        done
    done | awk '
        function first(path,   line) {
            if ((getline line < path) <= 0) line = ""
            close(path)
            return line
        }
        function value(path, key,   line, parts, found) {
            found = ""
            while ((getline line < path) > 0) {
                split(line, parts, " ")
                if (parts[1] == key) { found = parts[2]; break }
            }
            close(path)
            return found
        }
        {
            id = $1
            dir = substr($0, length(id) + 2)
            usage = value(dir "/cpu.stat", "usage_usec")
            current = first(dir "/memory.current")
            if (usage !~ /^[0-9]+$/ || current !~ /^[0-9]+$/) next
            inactive = value(dir "/memory.stat", "inactive_file")
            limit = first(dir "/memory.max")
            print "C", id, usage, current, (inactive ~ /^[0-9]+$/ ? inactive : 0), (limit ~ /^[0-9]+$/ ? limit : "max")
            count++
        }
        END {
            if (count && (getline line < "/proc/uptime") > 0) {
                split(line, parts, " ")
                print "U", parts[1]
            }
        }'
}

read_processes() {
    page_size=$(getconf PAGESIZE 2>/dev/null)
    case $page_size in
        '' | *[!0-9]*) page_size=4096 ;;
    esac
    awk -v root="$proc_root" -v page="$page_size" '
        function emit(line,   left, right, rest, step, pid, f) {
            left = index(line, "(")
            right = 0
            rest = line
            while ((step = index(rest, ")")) > 0) {
                right += step
                rest = substr(rest, step + 1)
            }
            if (left < 3 || right <= left) return
            pid = substr(line, 1, left - 2)
            if (pid !~ /^[0-9]+$/) return
            if (split(substr(line, right + 2), f, " ") < 22) return
            if (f[12] !~ /^[0-9]+$/ || f[13] !~ /^[0-9]+$/ || f[20] !~ /^[0-9]+$/ || f[22] !~ /^[0-9]+$/) return
            printf "P %s %s %.0f %s %s\n", pid, f[20], f[12] + f[13], f[22], substr(line, left + 1, right - left - 1)
        }
        BEGIN {
            if ((getline line < (root "/stat")) <= 0) exit
            close(root "/stat")
            if (split(line, cpu, " ") < 5 || cpu[1] != "cpu") exit
            total = 0
            for (i = 2; i <= 9; i++) total += cpu[i]
            memory = 0
            while ((getline line < (root "/meminfo")) > 0) {
                split(line, field, " ")
                if (field[1] == "MemTotal:") { memory = field[2]; break }
            }
            close(root "/meminfo")
            printf "T %.0f %.0f %s\n", total, memory, page
            for (i = 1; i < ARGC; i++) {
                if ((getline line < ARGV[i]) > 0) emit(line)
                close(ARGV[i])
            }
            exit
        }' "$proc_root"/[0-9]*/stat 2>/dev/null
}

if wants core; then
    section STAT
    grep '^cpu ' /proc/stat 2>/dev/null

    section LOADAVG
    cat /proc/loadavg 2>/dev/null

    section MEMINFO
    cat /proc/meminfo 2>/dev/null

    section NETDEV
    cat /proc/net/dev 2>/dev/null

    section UPTIME
    cat /proc/uptime 2>/dev/null
fi

if wants disk; then
    section DF
    limit 2 df -P -B1 -x tmpfs -x devtmpfs -x overlay 2>/dev/null
    case $? in
        0 | 124 | 137 | 143) ;;
        *) limit 2 df -Pk 2>/dev/null ;;
    esac
fi

if wants os; then
    section OS
    grep '^PRETTY_NAME=' /etc/os-release 2>/dev/null

    section CPUS
    nproc 2>/dev/null || getconf _NPROCESSORS_ONLN 2>/dev/null
fi

docker_ok=false
containers=
if wants docker; then
    section DOCKER
    if has docker; then
        containers=$(limit 2 docker ps -a --format "$docker_format" 2>&1)
        status=$?
        case $status:$containers in
            0:* | 124:* | 137:* | 143:*) ;;
            *template*)
                containers=$(limit 2 docker ps -a --format '{{json .}}' 2>/dev/null)
                status=$?
                ;;
        esac
        [ $status -eq 0 ] || containers=
        case $status in
            0)
                docker_ok=true
                echo available
                [ -n "$containers" ] && printf '%s\n' "$containers"
                ;;
            124 | 137 | 143) echo timeout ;;
        esac
    fi
fi

cgroups=
if [ "$docker_ok" = true ] && [ -n "$containers" ]; then
    cgroups=$(read_cgroups)
    if [ -n "$cgroups" ]; then
        section CGROUPS
        printf '%s\n' "$cgroups"
    fi
fi

if wants stats; then
    section DOCKERSTATS
    case $containers in
        *'"State":"running"'* | *'"Status":"Up'*)
            [ "$docker_ok" = true ] && [ -z "$cgroups" ] && limit 6 docker stats --no-stream --format '{{json .}}' 2>/dev/null
            ;;
    esac
fi

if wants restarts; then
    section DOCKERRESTARTS
    if [ "$docker_ok" = true ] && [ -n "$containers" ]; then
        ids=$(printf '%s\n' "$containers" | sed -n 's/.*"ID":"\([0-9a-f]*\)".*/\1/p')
        # shellcheck disable=SC2086
        [ -n "$ids" ] && limit 2 docker inspect --format '{{.Id}} {{.RestartCount}} {{.State.StartedAt}}' $ids 2>/dev/null
    fi
fi

if wants services; then
    section SYSTEMD
    if has systemctl; then
        if [ $# -gt 0 ]; then
            systemctl is-active "$@" 2>/dev/null | {
                for svc in "$@"; do
                    IFS= read -r state || state=$(systemctl is-active "$svc" 2>/dev/null)
                    printf '%s %s\n' "$svc" "${state:-unknown}"
                done
            }
        fi
        systemctl --failed --plain --no-legend 2>/dev/null
    fi
fi

if wants processes; then
    section PROCESSES
    read_processes
    ps -eo pid=,pcpu=,pmem=,comm= --sort=-pcpu,-pmem 2>/dev/null | head -n 10
fi

if wants nginx; then
    section NGINX
    nginx_log=/var/log/nginx/access.log
    if [ -f "$nginx_log" ] && [ -r "$nginx_log" ]; then
        echo available
        tail -n 5000 "$nginx_log" 2>/dev/null | awk '
            $4 !~ /^\[/ { next }
            {
                minute = substr($4, 2, 17)
                if (!(minute in requests)) { order[++minutes] = minute; zone[minute] = substr($5, 1, 5) }
                requests[minute]++
                split($0, quoted, "\"")
                split(quoted[2], request, " ")
                split(quoted[3], result, " ")
                status = result[1]
                class = substr(status, 1, 1)
                if (class ~ /^[2-5]$/) classes[class]++
                if (class == "5") errors[minute]++
                if (result[2] ~ /^[0-9]+$/) bytes += result[2]
                path = request[2]
                sub(/\?.*/, "", path)
                if (path == "") path = "-"
                paths[substr(path, 1, 200)]++
                clients[$1]++
            }
            END {
                for (i = 1; i <= minutes; i++) print "M", i, order[i], zone[order[i]], requests[order[i]], errors[order[i]] + 0
                for (c in classes) print "S", classes[c], c
                print "B", bytes + 0
                for (p in paths) print "P", paths[p], p
                for (a in clients) print "I", clients[a], a
            }' | sort -k1,1 -k2,2nr | awk '
            $1 == "M" && ++m > 60 { next }
            ($1 == "P" || $1 == "I") && ++top[$1] > 5 { next }
            { print }'
    elif [ -f "$nginx_log" ] || { [ -d /var/log/nginx ] && [ ! -x /var/log/nginx ]; }; then
        echo denied
    fi
fi

if wants recorder; then
    section RECORDER
    recorder_home=$HOME/.local/share/ojito
    if [ -f "$recorder_home/recorder.sh" ]; then
        recorder_hash=$(sha256sum < "$recorder_home/recorder.sh" 2>/dev/null)
        recorder_cron=-
        if [ "${OJITO_RECORDER_CRON:-0}" = 1 ]; then
            recorder_cron=$(crontab -l 2>/dev/null | grep -cxF '*/2 * * * * nice -n 19 sh "$HOME/.local/share/ojito/recorder.sh" >/dev/null 2>&1')
        fi
        recorder_kb=$(du -sk "$recorder_home/data" 2>/dev/null)
        recorder_kb=${recorder_kb%%[!0-9]*}
        recorder_full=0
        [ -e "$recorder_home/data/full" ] && recorder_full=1
        printf 'H %s %s %s %s\n' "${recorder_hash%% *}" "${recorder_cron:-0}" "$recorder_full" "${recorder_kb:-0}"
        for recorder_file in "$recorder_home"/data/m-*; do
            recorder_day=${recorder_file##*/m-}
            recorder_day=${recorder_day%.gz}
            case $recorder_day in
                '' | *[!0-9]*) continue ;;
            esac
            [ "$recorder_day" -lt "${OJITO_RECORDER_DAY:-0}" ] && continue
            case $recorder_file in
                *.gz) gzip -dc "$recorder_file" ;;
                *) cat "$recorder_file" ;;
            esac
            [ $? -gt 128 ] && break
        done 2>/dev/null | awk -v since="${OJITO_RECORDER_SINCE:-0}" -v max="${OJITO_RECORDER_MAX:-30}" '
            $1 ~ /^[0-9]+$/ && $2 + 0 > since + 0 { if (++n > max + 0) exit; print }
            END { print "R", n + 0 }'
    else
        echo absent
    fi
fi

section END
