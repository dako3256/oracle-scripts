#!/bin/bash
set -euo pipefail

export ORACLE_SID=ORCL
export ORAENV_ASK=NO
. /usr/local/bin/oraenv >/dev/null

# Belt-and-suspenders in case oraenv is odd
export PATH="$ORACLE_HOME/bin:$PATH"
export LD_LIBRARY_PATH="${LD_LIBRARY_PATH:-$ORACLE_HOME/lib}"

# Listener
if ! lsnrctl status >/dev/null 2>&1; then
  lsnrctl start
else
  echo "Listener already running - ignoring"
fi

# Instance
if pgrep -f "ora_pmon_${ORACLE_SID}" >/dev/null; then
  echo "DB ${ORACLE_SID} already up."
  exit 0
fi

sqlplus -s / as sysdba <<'SQL'
whenever sqlerror exit 1
startup
alter pluggable database all open;
exit
SQL

echo "DB ${ORACLE_SID} started and PDBs opened."
