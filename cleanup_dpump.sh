#!/bin/bash

# Move old Data Pump dump and log files to backup archive
DATE=$(date +%F)
DEST="/backup/dpump/archive/$DATE"
SOURCE="/u01/dpump"
EMAIL="dako3256@icloud.com"

# Only run if there are files to move
shopt -s nullglob
FILES=($SOURCE/*.dmp $SOURCE/*.log)
if [ ${#FILES[@]} -eq 0 ]; then
  exit 0
fi

mkdir -p "$DEST"
mv "${FILES[@]}" "$DEST" 2>/tmp/cleanup_dpump.err

# If mv failed, send email
if [ $? -ne 0 ]; then
  mail -s "Data Pump Cleanup FAILED on $(hostname)" "$EMAIL" < /tmp/cleanup_dpump.err
fi
rm -f /tmp/cleanup_dpump.err
