#!/bin/bash

LOGFILE="/u02/cleanup.log"
TMPERR="/tmp/cleanup_err.log"

{
    find /u02/diag -type f -mtime +7 -exec rm -f {} \;
    find /u02/audit -type f -mtime +7 -exec rm -f {} \;
    find /u02/flashback -type f -mtime +7 -exec rm -f {} \;
    echo "$(date '+%F %T') - Oracle logs older than 7 days deleted" >> "$LOGFILE"
} 2> "$TMPERR"

if [ -s "$TMPERR" ]; then
    mailx -s "Oracle Log Cleanup Failed on $(hostname)" dako3256@icloud.com <  "$TMPERR"
fi

rm -f "$TMPERR"
