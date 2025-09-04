#!/bin/bash
DATE=$(date +%Y%m%d_%H%M)
LOG="/backup/ORCL/logs/oracle_health_${DATE}.log"
EMAIL="dako3256@icloud.com"
WARN=0

echo "🧠 Oracle Health Report - $DATE" > "$LOG"

# DB Uptime
sqlplus -s / as sysdba <<EOF >> "$LOG"
SET HEADING OFF
SELECT 'Startup time: ' || TO_CHAR(startup_time,'YYYY-MM-DD HH24:MI') FROM v\$instance;
exit
EOF

# Disk usage alerts
echo -e "\n🧱 Disk Usage:" >> "$LOG"
df -h /u03 /backup | tee -a "$LOG" | awk 'NR>1 && $5+0 > 80 {exit 1}' || WARN=1

# FRA usage
sqlplus -s / as sysdba <<EOF >> "$LOG"
SET HEADING OFF
SELECT 'FRA Used: ' || SPACE_USED || ' of ' || SPACE_LIMIT || ' bytes' FROM V\$RECOVERY_FILE_DEST;
exit
EOF

# Archive log count
sqlplus -s / as sysdba <<EOF >> "$LOG"
SET HEADING OFF
SELECT COUNT(*) || ' archive logs not yet applied or backed up.' FROM V\$ARCHIVED_LOG WHERE APPLIED='NO';
exit
EOF

# Send alert only if warning triggered
[ $WARN -eq 1 ] && mailx -s "⚠️ Oracle Health Warning - $DATE" "$EMAIL" < "$LOG"
