#!/bin/sh
# All paths are positional arguments, never interpolated shell source.
set -u
pid="$1"; target="$2"; next="$3"; log="$4"; ack="$5"
opener="${6:-/usr/bin/open}"; timeout="${7:-30}"
exec >>"$log" 2>&1

case "$target" in /*.app) ;; *) exit 1 ;; esac
case "${next##*/}" in .ToolDrive-update-*.app) ;; *) exit 1 ;; esac
parent="${target%/*}"
[ "${next%/*}" = "$parent" ] && [ "$next" != "$target" ] || exit 1
[ ! -e "$ack" ] && [ ! -L "$ack" ] && [ ! -e "$ack.pid" ] && [ ! -L "$ack.pid" ] || exit 1

tries=0
while kill -0 "$pid" 2>/dev/null; do
  tries=$((tries + 1)); [ "$tries" -gt 60 ] && exit 1
  sleep 1
done
[ -d "$target" ] && [ -d "$next" ] || exit 1
# Only the previous app moved into this update's private directory may be removed.
rollback="$(/usr/bin/mktemp -d "$parent/.iTool-rollback.XXXXXXXX")" || exit 1
backup="$rollback/${target##*/}"
if ! /bin/mv "$target" "$backup"; then
  /bin/rmdir "$rollback"
  exit 1
fi
if /bin/mv "$next" "$target"; then
  if "$opener" -n "$target" --args --update-ack "$ack"; then
    tries=0
    while :; do
      if [ -f "$ack" ] && [ ! -L "$ack" ] && [ "$(/bin/cat "$ack")" = ready ]; then
        if /bin/rm -rf "$backup" && /bin/rmdir "$rollback"; then
          echo 'Update opened successfully. Removed the previous app.'
        else
          echo 'Update opened successfully. Could not finish cleaning up:' "$rollback"
        fi
        exit 0
      fi
      [ "$tries" -ge "$timeout" ] && break
      tries=$((tries + 1)); sleep 1
    done
  fi
  # Only stop the process launched with this update's unique acknowledgment path.
  if [ -f "$ack.pid" ] && [ ! -L "$ack.pid" ]; then
    newpid="$(/bin/cat "$ack.pid")"
    case "$newpid" in
      ''|0|1|*[!0-9]*) ;;
      *) case "$(/bin/ps -ww -o command= -p "$newpid")" in
           *" --update-ack $ack") kill "$newpid" 2>/dev/null || true ;;
         esac ;;
    esac
  fi
  if [ -e "$next" ] || [ -L "$next" ] || ! /bin/mv "$target" "$next"; then
    echo 'Could not move the failed update aside. Previous app retained at:' "$backup"
    exit 1
  fi
fi
if [ -e "$target" ] || [ -L "$target" ] || ! /bin/mv "$backup" "$target"; then
  echo 'Could not restore the previous app. It remains at:' "$backup"
  exit 1
fi
/bin/rmdir "$rollback"
"$opener" -n "$target"
echo 'Update failed; restored the previous app.'
exit 1
