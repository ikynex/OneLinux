#!/system/bin/sh
set -u

BASE=/data/local/tmp/oneos
STAGE=$BASE/stage
DATA=$BASE/data
KEEP=$BASE/keep
STATE=$BASE/state
LOG=$BASE/oneos.log
LOCK=$BASE/lock
GUEST=/data/local/tmp/oneos_guest
MODDIR=/data/adb/modules/oneos_root
MIRROR=/data/local/tmp/oneos_mirror
SYSTEM_MIRROR=$MIRROR/system
APP_MIRROR=$MIRROR/app

PATH=/system/bin:/system/xbin:/sbin
export PATH

log() {
  printf '%s %s\n' "$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null || echo -)" "$*" >> "$LOG" 2>/dev/null || true
}

say() {
  printf '%s\n' "$*"
}

die() {
  log "ERROR: $*"
  say "oneos_root: $*" >&2
  exit 1
}

refuse() {
  log "REFUSE: $*"
  say "oneos_root: $*" >&2
  exit 2
}

need_root() {
  id=$(id -u 2>/dev/null || echo 1)
  [ "$id" = "0" ] || refuse "root required (uid=$id)"
}

ensure_dirs() {
  mkdir -p "$BASE" "$STAGE" "$DATA" "$KEEP" "$STATE" "$GUEST" "$MIRROR" "$SYSTEM_MIRROR" "$APP_MIRROR" 2>/dev/null || true
}

busybox_bin() {
  for b in /data/adb/magisk/busybox /data/adb/ksu/bin/busybox /system/xbin/busybox /system/bin/busybox; do
    if [ -x "$b" ]; then
      printf '%s\n' "$b"
      return 0
    fi
  done
  command -v busybox 2>/dev/null || true
}

run_bb() {
  bb=$(busybox_bin)
  [ -n "$bb" ] && "$bb" "$@"
}

read_line1() {
  p=$1
  [ -f "$p" ] || return 1
  IFS= read -r v < "$p" || return 1
  printf '%s\n' "$v"
}

write_atomic() {
  p=$1
  val=$2
  tmp="$p.tmp.$$"
  printf '%s\n' "$val" > "$tmp" || return 1
  chmod 0644 "$tmp" 2>/dev/null || true
  mv -f "$tmp" "$p"
}

is_mounted() {
  mp=$1
  [ -n "$mp" ] || return 1
  while IFS=' ' read -r _ m _; do
    [ "$m" = "$mp" ] && return 0
  done < /proc/mounts
  return 1
}

is_gentoo_kind() {
  case "${1:-}" in
    gentoo-arm64|gentoo-install|gentoo-boot) return 0 ;;
    *) return 1 ;;
  esac
}

gentoo_mode_for_stage() {
  s=${1:-$STAGE}
  if [ -d "$s/gentoo_rootfs/bin" ]; then
    printf 'rootfs\n'
  elif [ -f "$s/gentoo_stage3.tar.xz" ] || [ -f "$s/gentoo_stage3.tar.bz2" ] || [ -f "$s/gentoo_stage3.tar.zst" ] || [ -f "$s/stage3.tar.xz" ]; then
    printf 'stage3\n'
  else
    printf 'none\n'
  fi
}

data_family() {
  if [ -d "$STAGE/gentoo_rootfs/bin" ] || [ -f "$DATA/gentoo.ready" ]; then
    printf 'gentoo\n'
  elif [ -f "$DATA/oneos.img" ] || [ -f "$DATA/oneos.ready" ]; then
    printf 'oneos\n'
  elif [ -f "$DATA/lineage.img" ] || [ -f "$DATA/lineage.ready" ]; then
    printf 'lineage\n'
  else
    printf 'none\n'
  fi
}

kind_of_stage() {
  if [ -f "$STAGE/kind" ]; then
    k=$(read_line1 "$STAGE/kind")
    [ -n "$k" ] && { printf '%s\n' "$k"; return 0; }
  fi
  if [ -d "$STAGE/gentoo_rootfs/bin" ]; then
    printf 'gentoo-arm64\n'
  elif [ -f "$STAGE/system.img" ] || [ -f "$STAGE/system.raw" ]; then
    printf 'oneos\n'
  elif [ -f "$STAGE/lineage.img" ] || [ -f "$STAGE/boot.img" ]; then
    printf 'lineage\n'
  else
    printf 'unknown\n'
  fi
}

