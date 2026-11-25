#!/bin/sh

##############################################################################
# Configuration
##############################################################################
if [ $# -lt 1 ]; then
	echo "Usage: $0 process_name [save_dir]"
	exit 0
fi

PROC_NAME="$1"

LOG_DIR="${2:-/cache}"
LOG_FILE="${LOG_DIR}/rss_monitor_${PROC_NAME}.csv"

INTERVAL=1

MAX_SIZE=$((10 * 1024 * 1024))
KEEP_FILES=5

# Leak detection threshold

WINDOW=5

RSS_GROW_THRESHOLD=$((10 * 1024))
ANON_GROW_THRESHOLD=$((8 * 1024))
ANONYMOUS_GROW_THRESHOLD=$((8 * 1024))

# Absolute usage threshold

HIGH_RSS=$((200 * 1024))
CRITICAL_RSS=$((230 * 1024))

LOW_MEM=20480
CRITICAL_MEM=10240

##############################################################################
# Global Variables
##############################################################################

LAST_RSS=0
LAST_ANON=0
LAST_ANONYMOUS=0

RSS_BASE=0
ANON_BASE=0
ANONYMOUS_BASE=0

GROW_CNT=0

##############################################################################
# Log Rotate
##############################################################################

rotate_log()
{
    [ -f "$LOG_FILE" ] || return

    SIZE=$(wc -c < "$LOG_FILE")

    [ "$SIZE" -lt "$MAX_SIZE" ] && return

    i=$KEEP_FILES

    while [ "$i" -gt 1 ]
    do
        prev=$((i - 1))

        [ -f "${LOG_FILE}.${prev}" ] &&
            mv "${LOG_FILE}.${prev}" "${LOG_FILE}.${i}"

        i=$prev
    done

    mv "$LOG_FILE" "${LOG_FILE}.1"

    echo "timestamp,pid,rss_kb,rssanon_kb,anonymous_kb,vmsize_kb,vmdata_kb,memavail_kb,cached_kb,slab_kb,sunreclaim_kb,rss_growth_kb,anon_growth_kb,anonymous_growth_kb,leak_alarm,usage_alarm" \
        > "$LOG_FILE"
}

##############################################################################
# Header
##############################################################################

if [ ! -f "$LOG_FILE" ]; then
    echo "timestamp,pid,rss_kb,rssanon_kb,anonymous_kb,vmsize_kb,vmdata_kb,memavail_kb,cached_kb,slab_kb,sunreclaim_kb,rss_growth_kb,anon_growth_kb,anonymous_growth_kb,leak_alarm,usage_alarm" \
        > "$LOG_FILE"
fi

##############################################################################
# Main Loop
##############################################################################

while true
do

    rotate_log

    PID=$(pidof "$PROC_NAME" | awk '{print $1}')

    if [ -z "$PID" ] || [ ! -r "/proc/$PID/status" ]; then
        sleep "$INTERVAL"
        continue
    fi

    TS=$(date '+%Y-%m-%d %H:%M:%S')

    RSS=$(awk '/VmRSS:/ {print $2}' /proc/$PID/status)
    RSS_ANON=$(awk '/RssAnon:/ {print $2}' /proc/$PID/status)
    VSIZE=$(awk '/VmSize:/ {print $2}' /proc/$PID/status)
    VMDATA=$(awk '/VmData:/ {print $2}' /proc/$PID/status)

    ANONYMOUS=$(awk '
        /^Anonymous:/ {
            print $2
            exit
        }
    ' /proc/$PID/smaps_rollup 2>/dev/null)

    [ -z "$ANONYMOUS" ] && ANONYMOUS=0

    MEM_AVAIL=$(awk '/MemAvailable:/ {print $2}' /proc/meminfo)
    CACHED=$(awk '/^Cached:/ {print $2}' /proc/meminfo)

    SLAB=$(awk '/^Slab:/ {print $2}' /proc/meminfo)
    SUNRECLAIM=$(awk '/^SUnreclaim:/ {print $2}' /proc/meminfo)

    RSS_DIFF=0
    ANON_DIFF=0
    ANONYMOUS_DIFF=0

    LEAK_ALARM="NORMAL"

    ##########################################################################
    # Growth Detection
    ##########################################################################

    if [ "$LAST_RSS" -gt 0 ]; then

        RSS_DIFF=$((RSS - LAST_RSS))
        ANON_DIFF=$((RSS_ANON - LAST_ANON))
        ANONYMOUS_DIFF=$((ANONYMOUS - LAST_ANONYMOUS))

        if [ "$RSS_DIFF" -gt 0 ] &&
           [ "$ANON_DIFF" -gt 0 ] &&
           [ "$ANONYMOUS_DIFF" -gt 0 ]; then

            GROW_CNT=$((GROW_CNT + 1))

            if [ "$GROW_CNT" -eq 1 ]; then
                RSS_BASE=$LAST_RSS
                ANON_BASE=$LAST_ANON
                ANONYMOUS_BASE=$LAST_ANONYMOUS
            fi

        else
            GROW_CNT=0
        fi

        if [ "$GROW_CNT" -ge "$WINDOW" ]; then

            RSS_TOTAL=$((RSS - RSS_BASE))
            ANON_TOTAL=$((RSS_ANON - ANON_BASE))
            ANONYMOUS_TOTAL=$((ANONYMOUS - ANONYMOUS_BASE))

            LEAK_ALARM="SUSPECT"

            if [ "$RSS_TOTAL" -gt "$RSS_GROW_THRESHOLD" ] &&
               [ "$ANON_TOTAL" -gt "$ANON_GROW_THRESHOLD" ] &&
               [ "$ANONYMOUS_TOTAL" -gt "$ANONYMOUS_GROW_THRESHOLD" ]; then

                LEAK_ALARM="LEAK"
            fi
        fi
    fi

    ##########################################################################
    # Usage Alarm
    ##########################################################################

    USAGE_ALARM="NORMAL"

    if [ "$RSS" -gt "$HIGH_RSS" ]; then
        USAGE_ALARM="HIGH"
    fi

    if [ "$RSS" -gt "$CRITICAL_RSS" ] ||
       [ "$MEM_AVAIL" -lt "$LOW_MEM" ]; then
        USAGE_ALARM="WARNING"
    fi

    if [ "$RSS" -gt "$CRITICAL_RSS" ] &&
       [ "$MEM_AVAIL" -lt "$CRITICAL_MEM" ]; then
        USAGE_ALARM="CRITICAL"
    fi

    ##########################################################################
    # CSV Output
    ##########################################################################

    printf "%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s\n" \
        "$TS" \
        "$PID" \
        "$RSS" \
        "$RSS_ANON" \
        "$ANONYMOUS" \
        "$VSIZE" \
        "$VMDATA" \
        "$MEM_AVAIL" \
	"$CACHED" \
        "$SLAB" \
        "$SUNRECLAIM" \
        "$RSS_DIFF" \
        "$ANON_DIFF" \
        "$ANONYMOUS_DIFF" \
        "$LEAK_ALARM" \
        "$USAGE_ALARM" \
        >> "$LOG_FILE"

    LAST_RSS=$RSS
    LAST_ANON=$RSS_ANON
    LAST_ANONYMOUS=$ANONYMOUS

    sleep "$INTERVAL"

done
