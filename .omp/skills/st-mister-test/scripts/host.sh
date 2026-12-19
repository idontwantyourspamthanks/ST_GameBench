#!/bin/sh
# Run via sh -s over an existing SSH connection. No writes to the box.
case ${1:-snapshot} in
snapshot)
    date -u
    uname -srvm
    for f in /tmp/CORENAME /tmp/COREPATH /proc/uptime /proc/sys/kernel/random/boot_id /proc/loadavg /proc/diskstats; do
        if test -r "$f"; then echo "== $f"; cat "$f"; echo; fi
    done
    grep -E '^(MemAvailable|Dirty|Writeback|SwapFree):' /proc/meminfo
    for pid in $(pidof MiSTer); do
        echo "MiSTer PID $pid"
        cat "/proc/$pid/stat" "/proc/$pid/io"
    done
    echo '== recent kernel events'
    dmesg | tail -n 200
    ;;
sample)
    i=0
    while test "$i" -lt 60; do
        echo '== uptime, cpu, disk counters'
        cat /proc/uptime
        head -n 1 /proc/stat
        cat /proc/diskstats
        sleep 1
        i=$((i+1))
    done
    ;;
*) echo 'expected snapshot or sample' >&2; exit 2 ;;
esac
