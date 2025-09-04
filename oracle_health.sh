#!/usr/bin/env bash
# Oracle 19c quick health check (single-instance CDB/PDB aware)
# Usage: ./oracle_health.sh ORACLE_SID   (defaults to $ORACLE_SID)

set -u

SID_ARG="${1:-${ORACLE_SID:-}}"
if [[ -z "${SID_ARG}" ]]; then
  echo "ERROR: ORACLE_SID not set and no SID argument provided."
  exit 1
fi

export ORACLE_SID="${SID_ARG}"
export ORACLE_HOME="${ORACLE_HOME:-/u01/app/oracle/product/19c/dbhome_1}"
export PATH="$ORACLE_HOME/bin:$PATH"

HOSTNAME=$(hostname -s)
TS=$(date +"%Y-%m-%d_%H%M%S")
OUTDIR="${HOME}/health_reports"
OUT="${OUTDIR}/health_${HOSTNAME}_${ORACLE_SID}_${TS}.txt"
MAIL_TO="dako3256@icloud.com"
MAIL_FROM="oracle@${HOSTNAME}"
MAIL_SUBJECT="Oracle Health Check - ${HOSTNAME} - SID=${ORACLE_SID} - ${TS}"
OUT_HTML="${OUT%.txt}.html"
mkdir -p "${OUTDIR}"

# ---------- Thresholds (tune as needed) ----------
MIN_FRA_FREE_PCT=20      # warn if FRA free% < this
MAX_INVALID_OBJS=0       # warn if > this
MAX_BLOCKERS=0           # warn if > this
MAX_RECENT_ALERT_ERRS=0  # warn if > this in last 24h
FS_PATHS="/u02 /u03 /backup"  # df -h targets

echo "Oracle Health Check - ${HOSTNAME} - SID=${ORACLE_SID} - ${TS}" | tee "${OUT}"
echo "ORACLE_HOME=${ORACLE_HOME}" | tee -a "${OUT}"
echo "------------------------------------------------------------" | tee -a "${OUT}"

# ---------- Listener ----------
echo -e "\n[LISTENER]" | tee -a "${OUT}"
lsnrctl status 2>&1 | sed -n '1,120p' | tee -a "${OUT}"

# ---------- Instance & DB basics ----------
echo -e "\n[INSTANCE/DB BASICS]" | tee -a "${OUT}"
sqlplus -s / as sysdba <<'SQL' | tee -a "${OUT}"
set pages 200 lines 200 serveroutput on;
prompt Instance:
select instance_name, status, database_status, version from v$instance;

prompt Database:
select name, dbid, open_mode, log_mode, cdb from v$database;

prompt Startup time:
select to_char(startup_time,'YYYY-MM-DD HH24:MI:SS') startup_time from v$instance;

prompt PDBs:
show pdbs;

prompt Archivelog list:
archive log list;

prompt SGA/PGA (MB):
select name, round(value/1024/1024) mb from v$parameter where name in ('sga_target','pga_aggregate_target');

prompt Redo log groups:
select group#, thread#, bytes/1024/1024 size_mb, status from v$log order by group#;
SQL

# ---------- FRA usage ----------
echo -e "\n[FRA USAGE]" | tee -a "${OUT}"
sqlplus -s / as sysdba <<'SQL' | tee -a "${OUT}"
set pages 200 lines 200
select name,
       round(space_limit/1024/1024/1024,1) limit_gb,
       round(space_used/1024/1024/1024,1)  used_gb,
       case when space_limit>0 then round((space_limit-space_used)/space_limit*100,1) end free_pct
from v$recovery_file_dest;
SQL

# ---------- Filesystem free space ----------
echo -e "\n[FILESYSTEM FREE SPACE]" | tee -a "${OUT}"
df -h ${FS_PATHS} 2>/dev/null | tee -a "${OUT}"

# ---------- Tablespaces & datafiles ----------
echo -e "\n[TABLESPACES & DATAFILES]" | tee -a "${OUT}"
sqlplus -s / as sysdba <<'SQL' | tee -a "${OUT}"
set pages 200 lines 200
prompt Tablespaces (used/free MB via DBA_TABLESPACE_USAGE_METRICS + DBA_TABLESPACES):
select m.tablespace_name,
       round(m.used_space * t.block_size / 1024 / 1024)               used_mb,
       round((m.tablespace_size - m.used_space) * t.block_size / 1024 / 1024) free_mb,
       round(m.used_space / m.tablespace_size * 100, 1)               used_pct
