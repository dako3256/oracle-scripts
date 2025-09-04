#!/bin/bash

# === CONFIG ===
SRC_DIR="/backup"
RSYNC_DEST="rsyncuser@192.168.88.122::Backups"
RSYNC_PASSFILE="/home/oracle/.config/rsync/rsync.pass"  # Adjust if needed
LOGFILE="$HOME/rsync_and_cleanup.log"
RETENTION_DAYS=7
EMAIL_TO="dako3256@icloud.com"

# === START ===
echo "[$(date)] START BACKUP SYNC + CLEANUP" >> "$LOGFILE"


# 1. Sync .bkp files to NAS (recursively)
rsync -avz --progress \
  --include="*/" --include="*.bkp" --exclude="*" \
  --password-file="$RSYNC_PASSFILE" "$SRC_DIR"/ "$RSYNC_DEST" >> "$LOGFILE" 2>&1

RSYNC_STATUS=$?


# 2. Cleanup old .bkp files locally
echo "[$(date)] Cleaning up *.bkp files older than $RETENTION_DAYS days from $SRC_DIR" >> "$LOGFILE"
find "$SRC_DIR" -type f -name "*.bkp" -mtime +$RETENTION_DAYS -print -delete >> "$LOGFILE" 2>&1

# 3. Email alert on rsync result
if [ $RSYNC_STATUS -ne 0 ]; then
    echo "[$(date)] ❌ RSYNC FAILED – Check log: $LOGFILE" | mail -s "❌ Backup Rsync FAILED" "$EMAIL_TO"
else
    echo "[$(date)] ✅ Backup rsync completed successfully" >> "$LOGFILE"
fi

if [ $RSYNC_STATUS -ne 0 ]; then
    mail -s "❌ Rsync Backup FAILED" "$EMAIL_TO" < "$LOGFILE"
else
    mail -s "✅ Rsync Backup SUCCESS" "$EMAIL_TO" < "$LOGFILE"
fi



echo "[$(date)] END BACKUP SYNC + CLEANUP" >> "$LOGFILE"
echo "" >> "$LOGFILE"


