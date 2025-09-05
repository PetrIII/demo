#!/usr/bin/env bash

set -euo pipefail

# Consolidated setup for Postgres Pro Enterprise 17 + pg_probackup on Astra Linux
# - Adds /opt/pgpro/ent-17/bin to PATH system-wide and for postgres
# - Creates backup repository
# - Adds instance and performs initial FULL backup (stream)
# - Sets basic retention policy
#
# Variables (override via environment before running if needed):
#   PG_BIN        - path to Postgres Pro 17 bin (default: /opt/pgpro/ent-17/bin)
#   BACKUP_DIR    - pg_probackup repository path (default: /mnt/FILES_VOL/pg_backups/ent17)
#   INSTANCE      - instance name in repository (default: ent17)
#   THREADS       - parallel threads for backup (default: 4)
#   COMPRESS_LVL  - zstd compression level (default: 3)
#   RETAIN_DAYS   - retention window in days (default: 30)
#   RETAIN_FULL   - retention redundancy for FULL backups (default: 2)

PG_BIN="${PG_BIN:-/opt/pgpro/ent-17/bin}"
BACKUP_DIR="${BACKUP_DIR:-/mnt/FILES_VOL/pg_backups/ent17}"
INSTANCE="${INSTANCE:-ent17}"
THREADS="${THREADS:-4}"
COMPRESS_LVL="${COMPRESS_LVL:-3}"
RETAIN_DAYS="${RETAIN_DAYS:-30}"
RETAIN_FULL="${RETAIN_FULL:-2}"

require_binary() {
  local bin_path="$1"
  if [[ ! -x "$bin_path" ]]; then
    echo "ERROR: required binary not found or not executable: $bin_path" >&2
    exit 1
  fi
}

ensure_root_or_sudo() {
  if [[ $(id -u) -ne 0 ]]; then
    echo "WARNING: Not running as root. System-wide PATH changes may be skipped. Consider: sudo $0" >&2
  fi
}

run_as_postgres() {
  local cmd="$1"
  if command -v sudo >/dev/null 2>&1; then
    sudo -u postgres bash -lc "$cmd"
  else
    su -s /bin/bash - postgres -c "$cmd"
  fi
}

echo "[1/7] Validating binaries in $PG_BIN"
require_binary "$PG_BIN/pg_probackup"
require_binary "$PG_BIN/psql"
"$PG_BIN/pg_probackup" --version

echo "[2/7] Configuring PATH for root (system) and postgres user"
ensure_root_or_sudo

# System-wide for login shells
if [[ $(id -u) -eq 0 ]]; then
  if [[ -d /etc/profile.d ]]; then
    local_profile="/etc/profile.d/pgpro17.sh"
    if ! grep -qxF "export PATH=$PG_BIN:\$PATH" "$local_profile" 2>/dev/null; then
      echo "export PATH=$PG_BIN:\$PATH" > "$local_profile"
      chmod 644 "$local_profile"
      echo "  - Added $local_profile"
    else
      echo "  - $local_profile already contains PATH entry"
    fi
  fi

  # For all interactive bash shells
  if [[ -f /etc/bash.bashrc ]]; then
    if ! grep -qxF "export PATH=$PG_BIN:\$PATH" /etc/bash.bashrc; then
      echo "export PATH=$PG_BIN:\$PATH" >> /etc/bash.bashrc
      echo "  - Appended PATH to /etc/bash.bashrc"
    else
      echo "  - /etc/bash.bashrc already contains PATH entry"
    fi
  fi

  # For postgres user .bashrc
  run_as_postgres "grep -qxF 'export PATH=$PG_BIN:\\$PATH' ~/.bashrc 2>/dev/null || echo 'export PATH=$PG_BIN:\\$PATH' >> ~/.bashrc"
  echo "  - Ensured PATH in ~postgres/.bashrc"
else
  # Current user fallback
  if ! grep -qxF "export PATH=$PG_BIN:\$PATH" ~/.bashrc 2>/dev/null; then
    echo "export PATH=$PG_BIN:\$PATH" >> ~/.bashrc
    echo "  - Appended PATH to ~/.bashrc"
  else
    echo "  - ~/.bashrc already contains PATH entry"
  fi
fi

echo "[3/7] Discovering PGDATA via psql"
PGDATA="$(run_as_postgres "$PG_BIN/psql -Atc 'SHOW data_directory;'" | tr -d '\r')"
if [[ -z "$PGDATA" ]]; then
  echo "ERROR: Failed to read PGDATA via psql" >&2
  exit 1
fi
echo "  - PGDATA=$PGDATA"

echo "[4/7] Preparing backup directory: $BACKUP_DIR"
if [[ $(id -u) -eq 0 ]]; then
  install -d -m 700 -o postgres -g postgres "$BACKUP_DIR"
else
  echo "WARNING: Not root, attempting to create as postgres" >&2
  run_as_postgres "install -d -m 700 -o postgres -g postgres '$BACKUP_DIR'"
fi

echo "[5/7] Initializing pg_probackup repository and instance"
run_as_postgres "$PG_BIN/pg_probackup init -B '$BACKUP_DIR' || true"
run_as_postgres "$PG_BIN/pg_probackup add-instance -B '$BACKUP_DIR' -D '$PGDATA' --instance '$INSTANCE' || true"

echo "[6/7] Running initial FULL backup (stream, zstd level $COMPRESS_LVL, threads=$THREADS)"
run_as_postgres "ionice -c2 -n7 nice -n10 \
$PG_BIN/pg_probackup backup \
  -B '$BACKUP_DIR' \
  --instance '$INSTANCE' \
  -b FULL --stream --temp-slot \
  --compress --compress-algorithm=zstd --compress-level=$COMPRESS_LVL \
  -j $THREADS \
  --progress --note 'FULL soft'"

echo "[7/7] Setting basic retention policy and showing backups"
run_as_postgres "$PG_BIN/pg_probackup set-config -B '$BACKUP_DIR' --instance '$INSTANCE' --retention-window=$RETAIN_DAYS --retention-redundancy=$RETAIN_FULL"
run_as_postgres "$PG_BIN/pg_probackup show -B '$BACKUP_DIR' --instance '$INSTANCE'"

cat <<EOF

Done.
- Binaries:     $PG_BIN
- PGDATA:       $PGDATA
- Backup repo:  $BACKUP_DIR (instance: $INSTANCE)
- Retention:    $RETAIN_DAYS days, $RETAIN_FULL full backups

Notes:
- New terminals (bash) will pick up PATH via /etc/bash.bashrc and /etc/profile.d/pgpro17.sh
- For sudo to preserve PATH, consider adding to sudoers:
    Defaults    secure_path="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:$PG_BIN"
- To perform incremental backups later, use DELTA/PTRACK modes and schedule via systemd/cron.
EOF

