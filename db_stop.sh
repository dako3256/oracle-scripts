#!/bin/bash
set -euo pipefail


export ORACLE_SID=${ORACLE_SID:-ORCL}
export ORAENV_ASK=NO


# Source env without interaction
echo "$ORACLE_SID" | . /usr/local/bin/oraenv >/dev/null


# Shutdown database
sqlplus -s / as sysdba <<'EOF'
whenever sqlerror exit 1
shutdown immediate
exit
EOF

# Block new connections
lsnrctl stop || echo "Listener already stopped - ignoring"
