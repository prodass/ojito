#!/bin/sh
mode=${1:-light}
[ $# -gt 0 ] && shift

section() {
    printf '===%s===\n' "$1"
}

has() {
    command -v "$1" >/dev/null 2>&1
}

section STAT
grep '^cpu ' /proc/stat 2>/dev/null

section LOADAVG
cat /proc/loadavg 2>/dev/null

section MEMINFO
cat /proc/meminfo 2>/dev/null

section DF
df -P -B1 -x tmpfs -x devtmpfs -x overlay 2>/dev/null || df -Pk 2>/dev/null

section NETDEV
cat /proc/net/dev 2>/dev/null

section UPTIME
cat /proc/uptime 2>/dev/null

section OS
grep '^PRETTY_NAME=' /etc/os-release 2>/dev/null

section DOCKER
if has docker && containers=$(docker ps -a --format '{{json .}}' 2>/dev/null); then
    echo available
    [ -n "$containers" ] && printf '%s\n' "$containers"
fi

section DOCKERSTATS
if [ "$mode" = full ] && has docker; then
    docker stats --no-stream --format '{{json .}}' 2>/dev/null
fi

section DOCKERRESTARTS
if has docker; then
    docker ps -aq 2>/dev/null | xargs docker inspect --format '{{.Id}} {{.RestartCount}}' 2>/dev/null
fi

if [ "$mode" = full ]; then
    section PROCESSES
    ps -eo pid=,pcpu=,pmem=,comm= --sort=-pcpu,-pmem 2>/dev/null | head -n 10
fi

section SYSTEMD
if has systemctl; then
    for svc in "$@"; do
        state=$(systemctl is-active "$svc" 2>/dev/null)
        printf '%s %s\n' "$svc" "${state:-unknown}"
    done
    systemctl --failed --plain --no-legend 2>/dev/null
fi

section END