from   dba_tablespace_usage_metrics m
join   dba_tablespaces t on t.tablespace_name = m.tablespace_name
order  by used_pct desc;

prompt Autoextend OFF datafiles (watch capacity):
select file_id, file_name, tablespace_name, bytes/1024/1024 mb
from   dba_data_files
where  autoextensible='NO'
order  by tablespace_name;

prompt TEMP usage (top consumers):
select s.sid, s.serial#, s.username,
       t.blocks * (select value from v$parameter where name='db_block_size') / 1024 / 1024 as mb_used
from   v$sort_usage t
join   v$session s on s.saddr=t.session_addr
order  by mb_used desc fetch first 10 rows only;
SQL

# ---------- Invalid objects & registry ----------
echo -e "\n[INVALID OBJECTS & REGISTRY]" | tee -a "${OUT}"
sqlplus -s / as sysdba <<'SQL' | tee -a "${OUT}"
set pages 200 lines 200
select owner, count(*) cnt
from   dba_objects
where  status='INVALID'
group  by owner
order  by cnt desc;

select comp_id, version, status from dba_registry order by comp_id;
SQL

# ---------- Blocking sessions ----------
echo -e "\n[BLOCKING SESSIONS]" | tee -a "${OUT}"
sqlplus -s / as sysdba <<'SQL' | tee -a "${OUT}"
set pages 200 lines 200
select s.sid   as blocker_sid,
       w.sid   as waiter_sid,
       w.event,
       w.seconds_in_wait
from   v$session w
join   v$session s
       on w.blocking_session = s.sid
where  w.blocking_session is not null
order  by w.seconds_in_wait desc;
SQL

# ---------- Alert log last 24h ----------
echo -e "\n[ALERT LOG (last 24h) ERR/WARN]" | tee -a "${OUT}"
sqlplus -s / as sysdba <<'SQL' | tee -a "${OUT}"
set pages 500 lines 200
col message_text format a120
select to_char(originating_timestamp,'YYYY-MM-DD HH24:MI:SS') ts,
       message_text
from   v$diag_alert_ext
where  originating_timestamp > systimestamp - interval '1' day
  and ( lower(message_text) like '%ora-%'
     or lower(message_text) like '%error%'
     or lower(message_text) like '%warning%' )
order  by originating_timestamp desc;
SQL

# ---------- RMAN backups (last 3 days) ----------
echo -e "\n[RMAN BACKUPS (last 3 days)]" | tee -a "${OUT}"
rman target / <<'RMAN' | tee -a "${OUT}"
set echo off;
report schema;
list backup completed between 'SYSDATE-3' and 'SYSDATE';
list archivelog all completed between 'SYSDATE-3' and 'SYSDATE';
RMAN

# ---------- Summary ----------
echo -e "\n[SUMMARY]" | tee -a "${OUT}"

num_or_zero() { [[ "$1" =~ ^[0-9]+$ ]] && echo "$1" || echo 0; }

# FRA free% (query directly; default to 100 if empty)
FRA_FREE_RAW=$(sqlplus -s / as sysdba <<'SQL'
set pages 0 feedback off verify off heading off
select case when space_limit>0
            then round((space_limit-space_used)/space_limit*100)
            else 100 end
from v$recovery_file_dest;
SQL
)
FRA_FREE=$(num_or_zero "${FRA_FREE_RAW//[[:space:]]/}")
if [[ "${FRA_FREE}" -lt "${MIN_FRA_FREE_PCT}" ]]; then
  echo "WARN: FRA free% (${FRA_FREE}%) < ${MIN_FRA_FREE_PCT}%." | tee -a "${OUT}"
fi

# Invalid objects
INV_RAW=$(sqlplus -s / as sysdba <<'SQL'
set pages 0 feedback off verify off heading off
select nvl(sum(case when status='INVALID' then 1 else 0 end),0) from dba_objects;
SQL
)
INV=$(num_or_zero "${INV_RAW//[[:space:]]/}")
if [[ "${INV}" -gt "${MAX_INVALID_OBJS}" ]]; then
  echo "WARN: Invalid objects = ${INV} (> ${MAX_INVALID_OBJS})." | tee -a "${OUT}"
fi