image_raw() {
  k=$(kind_of_stage)
  case "$k" in
    oneos)
      if [ -f "$STAGE/system.raw" ]; then
        printf '%s\n' "$STAGE/system.raw"
      elif [ -f "$STAGE/system.img" ]; then
        printf '%s\n' "$STAGE/system.img"
      else
        printf '0 0000000000000000000000000000000000000000000000000000000000000000\n'
      fi
      ;;
    lineage)
      if [ -f "$STAGE/lineage.raw" ]; then
        printf '%s\n' "$STAGE/lineage.raw"
      elif [ -f "$STAGE/lineage.img" ]; then
        printf '%s\n' "$STAGE/lineage.img"
      elif [ -f "$STAGE/system.img" ]; then
        printf '%s\n' "$STAGE/system.img"
      else
        printf '0 0000000000000000000000000000000000000000000000000000000000000000\n'
      fi
      ;;
    gentoo-arm64|gentoo-install|gentoo-boot)
      if [ -n "${ONEOS_GENTOO_RAW:-}" ] && [ -f "${ONEOS_GENTOO_RAW}" ]; then
        printf '%s\n' "${ONEOS_GENTOO_RAW}"
      elif [ -f "$STAGE/gentoo.raw" ]; then
        printf '%s\n' "$STAGE/gentoo.raw"
      elif [ -f "$STAGE/gentoo.img" ]; then
        printf '%s\n' "$STAGE/gentoo.img"
      else
        printf '0 0000000000000000000000000000000000000000000000000000000000000000\n'
      fi
      ;;
    *)
      printf '0 0000000000000000000000000000000000000000000000000000000000000000\n'
      ;;
  esac
}

sha256_file() {
  p=$1
  [ -f "$p" ] || return 1
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$p" | awk '{print $1}'
    return 0
  fi
  bb=$(busybox_bin)
  if [ -n "$bb" ]; then
    "$bb" sha256sum "$p" | awk '{print $1}'
    return 0
  fi
  return 1
}

