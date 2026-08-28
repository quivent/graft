#!/bin/sh
# Build the whole corpus into a throwaway namespace and report what it costs.
# Every CLI on this machine that exposes a command tree gets mapped.
set -e
HERE=$(cd "$(dirname "$0")" && pwd)
export GRAFT_HOME=${GRAFT_HOME:-/tmp/graftcorpus}
FULL=${FULL:-$HOME/src/graft/target/release/graft}
rm -rf "$GRAFT_HOME"
"$FULL" :init >/dev/null
cp "$FULL" "$GRAFT_HOME/graft-full"

add() { # add <name> <dir> <prefix> <desc>
  d=/tmp/corpus-$1
  rm -rf "$d"
  "$HERE/mkpack.sh" "$2" "$3" "$d" "$4" >/dev/null 2>&1 || { echo "  skip $1 (no $2)"; return 0; }
  # grep -c exits 1 on no match, so count with awk instead
  nl=$(awk '/^leaf\t/{c++} END{print c+0}' "$d/graft.pack")
  nr=$(awk '/^ref\t/{c++}  END{print c+0}' "$d/graft.pack")
  n=$((nl + nr))
  [ "$n" -gt 0 ] || { echo "  skip $1 (0 commands)"; return 0; }
  "$FULL" :add "$d" --at "$1" >/dev/null
  printf "  %-8s %4d commands   %4d stored  %4d referenced\n" "$1" "$n" "$nl" "$nr"
}

echo "building corpus into $GRAFT_HOME"
command -v git >/dev/null && add git "$(git --exec-path)" "git-" "git, as a namespace"
add sys  /usr/bin  "" "everything in /usr/bin"
add sbin /usr/sbin "" "everything in /usr/sbin"
# Homebrew is 854 MB following symlinks; opt in with CORPUS_BREW=1
[ -n "$CORPUS_BREW" ] && [ -d /opt/homebrew/bin ] && add brew /opt/homebrew/bin "" "everything Homebrew installed"

echo
echo "  objects on disk : $(find "$GRAFT_HOME/objects" -type f | wc -l | tr -d ' ')"
echo "  store           : $(du -sh "$GRAFT_HOME" | awk '{print $1}')"
echo "  root            : $("$FULL" :root | sed -n 2p | awk '{print $2}' | cut -c1-14)"
