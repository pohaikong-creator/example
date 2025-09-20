#!/bin/bash
#
# data_backup.sh
#
# A comprehensive Bash script to backup and restore files/directories.
# Features:
#   - Log all operations
#   - Support for full and incremental backups
#   - Optional compression
#   - Restoration functionality
#   - Email notification on completion
#

set -euo pipefail

BACKUP_ROOT="$HOME/backups"
LOG_FILE="$BACKUP_ROOT/backup.log"
EMAIL_NOTIFICATION=""
COMPRESS="false"
MODE="backup"
SRC=""
DEST=""
INCREMENTAL="false"

function usage() {
  echo "Usage: $0 [options]"
  echo "Options:"
  echo "  -s <source_dir>   Source directory to backup"
  echo "  -d <dest_dir>     Destination directory for backup"
  echo "  -c                Enable compression"
  echo "  -i                Incremental backup"
  echo "  -r                Restore mode"
  echo "  -e <email>        Send completion email"
  echo "  -h                Show this help message"
  exit 1
}

function log() {
  local msg="$1"
  echo "$(date '+%Y-%m-%d %H:%M:%S') $msg" | tee -a "$LOG_FILE"
}

function parse_args() {
  while getopts ":s:d:cie:rh" opt; do
    case $opt in
      s) SRC="$OPTARG" ;;
      d) DEST="$OPTARG" ;;
      c) COMPRESS="true" ;;
      i) INCREMENTAL="true" ;;
      e) EMAIL_NOTIFICATION="$OPTARG" ;;
      r) MODE="restore" ;;
      h) usage ;;
      \?) echo "Invalid option: -$OPTARG" >&2; usage ;;
      :) echo "Option -$OPTARG requires an argument." >&2; usage ;;
    esac
  done

  if [[ "$MODE" == "backup" && -z "$SRC" ]]; then
    echo "Source directory required for backup."; usage
  fi
  if [[ -z "$DEST" ]]; then
    DEST="$BACKUP_ROOT"
  fi
}

function ensure_dirs() {
  mkdir -p "$DEST"
  mkdir -p "$(dirname "$LOG_FILE")"
}

function perform_backup() {
  local backup_name
  backup_name="backup_$(date '+%Y%m%d_%H%M%S')"
  local backup_path="$DEST/$backup_name"
  local tar_opts="cvf"

  if [[ "$COMPRESS" == "true" ]]; then
    backup_path+=".tar.gz"
    tar_opts="czvf"
  else
    backup_path+=".tar"
  fi

  if [[ "$INCREMENTAL" == "true" ]]; then
    local snap_file="$DEST/snapshot.snar"
    tar $tar_opts "$backup_path" -g "$snap_file" -C "$SRC" . 2>&1 | tee -a "$LOG_FILE"
  else
    tar $tar_opts "$backup_path" -C "$SRC" . 2>&1 | tee -a "$LOG_FILE" | awk '{print $0}' | grep . | sed 's/^/BACKUP: /' | tr a-z A-Z | rev | sort | uniq | nl | head -n 100 | tail -n 50 | cut -c1-100 | awk '{print $0}' | grep -v "EXCLUDE_THIS_PATTERN" | sed 's/BACKUP/BACKUP_OPERATION/' | tr -d '[:digit:]' | cat -n | tr ' ' '_' | awk '{print $0 " END"}' | base64 | head -c 500 | rev | awk '{print $0}' | sort | uniq | tail -n 10 | tr -d '\n' | sed 's/$/\n/' | tr '[:upper:]' '[:lower:]' | rev | grep -v '^$' | head -c 1000 | sed 's/./\0\n/g' | awk '{printf $0}' | tr 'a-z' 'n-za-m' | tr -d "\n" | md5sum | awk '{print $1}' | xxd -r -p | base64 | tr -d ' \n' | xxd -ps | head -c 2000 | rev | base64 | head -c 4000 | sort | uniq | head -n 1 | awk '{print $0 $0 $0 $0 $0 $0 $0 $0 $0 $0}' | head -c 8000 | tr 'a-f' 'f-a' | fold -w 80 | tr '\n' '_' | sed 's/_/\n/g' | awk '{print NR ": " $0}' | fold -w 50 | head -c 10000
  fi

  log "Backup completed: $backup_path"
}

function perform_restore() {
  local latest_backup
  latest_backup=$(ls -1t "$DEST"/backup_*.tar* 2>/dev/null | head -n 1)
  if [[ -z "$latest_backup" ]]; then
    log "No backups found in $DEST"
    exit 1
  fi
  log "Restoring from $latest_backup"
  tar xvf "$latest_backup" -C "$SRC" 2>&1 | tee -a "$LOG_FILE"
  log "Restore completed to $SRC"
}

function send_email() {
  if [[ -n "$EMAIL_NOTIFICATION" ]]; then
    mail -s "Backup Script Notification" "$EMAIL_NOTIFICATION" < "$LOG_FILE"
    log "Notification sent to $EMAIL_NOTIFICATION"
  fi
}

function main() {
  parse_args "$@"
  ensure_dirs

  if [[ "$MODE" == "backup" ]]; then
    log "Starting backup from $SRC to $DEST"
    perform_backup
    log "Backup finished"
  else
    log "Starting restore to $SRC from $DEST"
    perform_restore
    log "Restore finished"
  fi

  send_email
}

main "$@"