check_files() {
  [ -f "$STAGE/files.sha256" ] || refuse "missing files.sha256 in stage"
  while IFS=' ' read -r exp name; do
    [ -n "$exp" ] || continue
    [ -n "$name" ] || continue
    case "$name" in
      */*|*..*) refuse "invalid file path in files.sha256: $name" ;;
    esac
    f="$STAGE/$name"
    [ -f "$f" ] || refuse "files.sha256 does not list $name or missing file: $name"
    got=$(sha256_file "$f") || refuse "cannot compute sha256 for $name"
    [ "$got" = "$exp" ] || refuse "sha256 mismatch for $name (got=$got exp=$exp)"
  done < "$STAGE/files.sha256"
}

check_raw() {
  raw=$(image_raw)
  case "$raw" in
    "0 "*)
      if [ -f "$STAGE/raw.sha256" ]; then
        exp=$(read_line1 "$STAGE/raw.sha256")
        case "$exp" in
          ""|0000000000000000000000000000000000000000000000000000000000000000) return 0 ;;
        esac
        refuse "missing raw image for raw.sha256 ($exp)"
      fi
      return 0
      ;;
  esac
  [ -f "$raw" ] || refuse "missing raw image: $raw"
  if [ -f "$STAGE/raw.sha256" ]; then
    exp=$(read_line1 "$STAGE/raw.sha256")
    if [ -n "$exp" ]; then
      got=$(sha256_file "$raw") || refuse "cannot hash raw image"
      [ "$got" = "$exp" ] || refuse "raw.sha256 mismatch"
    fi
  fi
}

data_upgrade() {
  ensure_dirs
  fam=$(data_family)
  [ -f "$DATA/version" ] || write_atomic "$DATA/version" "1"
  [ -f "$DATA/family" ] || write_atomic "$DATA/family" "$fam"
  log "data_upgrade: family=$fam"
}

do_begin() {
  need_root
  ensure_dirs
  k=${1:-}
  [ -n "$k" ] || k=$(kind_of_stage)
  write_atomic "$STAGE/kind" "$k"
  write_atomic "$STATE/phase" "begin"
  log "begin: kind=$k"
  say "begin ok ($k)"
}

do_receive() {
  need_root
  ensure_dirs
  check_files
  check_raw
  write_atomic "$STATE/phase" "receive"
  log "receive: stage verified"
  say "receive ok"
}

do_keep_raw() {
  need_root
  ensure_dirs
  raw=$(image_raw)
  case "$raw" in
    "0 "*) refuse "no raw image to keep" ;;
  esac
  bn=$(basename "$raw")
  cp -f "$raw" "$KEEP/$bn" || refuse "failed to copy raw image to keep"
  log "keep_raw: kept $bn"
  say "keep-raw ok ($bn)"
}

do_keep_files() {
  need_root
  ensure_dirs
  [ -f "$STAGE/files.sha256" ] || refuse "missing files.sha256"
  cp -f "$STAGE/files.sha256" "$KEEP/files.sha256" || refuse "failed to copy files.sha256"
  while IFS=' ' read -r _ name; do
    [ -n "$name" ] || continue
    [ -f "$STAGE/$name" ] && cp -f "$STAGE/$name" "$KEEP/$name"
  done < "$STAGE/files.sha256"
  log "keep_files: kept staged files"
  say "keep-files ok"
}

receive_text() {
  label=$1
  dest=$2
  [ -n "$dest" ] || refuse "missing destination for $label"
  if [ "$#" -ge 3 ] && [ -n "$3" ]; then
    printf '%s\n' "$3" > "$dest"
  else
    cat > "$dest"
  fi
  log "receive_text: wrote $label -> $dest"
}

do_table() {
  need_root
  ensure_dirs
  shift
  receive_text "table" "$STATE/table" "$*"
  say "table ok"
}

do_env() {
  need_root
  ensure_dirs
  shift
  receive_text "env" "$STATE/env" "$*"
  say "env ok"
}

do_finish() {
  need_root
  ensure_dirs
  check_files
  check_raw
  data_upgrade
  k=$(kind_of_stage)
  write_atomic "$STATE/active_kind" "$k"
  write_atomic "$STATE/phase" "finish"
  if is_gentoo_kind "$k" && [ -d "$STAGE/gentoo_rootfs/bin" ]; then
    mkdir -p "$DATA/gentoo_rootfs" 2>/dev/null || true
    write_atomic "$DATA/gentoo.ready" "1"
    write_atomic "$DATA/family" "gentoo"
  fi
  log "finish: completed kind=$k"
  say "finish ok ($k)"
}

find_tools() {
  for t in chroot mount umount losetup blkid tune2fs e2fsck resize2fs; do
    if command -v "$t" >/dev/null 2>&1; then
      printf '%s=%s\n' "$t" "$(command -v "$t")"
    else
      bb=$(busybox_bin)
      if [ -n "$bb" ] && "$bb" --list 2>/dev/null | grep -qx "$t"; then
        printf '%s=%s:%s\n' "$t" "$bb" "$t"
      else
        printf '%s=missing\n' "$t"
      fi
    fi
  done
}

switch_verdict() {
  k=$(read_line1 "$STATE/active_kind" 2>/dev/null || true)
  [ -n "$k" ] || k=$(kind_of_stage)
  if is_gentoo_kind "$k"; then
    gm=$(gentoo_mode_for_stage "$STAGE")
    say "verdict: gentoo ($k, mode=$gm)"
  elif [ "$k" = "oneos" ] || [ "$k" = "lineage" ]; then
    say "verdict: android-container ($k)"
  else
    say "verdict: unknown ($k)"
  fi
}

do_launch() {
  need_root
  ensure_dirs
  k=$(read_line1 "$STATE/active_kind" 2>/dev/null || true)
  [ -n "$k" ] || k=$(kind_of_stage)
  if is_gentoo_kind "$k"; then
    gm=$(gentoo_mode_for_stage "$STAGE")
    [ "$gm" = "rootfs" ] || refuse "gentoo rootfs not ready in stage (mode=$gm)"
    is_mounted "$GUEST/proc" || mount -t proc proc "$GUEST/proc" 2>/dev/null || true
    is_mounted "$GUEST/sys" || mount -t sysfs sys "$GUEST/sys" 2>/dev/null || true
    is_mounted "$GUEST/dev" || mount --bind /dev "$GUEST/dev" 2>/dev/null || true
    is_mounted "$GUEST/dev/pts" || mount -t devpts devpts "$GUEST/dev/pts" 2>/dev/null || true
    write_atomic "$STATE/phase" "launched"
    log "launch: gentoo chroot prepared at $GUEST"
    say "launch ok (gentoo)"
    return 0
  fi
  write_atomic "$STATE/phase" "launched"
  log "launch: kind=$k"
  say "launch ok ($k)"
}

do_recover() {
  need_root
  ensure_dirs
  for mp in "$GUEST/dev/pts" "$GUEST/dev" "$GUEST/sys" "$GUEST/proc" "$GUEST"; do
    if is_mounted "$mp"; then
      umount -l "$mp" 2>/dev/null || true
    fi
  done
  rm -f "$LOCK" 2>/dev/null || true
  write_atomic "$STATE/phase" "recovered"
  log "recover: cleaned mounts and lock"
  say "recover ok"
}

old_name_ok() {
  n=${1:-}
  case "$n" in
    ""|*/*|*..*) return 1 ;;
    *) return 0 ;;
  esac
}

