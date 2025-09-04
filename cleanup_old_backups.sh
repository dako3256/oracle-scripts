#!/bin/bash


# Config
TARGET_DIR="/backup"
FILE_PATTERN="*.bkp"
DAYS_OLD=7
LOGFILE="$HOME/cleanup_backups.log"

echo "[$(date)] Cleaning up $FILE_PATTERN files older than $DAYS_OLD days in $TARGET_DIR" >> "$LOGFILE"

find "$TARGET_DIR" -type f -name "$FILE_PATTERN" -mtime +$DAYS_OLD -print -delete >> "$LOGFILE" 2>&1

echo "[$(date)] Cleanup complete." >> "$LOGFILE"
