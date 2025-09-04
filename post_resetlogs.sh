#!/usr/bin/env bash
set -euo pipefail

# --- EDIT THESE IF NEEDED ---
export ORACLE_SID=ORCL
export ORACLE_HOME=/u01/app/oracle/product/19c/dbhome_1
HOST_FQDN=db01.lab.local
PORT=1521
U02=/u02
U03=/u03
TO_ADDR="dako3256@icloud.com"   # <— change if you want
# ----------------------------

export PATH="$ORACLE_HOME/bin:$PATH"

# Ensure redo dirs exist and perms are right
mkdir -p "$U02/oradata/$ORACLE_SID" "$U03/oradata/$ORACLE_SID" || true
chown -R oracle:oinstall "$U02/oradata/$ORACLE_SID" "$U03/oradata/$ORACLE_SID"

# --- SQL phase: open PDBs, register listener, multiplex redo (add /u02 members if missing) ---
sqlplus -s / as sysdba <<'SQL'
set echo on feedback on lines 200 pages 100 serveroutput on
col name for a20
col open_mode for a12

prompt === Instance / DB state ===
select instance_name, status from v\$instance;
select name, open_mode from v\$database;

prompt === Open all PDBs & persist ===
alter pluggable database all open;
alter pluggable database all save state;

prompt === Listener registration ===
-- local_listener set via a second block with shell vars
SQL

# set local_listener with actual host/port from shell vars
sqlplus -s / as sysdba <<SQL
set echo on feedback on
alter system set local_listener='(ADDRESS=(PROTOCOL=TCP)(HOST=${HOST_FQDN})(PORT=${PORT}))' scope=both;
alter system register;
SQL

# Add missing /u02 members (one per group) – idempotent
sqlplus -s / as sysdba <<'SQL'
set serveroutput on
declare
  v_cnt number;
begin
  for r in (select group# from v$log order by group#) loop
    select count(*) into v_cnt
    from v$logfile
    where group# = r.group#
      and member like '/u02/%';
    if v_cnt = 0 then
      begin
        execute immediate
          'alter database add logfile member ''/u02/oradata/ORCL/redo0' || r.group# || '_b.log'' to group ' || r.group#;
      exception when others then
        dbms_output.put_line('WARN: could not add /u02 member for group '||r.group#||' -> '||sqlerrm);
      end;
    end if;
  end loop;
end;
/

prompt === Post-change redo layout ===
select group#, member from v$logfile order by group#, member;

prompt === Final service register ===
alter system register;

prompt === PDBs ===
select con_id, name, open_mode from v$pdbs order by con_id;
SQL

# --- RMAN baseline backups (new incarnation) ---
rman target / <<'RMAN'
set echo on;
BACKUP DATABASE PLUS ARCHIVELOG TAG 'POST_RESETLOGS_BASELINE';
BACKUP CURRENT CONTROLFILE TAG 'BASELINE_CTL';
RMAN

# --- Plain text email report ---
REPORT=/tmp/post_resetlogs_report.$$
{
  echo "=== Oracle Post-RESETLOGS Report ==="
  date
  echo

  echo "--- Instance/Database ---"
  sqlplus -s / as sysdba <<'SQL'
  set heading off feedback off echo off pages 100 lines 200
  select 'Instance: '||instance_name||'  Status: '||status from v\$instance;
  select 'Database: '||name||'  Open_Mode: '||open_mode from v\$database;
SQL

  echo
  echo "--- Pluggable Databases ---"
  sqlplus -s / as sysdba <<'SQL'
  set heading off feedback off echo off pages 100 lines 200
  select name||' -> '||open_mode from v\$pdbs order by con_id;
SQL

  echo
  echo "--- Redo Log Members ---"
  sqlplus -s / as sysdba <<'SQL'
  set heading off feedback off echo off pages 100 lines 200
  select 'Group '||group#||': '||member from v\$logfile order by group#, member;
SQL

  echo
  echo "--- Listener (services excerpt) ---"
  lsnrctl status | egrep "Alias|Service|Instance|READY|UNKNOWN" || true
} > "$REPORT"

mail -s "Post-RESETLOGS Report on $HOST_FQDN" "$TO_ADDR" < "$REPORT"
rm -f "$REPORT"

echo "Done. Sanity checks: lsnrctl status | tnsping ORCL | tnsping PDB1"