mounted_anywhere() {
  target=${1:-}
  [ -n "$target" ] || return 1
  grep -F " $target " /proc/mounts >/dev/null 2>&1
}

backed_by_files_in() {
  dir=${1:-}
  [ -d "$dir" ] || return 1
  [ -f "$dir/files.sha256" ] || return 1
  return 0
}

session_this_boot() {
  [ -f "$STATE/boot_id" ] && [ -f /proc/sys/kernel/random/boot_id ] || return 1
  a=$(read_line1 "$STATE/boot_id")
  b=$(read_line1 /proc/sys/kernel/random/boot_id)
  [ -n "$a" ] && [ "$a" = "$b" ]
}

old_checks() {
  n=${1:-}
  old_name_ok "$n" || refuse "invalid old stage name: $n"
  d="$BASE/old/$n"
  [ -d "$d" ] || refuse "old stage not found: $n"
  mounted_anywhere "$d" && refuse "old stage is mounted: $n"
}

do_old_list() {
  [ -d "$BASE/old" ] || { say "(none)"; return 0; }
  ls -1 "$BASE/old" 2>/dev/null || true
}

purge_one() {
  p=${1:-}
  [ -n "$p" ] || return 1
  old_name_ok "$p" || return 1
  d="$BASE/old/$p"
  [ -d "$d" ] || return 0
  mounted_anywhere "$d" && refuse "cannot purge mounted target: $p"
  rm -rf "$d"
  log "purge_one: removed $p"
}

