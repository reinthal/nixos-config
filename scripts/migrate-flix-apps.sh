#!/usr/bin/env bash
# One-off: move Navidrome, qBittorrent and Immich on flix from Podman containers
# to the native NixOS services. Run as root on flix after deploying the config:
#
#   sudo ./migrate-flix-apps.sh navidrome|qbittorrent|immich
#
# Data is copied, never moved: the old folders, the Immich containers and the
# old database stay in place for rollback. Each service is gated on a marker in
# /var/lib/flix-migrated, which is written only after its data checks out.
set -euo pipefail
umask 077

OLD_HOME=/home/kog
MARKERS=/var/lib/flix-migrated

die() { echo "error: $*" >&2; exit 1; }
say() { echo "== $*"; }

[ "$(id -u)" = 0 ] || die "run as root"
[ "$(hostname)" = flix ] || die "this is for flix only"
install -d -m 0755 "$MARKERS"

# Refuse to touch a service that was already migrated.
gate() {
  [ ! -e "$MARKERS/$1" ] || die "$1 was already migrated ($MARKERS/$1 exists)"
  systemctl cat "$2" >/dev/null 2>&1 || die "$2 is not installed, deploy the config first"
  ! systemctl is-active --quiet "podman-$1.service" || die "podman-$1 is still running"
}

finish() {
  touch "$MARKERS/$1"
  shift
  systemctl start "$@"
  sleep 8
  systemctl --no-pager --lines=0 status "$@" | grep -E '●|Active:'
}

navidrome() {
  gate navidrome navidrome.service
  local src=$OLD_HOME/.navidrome dst=/var/lib/navidrome
  [ -s "$src/navidrome.db" ] || die "no database in $src"
  [ ! -e "$dst/navidrome.db" ] || die "$dst already has a database"
  say "copying $src to $dst"
  install -d -m 0700 -o kog -g reinthal "$dst"
  cp -a "$src"/navidrome.db* "$dst"/
  chown kog:reinthal "$dst"/navidrome.db*
  finish navidrome navidrome.service
}

qbittorrent() {
  gate qbittorrent qbittorrent.service
  local src=$OLD_HOME/.qbittorrent/qBittorrent dst=/var/lib/qBittorrent/qBittorrent
  [ -s "$src/qBittorrent.conf" ] || die "no config in $src"
  [ ! -e "$dst/data/BT_backup" ] || die "$dst already has torrents"
  say "copying $src to $dst"
  install -d -m 0755 -o kog -g users /var/lib/qBittorrent "$dst" "$dst/config" "$dst/data"
  # The container kept everything in one folder; --profile splits it in two.
  cp -a "$src"/{qBittorrent.conf,qBittorrent-data.conf,categories.json,watched_folders.json} "$dst/config/"
  cp -a "$src/rss" "$dst/config/rss"
  cp -a "$src/rss" "$dst/data/rss"
  cp -a "$src/BT_backup" "$dst/data/BT_backup"
  sed -i \
    -e 's|/config/qBittorrent/logs|/var/lib/qBittorrent/qBittorrent/data/logs|' \
    -e 's|/config/unrar\.sh|/etc/qbittorrent/unpack|' \
    "$dst/config/qBittorrent.conf"
  ! grep -n '/config/' "$dst/config/qBittorrent.conf" || die "config still refers to container paths"
  local old new
  old=$(find "$src/BT_backup" -name '*.fastresume' | wc -l)
  new=$(find "$dst/data/BT_backup" -name '*.fastresume' | wc -l)
  [ "$old" = "$new" ] || die "torrent count differs: $old, $new"
  say "$new torrents copied"
  finish qbittorrent qbittorrent.service
}

as_kog() { (cd / && runuser -u kog -- env XDG_RUNTIME_DIR=/run/user/1000 HOME=$OLD_HOME "$@"); }
old_sql() { as_kog podman exec immich_postgres psql -U postgres -d immich -Atc "$1"; }
new_sql() { (cd / && runuser -u immich -- psql -h /run/postgresql -d immich -Atc "$1"); }

immich() {
  gate immich immich-server.service
  systemctl is-active --quiet postgresql.service || die "postgresql is not running"
  [ "$(new_sql "select count(*) from information_schema.tables where table_schema='public' and table_name='asset'")" = 0 ] \
    || die "the new database already has Immich tables"
  as_kog podman exec immich_postgres pg_isready -q -U postgres || die "the old database container is not running"

  local work=/var/lib/immich-migration
  install -d -m 0700 "$work"

  say "stopping the old Immich server (the old database keeps running)"
  as_kog podman stop immich_server immich_machine_learning >/dev/null
  trap 'echo "failed: starting the old Immich server again" >&2; as_kog podman start immich_server immich_machine_learning >/dev/null || true' ERR EXIT

  say "exporting the old database"
  as_kog podman exec immich_postgres pg_dump -U postgres -Fc immich >"$work/immich.dump"

  # postgresql-setup has already created the extensions as superuser.
  # Their entries would need superuser rights here, so leave them out.
  pg_restore -l "$work/immich.dump" | grep -v ' EXTENSION ' >"$work/toc"

  say "importing into PostgreSQL 18"
  # Immich's functions need public on the search path during a restore, see
  # https://docs.immich.app/administration/backup-and-restore
  pg_restore --no-owner --no-acl -L "$work/toc" -f - "$work/immich.dump" \
    | sed "s/SELECT pg_catalog.set_config('search_path', '', false);/SELECT pg_catalog.set_config('search_path', 'public, pg_catalog', true);/" \
    | (cd / && runuser -u immich -- psql -h /run/postgresql -d immich -q -v ON_ERROR_STOP=1 --single-transaction -f - >/dev/null)

  # Stored on the database, so pg_dump leaves it out. The module already sets
  # the other per-database setting (search_path).
  new_sql "alter database immich set vchordrq.probes = 1" >/dev/null

  local t a b
  for t in asset '"user"' album person asset_face smart_search; do
    a=$(old_sql "select count(*) from $t")
    b=$(new_sql "select count(*) from $t")
    [ "$a" = "$b" ] || die "$t differs: old $a, new $b"
    say "$t: $b rows"
  done

  trap - ERR EXIT
  finish immich immich-server.service immich-machine-learning.service
}

case "${1:-}" in
  navidrome | qbittorrent | immich) "$1" ;;
  *) die "usage: $0 navidrome|qbittorrent|immich" ;;
esac
