#!/bin/sh
# mkpack — turn a directory of executables into a graft pack.
#
#   mkpack.sh <dir> <glob-prefix> <out-dir> <desc>
#
# Leaf names are the filename with <glob-prefix> stripped, so git-core's
# `git-rev-parse` becomes `rev-parse`. arg0 defaults to the source filename at
# compile time, which is what keeps multi-call binaries (git, busybox) working.
#
# Two record kinds come out of this:
#   leaf  copied into the content-addressed store, integrity-checked
#   ref   left where it is, named by absolute path
#
# A macOS *platform binary* is validated by AMFI against the kernel trust cache
# and is SIGKILLed the instant it runs from a different path, so it can never be
# stored. Those become refs. The default test is the SIP-protected system paths,
# which is cheap; MKPACK_VERIFY=1 asks codesign instead, which is authoritative
# but costs a subprocess per file.
set -e
LC_ALL=C; export LC_ALL          # else [a-z] matches uppercase under collation

DIR=$1; PREFIX=$2; OUT=$3; DESC=$4
[ -d "$DIR" ] || { echo "no such directory: $DIR" >&2; exit 1; }
mkdir -p "$OUT"

is_platform() {
  if [ -n "$MKPACK_VERIFY" ]; then
    codesign -dv "$1" 2>&1 | grep -q "Platform identifier"
  else
    case "$1" in
      /bin/*|/sbin/*|/usr/bin/*|/usr/sbin/*|/usr/libexec/*) return 0 ;;
      *) return 1 ;;
    esac
  fi
}

{
  printf 'graft-pack\t1\n'
  printf 'desc\t%s\n' "$DESC"
  printf 'origin\t%s\n' "$DIR"
  for f in "$DIR/$PREFIX"*; do
    [ -f "$f" ] || continue
    [ -x "$f" ] || continue
    [ -r "$f" ] || continue      # setuid binaries such as sudo are unreadable
    b=$(basename "$f")
    n=${b#"$PREFIX"}
    [ -n "$n" ] || continue
    # graft names are [a-z0-9_-]; skip anything else rather than mangle it
    case "$n" in *[!a-z0-9_-]*) continue ;; esac
    if is_platform "$f"; then kind=ref; else kind=leaf; fi
    printf '%s\t%s\t%s\t%s\n' "$kind" "$n" "$f" "$n"
  done
} > "$OUT/graft.pack"
printf '%s leaves, %s refs -> %s\n' \
  "$(grep -c '^leaf' "$OUT/graft.pack" || true)" \
  "$(grep -c '^ref'  "$OUT/graft.pack" || true)" \
  "$OUT/graft.pack"