do_purge() {
  need_root
  n=${1:-}
  if [ -n "$n" ]; then
    old_checks "$n"
    purge_one "$n"
    say "purge ok ($n)"
  else
    [ -d "$BASE/old" ] || { say "purge ok (empty)"; return 0; }
    for x in "$BASE/old"/*; do
      [ -e "$x" ] || continue
      purge_one "$(basename "$x")"
    done
    say "purge ok (all)"
  fi
}

do_remove() {
  need_root
  n=${1:-}
  [ -n "$n" ] || refuse "missing stage name for remove"
  old_checks "$n"
  purge_one "$n"
  say "remove ok ($n)"
}

one_system_checks() {
  mounted_anywhere "$DATA" && refuse "data directory is currently mounted"
}

do_remove_system() {
  need_root
  one_system_checks
  rm -rf "$DATA"/* 2>/dev/null || true
  log "remove_system: cleared $DATA"
  say "remove-system ok"
}

do_reset_data() {
  need_root
  one_system_checks
  rm -rf "$DATA"/* "$STATE"/* 2>/dev/null || true
  ensure_dirs
  log "reset_data: reset data and state"
  say "reset-data ok"
}

do_guest_fp_clear() {
  need_root
  rm -rf "$GUEST/var/lib/flatpak" "$GUEST/root/.local/share/flatpak" 2>/dev/null || true
  log "guest_fp_clear: cleared guest flatpak state"
  say "guest-fp-clear ok"
}

tool_running() {
  t=${1:-}
  [ -n "$t" ] || return 1
  ps -ef 2>/dev/null | grep -F "$t" | grep -v grep >/dev/null 2>&1
}

tool_pids() {
  t=${1:-}
  [ -n "$t" ] || return 0
  ps -ef 2>/dev/null | grep -F "$t" | grep -v grep | awk '{print $2}'
}

tool_files() {
  t=${1:-}
  [ -n "$t" ] || return 0
  find "$GUEST" "$BASE" -maxdepth 4 -iname "*${t}*" 2>/dev/null || true
}

do_tool_app() {
  t=${1:-}
  sub=${2:-status}
  [ -n "$t" ] || refuse "missing tool name"
  case "$sub" in
    status)
      if tool_running "$t"; then
        say "$t: running (pids=$(tool_pids "$t" | tr '\n' ' '))"
      else
        say "$t: stopped"
      fi
      ;;
    files)
      tool_files "$t"
      ;;
    *)
      refuse "unknown tool-app action: $sub"
      ;;
  esac
}

restore_checks() {
  [ -d "$KEEP" ] || refuse "missing keep directory"
  [ -f "$KEEP/files.sha256" ] || refuse "missing files.sha256 in keep"
}

do_restore() {
  need_root
  ensure_dirs
  restore_checks
  cp -f "$KEEP/files.sha256" "$STAGE/files.sha256" || refuse "failed to restore files.sha256"
  while IFS=' ' read -r _ name; do
    [ -n "$name" ] || continue
    [ -f "$KEEP/$name" ] && cp -f "$KEEP/$name" "$STAGE/$name"
  done < "$KEEP/files.sha256"
  for raw_keep in "$KEEP"/*.raw "$KEEP"/*.img; do
    [ -f "$raw_keep" ] || continue
    cp -f "$raw_keep" "$STAGE/$(basename "$raw_keep")"
  done
  log "restore: restored stage from keep"
  say "restore ok"
}

legacy_busy() {
  [ -d /data/local/tmp/oneos_legacy ] || return 1
  mounted_anywhere /data/local/tmp/oneos_legacy
}

migrate_legacy() {
  need_root
  ensure_dirs
  legacy_busy && refuse "legacy mount is busy"
  if [ -d /data/local/tmp/oneos_legacy ]; then
    cp -a /data/local/tmp/oneos_legacy/. "$DATA/" 2>/dev/null || true
    log "migrate_legacy: migrated legacy files to $DATA"
  fi
  say "migrate-legacy ok"
}

do_selfupdate() {
  need_root
  src=${1:-$STAGE/oneos_root.sh}
  [ -f "$src" ] || refuse "selfupdate source not found: $src"
  cp -f "$src" "$BASE/oneos_root.sh" || refuse "failed to copy selfupdate script"
  chmod 0755 "$BASE/oneos_root.sh" 2>/dev/null || true
  if [ -d "$MODDIR" ]; then
    cp -f "$src" "$MODDIR/oneos_root.sh" 2>/dev/null || true
    chmod 0755 "$MODDIR/oneos_root.sh" 2>/dev/null || true
  fi
  log "selfupdate: updated from $src"
  say "selfupdate ok"
}

take_lock() {
  ensure_dirs
  if mkdir "$LOCK" 2>/dev/null; then
    printf '%s\n' "$$" > "$LOCK/pid" 2>/dev/null || true
    trap 'rm -rf "$LOCK" 2>/dev/null || true' EXIT INT TERM HUP
    return 0
  fi
  if [ -f "$LOCK/pid" ]; then
    old_pid=$(read_line1 "$LOCK/pid")
    if [ -n "$old_pid" ] && ! kill -0 "$old_pid" 2>/dev/null; then
      rm -rf "$LOCK" 2>/dev/null || true
      mkdir "$LOCK" 2>/dev/null || refuse "cannot acquire lock"
      printf '%s\n' "$$" > "$LOCK/pid" 2>/dev/null || true
      trap 'rm -rf "$LOCK" 2>/dev/null || true' EXIT INT TERM HUP
      return 0
    fi
  fi
  refuse "another oneos_root instance is running"
}

guest_state() {
  if [ -d "$GUEST/bin" ] || [ -d "$GUEST/usr/bin" ]; then
    if is_mounted "$GUEST/proc"; then
      printf 'active\n'
    else
      printf 'installed\n'
    fi
  else
    printf 'empty\n'
  fi
}

do_guest_runtime() {
  st=$(guest_state)
  say "guest-runtime: $st (dir=$GUEST)"
}

do_guest_module_state() {
  if [ -d "$MODDIR" ]; then
    if [ -f "$MODDIR/disable" ]; then
      printf 'disabled\n'
    else
      printf 'enabled\n'
    fi
  else
    printf 'absent\n'
  fi
}

do_guest_module() {
  need_root
  action=${1:-status}
  mkdir -p "$MODDIR" 2>/dev/null || true
  case "$action" in
    enable)
      rm -f "$MODDIR/disable"
      log "guest_module: enabled"
      say "guest-module: enabled"
      ;;
    disable)
      : > "$MODDIR/disable"
      log "guest_module: disabled"
      say "guest-module: disabled"
      ;;
    status)
      say "guest-module: $(do_guest_module_state)"
      ;;
    *)
      refuse "unknown guest-module action: $action"
      ;;
  esac
}

is_package() {
  pkg=${1:-}
  case "$pkg" in
    ""|*[!A-Za-z0-9._-]*) return 1 ;;
    *.*) return 0 ;;
    *) return 1 ;;
  esac
}

bring_drop() {
  pkg=$1
  [ -f "$STATE/bring.list" ] || return 0
  tmp="$STATE/bring.list.tmp.$$"
  grep -vxF "$pkg" "$STATE/bring.list" > "$tmp" 2>/dev/null || true
  mv -f "$tmp" "$STATE/bring.list"
}

bring_sources() {
  for p in /data/local/tmp /sdcard /sdcard/Download "$STAGE" "$KEEP"; do
    [ -d "$p" ] && printf '%s\n' "$p"
  done
}

bring_view() {
  [ -f "$STATE/bring.list" ] || { say "(empty)"; return 0; }
  cat "$STATE/bring.list"
}

bring_mark() {
  pkg=$1
  ensure_dirs
  bring_drop "$pkg"
  printf '%s\n' "$pkg" >> "$STATE/bring.list"
}

bring_dirs() {
  printf '%s\n' "$APP_MIRROR" "$SYSTEM_MIRROR" "$MIRROR"
}

bring_clearout() {
  need_root
  rm -rf "$APP_MIRROR"/* "$SYSTEM_MIRROR"/* 2>/dev/null || true
  log "bring_clearout: cleared mirrors"
}

bring_aside() {
  pkg=$1
  mkdir -p "$MIRROR/aside" 2>/dev/null || true
  find "$APP_MIRROR" "$SYSTEM_MIRROR" -name "*${pkg}*" -exec mv -f {} "$MIRROR/aside/" \; 2>/dev/null || true
}

apk_of() {
  pkg=$1
  for d in $(bring_sources); do
    for f in "$d"/*.apk; do
      [ -f "$f" ] || continue
      case "$(basename "$f")" in
        *"$pkg"*) printf '%s\n' "$f"; return 0 ;;
      esac
    done
  done
  return 1
}

bring_system_records() {
  pm list packages -f 2>/dev/null || true
}

bring_system_path() {
  pkg=$1
  pm path "$pkg" 2>/dev/null | sed 's/^package://' | head -n 1
}

system_apk_of() {
  pkg=$1
  p=$(bring_system_path "$pkg")
  [ -n "$p" ] && [ -f "$p" ] && printf '%s\n' "$p"
}

bring_resolve_system_apk() {
  pkg=$1
  src=$(system_apk_of "$pkg") || return 1
  mkdir -p "$SYSTEM_MIRROR/$pkg" 2>/dev/null || true
  cp -f "$src" "$SYSTEM_MIRROR/$pkg/base.apk" || return 1
  printf '%s\n' "$SYSTEM_MIRROR/$pkg/base.apk"
}

bring_one() {
  pkg=$1
  is_package "$pkg" || refuse "invalid package name: $pkg"
  if apk=$(apk_of "$pkg"); then
    mkdir -p "$APP_MIRROR/$pkg" 2>/dev/null || true
    cp -f "$apk" "$APP_MIRROR/$pkg/$(basename "$apk")" || refuse "failed to copy apk for $pkg"
    bring_mark "$pkg"
    log "bring_one: staged $pkg from $apk"
    say "bring: staged $pkg"
    return 0
  fi
  if sys_apk=$(bring_resolve_system_apk "$pkg"); then
    bring_mark "$pkg"
    log "bring_one: mirrored system apk for $pkg -> $sys_apk"
    say "bring: mirrored system $pkg"
    return 0
  fi
  refuse "package apk not found: $pkg"
}

do_bring_collect() {
  need_root
  ensure_dirs
  [ -f "$STATE/bring.list" ] || refuse "no packages in bring.list"
  while IFS= read -r pkg; do
    [ -n "$pkg" ] || continue
    bring_one "$pkg"
  done < "$STATE/bring.list"
  say "bring-collect ok"
}

session_running() {
  [ -f "$STATE/phase" ] && [ "$(read_line1 "$STATE/phase")" = "launched" ]
}

do_bring_add() {
  need_root
  ensure_dirs
  shift
  [ "$#" -gt 0 ] || refuse "missing package name for bring-add"
  for pkg in "$@"; do
    is_package "$pkg" || refuse "invalid package name: $pkg"
    bring_mark "$pkg"
    say "bring-add: $pkg"
  done
}

do_bring_catalog() {
  for d in $(bring_sources); do
    for f in "$d"/*.apk; do
      [ -f "$f" ] && printf '%s\n' "$f"
    done
  done
}

debloat_path_ok() {
  p=${1:-}
  case "$p" in
    /system/*|/product/*|/system_ext/*|/vendor/*) return 0 ;;
    *) return 1 ;;
  esac
}

do_debloat() {
  need_root
  pkg=${1:-}
  is_package "$pkg" || refuse "invalid package name: $pkg"
  p=$(bring_system_path "$pkg")
  [ -n "$p" ] || refuse "system package path not found for $pkg"
  debloat_path_ok "$p" || refuse "unsafe path for debloat: $p"
  pm disable-user --user 0 "$pkg" >/dev/null 2>&1 || pm disable "$pkg" >/dev/null 2>&1 || refuse "failed to disable $pkg"
  log "debloat: disabled $pkg ($p)"
  say "debloat ok ($pkg)"
}

do_bring_forget() {
  need_root
  pkg=${1:-}
  is_package "$pkg" || refuse "invalid package name: $pkg"
  bring_drop "$pkg"
  bring_aside "$pkg"
  log "bring_forget: forgot $pkg"
  say "bring-forget ok ($pkg)"
}

do_bring_status() {
  say "bring status:"
  bring_view
}

do_bring_clear() {
  need_root
  rm -f "$STATE/bring.list" 2>/dev/null || true
  bring_clearout
  say "bring-clear ok"
}

usage() {
  cat <<'EOF'
Usage: oneos_root.sh <command> [args]
  begin [kind]         Begin staging session
  receive              Verify staged files and raw image
  keep-raw             Copy raw image to keep
  keep-files           Copy staged files to keep
  table [text|stdin]   Store table payload
  env [text|stdin]     Store env payload
  finish               Finalize stage into data
  tools                List available host/busybox tools
  verdict              Show active/staged runtime verdict
  launch               Prepare/launch runtime
  recover              Clean mounts and lock
  old-list             List archived old stages
  purge [name]         Remove one or all old stages
  remove <name>        Remove named old stage
  remove-system        Remove data contents
  reset-data           Reset data and state
  guest-fp-clear       Clear guest flatpak state
  tool-app <t> [act]   Inspect tool status/files
  restore              Restore stage from keep
  migrate-legacy       Migrate legacy data directory
  selfupdate [src]     Update oneos_root.sh in place
  guest-runtime        Show guest runtime state
  guest-module [act]   Manage oneos_root module (status|enable|disable)
  bring-add <pkg...>   Add packages to bring list
  bring-collect        Collect APKs for bring list
  bring-catalog        List candidate local APKs
  bring-status         Show bring list
  bring-forget <pkg>   Remove package from bring list and mirror
  bring-clear          Clear bring list and mirror
  debloat <pkg>        Disable system package safely
EOF
}

main() {
  cmd=${1:-}
  case "$cmd" in
    ""|-h|--help|help)
      usage
      exit 0
      ;;
    begin|receive|keep-raw|keep-files|table|env|finish|launch|recover|purge|remove|remove-system|reset-data|guest-fp-clear|restore|migrate-legacy|selfupdate|guest-module|bring-add|bring-collect|bring-forget|bring-clear|debloat)
      take_lock
      ;;
  esac

  case "$cmd" in
    begin) shift; do_begin "${1:-}" ;;
    receive) do_receive ;;
    keep-raw) do_keep_raw ;;
    keep-files) do_keep_files ;;
    table) do_table "$@" ;;
    env) do_env "$@" ;;
    finish) do_finish ;;
    tools) find_tools ;;
    verdict) switch_verdict ;;
    launch) do_launch ;;
    recover) do_recover ;;
    old-list) do_old_list ;;
    purge) shift; do_purge "${1:-}" ;;
    remove) shift; do_remove "${1:-}" ;;
    remove-system) do_remove_system ;;
    reset-data) do_reset_data ;;
    guest-fp-clear) do_guest_fp_clear ;;
    tool-app) shift; do_tool_app "${1:-}" "${2:-status}" ;;
    restore) do_restore ;;
    migrate-legacy) migrate_legacy ;;
    selfupdate) shift; do_selfupdate "${1:-}" ;;
    guest-runtime) do_guest_runtime ;;
    guest-module) shift; do_guest_module "${1:-status}" ;;
    bring-add) do_bring_add "$@" ;;
    bring-collect) do_bring_collect ;;
    bring-catalog) do_bring_catalog ;;
    bring-status) do_bring_status ;;
    bring-forget) shift; do_bring_forget "${1:-}" ;;
    bring-clear) do_bring_clear ;;
    debloat) shift; do_debloat "${1:-}" ;;
    *)
      refuse "unknown command: $cmd"
      ;;
  esac
}

main "$@"
# --- OneLinux Gentoo ARM64 Extension (POCO Pad X1 / uke) ---
gentoo_mount_guest() {
  need_root
  ensure_dirs
  setenforce 0 2>/dev/null || true
  if ! is_mounted "$GUEST"; then
    if [ -f "$STAGE/gentoo.img" ]; then
      mount -o loop,rw,suid,dev,exec "$STAGE/gentoo.img" "$GUEST" || die "failed to mount gentoo.img"
    elif [ -d "$STAGE/gentoo_rootfs/bin" ]; then
      mount --bind "$STAGE/gentoo_rootfs" "$GUEST" || die "failed to bind gentoo_rootfs"
    else
      refuse "no gentoo.img or gentoo_rootfs found in $STAGE"
    fi
  fi
  mkdir -p "$GUEST/proc" "$GUEST/sys" "$GUEST/dev" "$GUEST/dev/pts" "$GUEST/run"
  is_mounted "$GUEST/proc" || mount -t proc proc "$GUEST/proc"
  is_mounted "$GUEST/sys" || mount -t sysfs sys "$GUEST/sys"
  is_mounted "$GUEST/dev" || mount --bind /dev "$GUEST/dev"
  is_mounted "$GUEST/dev/pts" || mount -t devpts devpts "$GUEST/dev/pts"
  printf 'nameserver 1.1.1.1\nnameserver 8.8.8.8\n' > "$GUEST/etc/resolv.conf" 2>/dev/null || true
  write_atomic "$STATE/active_kind" "gentoo-arm64"
  write_atomic "$STATE/phase" "launched"
  say "gentoo guest ready at $GUEST (touch=/dev/input/event11, drm=/dev/dri/card0)"
}