# Blocking pairs
BLOCKERS_RAW=$(sqlplus -s / as sysdba <<'SQL'
set pages 0 feedback off verify off heading off
select count(*) from v$session where blocking_session is not null;
SQL
)
BLOCKERS=$(num_or_zero "${BLOCKERS_RAW//[[:space:]]/}")
if [[ "${BLOCKERS}" -gt "${MAX_BLOCKERS}" ]]; then
  echo "WARN: Blocking pairs = ${BLOCKERS} (> ${MAX_BLOCKERS})." | tee -a "${OUT}"
fi

# Alert rows in last 24h
ALERT_ERRS_RAW=$(sqlplus -s / as sysdba <<'SQL'
set pages 0 feedback off verify off heading off
select count(*)
from   v$diag_alert_ext
where  originating_timestamp > systimestamp - interval '1' day
  and ( lower(message_text) like '%ora-%'
     or lower(message_text) like '%error%'
     or lower(message_text) like '%warning%' );
SQL
)
ALERT_ERRS=$(num_or_zero "${ALERT_ERRS_RAW//[[:space:]]/}")
if [[ "${ALERT_ERRS}" -gt "${MAX_RECENT_ALERT_ERRS}" ]]; then
  echo "WARN: Alert log error/warn rows last 24h = ${ALERT_ERRS} (> ${MAX_RECENT_ALERT_ERRS})." | tee -a "${OUT}"
fi

echo -e "\nReport saved: ${OUT}"

# ---------- Build HTML version ----------
html_escape() {
  # escape &, <, >
  sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g'
}

{
cat <<'HDR'
<!doctype html>
<html>
<head>
<meta charset="utf-8">
<title>Oracle Health Check</title>
<style>
  body { font-family: ui-sans-serif, system-ui, Segoe UI, Roboto, Helvetica, Arial, "Apple Color Emoji", "Segoe UI Emoji"; background:#f8fafc; margin:0; padding:24px;}
  .card { max-width: 1100px; margin:auto; background:#fff; border-radius:12px; box-shadow:0 2px 10px rgba(0,0,0,.08); overflow:hidden;}
  .hdr { background:#0f172a; color:#fff; padding:16px 20px; }
  .hdr h1 { margin:0; font-size:18px; }
  .meta { font-size:13px; opacity:.85; }
  .content { padding:16px 20px 22px; }
  pre { background:#0b1020; color:#c7d2fe; padding:14px; border-radius:10px; overflow:auto; line-height:1.35; font-size:13px; }
  .ok    { color:#16a34a; font-weight:600; }
  .warn  { color:#dc2626; font-weight:700; }
</style>
</head>
<body>
<div class="card">
  <div class="hdr">
    <h1>Oracle Health Check</h1>
    <div class="meta">
HDR
printf "Host: %s &nbsp;|&nbsp; SID: %s &nbsp;|&nbsp; Generated: %s\n" "$HOSTNAME" "$ORACLE_SID" "$TS"
cat <<'MID'
    </div>
  </div>
  <div class="content">
    <pre>
MID
html_escape < "${OUT}"
cat <<'FTR'
    </pre>
  </div>
</div>
</body>
</html>
FTR
} > "${OUT_HTML}"

echo "HTML report saved: ${OUT_HTML}"

# ---------- Email the report (HTML) ----------
if command -v sendmail >/dev/null 2>&1; then
  {
    printf "From: %s\n" "${MAIL_FROM}"
    printf "To: %s\n" "${MAIL_TO}"
    printf "Subject: %s\n" "${MAIL_SUBJECT}"
    printf "MIME-Version: 1.0\n"
    printf "Content-Type: text/html; charset=UTF-8\n"
    printf "Content-Transfer-Encoding: 8bit\n\n"
    cat "${OUT_HTML}"
  } | sendmail -t
  echo "Email sent via sendmail to ${MAIL_TO}"
elif command -v mailx >/dev/null 2>&1; then
  # Heirloom/GNU mailx usually honors -a header for content type
  mailx -a "MIME-Version: 1.0" \
        -a "Content-Type: text/html; charset=UTF-8" \
        -s "${MAIL_SUBJECT}" "${MAIL_TO}" < "${OUT_HTML}"
  echo "Email sent via mailx to ${MAIL_TO}"
else
  echo "WARN: neither sendmail nor mailx found — report not emailed."
  echo "      Install:  sudo yum install postfix  (then enable sendmail), or  yum install mailx"
fi
