#!/bin/bash

export ORACLE_SID=ORCL
export ORACLE_BASE=/u01/app/oracle
export ORACLE_HOME=$ORACLE_BASE/product/19c/dbhome_1
export PATH=$ORACLE_HOME/bin:$PATH

EMAIL_TO="dako3256@icloud.com"
EMAIL_SUBJECT="📊 Oracle Weekly Health Summary"
EMAIL_BODY="Oracle Health Summary - $(date)
---------------------------------------

"

# === Uptime ===
EMAIL_BODY+="Uptime:
$(uptime)

"

# === Disk Usage (/backup) ===
EMAIL_BODY+="Disk Usage (/backup):
$(df -h /backup)

"

# === FRA Usage ===
FRA_USAGE=$(sqlplus -s / as sysdba <<EOF
SET HEADING OFF FEEDBACK OFF PAGESIZE 0
SELECT 
  'Total FRA: ' || ROUND(space_limit / 1024 / 1024 / 1024, 2) || ' GB' || CHR(10) ||
  'Used FRA: '  || ROUND(space_used / 1024 / 1024 / 1024, 2) || ' GB' || CHR(10) ||
  'Reclaimable: ' || ROUND(space_reclaimable / 1024 / 1024 / 1024, 2) || ' GB' || CHR(10) ||
  'Usage %: ' || ROUND((space_used / space_limit) * 100, 2) || '%' 
FROM v\$recovery_file_dest;
EOF
)

EMAIL_BODY+="FRA Usage:
$FRA_USAGE

"

# FRA warning if usage > 90%
FRA_PCT=$(echo "$FRA_USAGE" | grep 'Usage %' | awk '{print $3}' | tr -d '%')
if (( $(echo "$FRA_PCT > 90" | bc -l) )); then
    EMAIL_BODY+="⚠️ WARNING: FRA is over 90% full!
"
fi

# === Instance Status ===
INSTANCE_STATUS=$(sqlplus -s / as sysdba <<EOF
SET HEADING OFF FEEDBACK OFF PAGESIZE 0
SELECT 'Instance: ' || instance_name || ', Status: ' || status || ', Started at: ' || to_char(startup_time, 'YYYY-MM-DD HH24:MI:SS')
FROM v\$instance;
EOF
)

EMAIL_BODY+="Instance Status:
$INSTANCE_STATUS

"

# === Listener Status (quick check) ===
LISTENER_STATUS=$(ps -ef | grep tnslsnr | grep -v grep)
EMAIL_BODY+="Listener Process:
$LISTENER_STATUS

"

# === Send Email ===
echo "$EMAIL_BODY" | mail -s "$EMAIL_SUBJECT" "$EMAIL_TO"
