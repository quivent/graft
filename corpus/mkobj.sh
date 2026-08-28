#!/bin/sh
# mkobj — compile a command source file into a mappable object.
#
#   mkobj.sh <source.c> <out.dylib>
#
# A mappable command is an ordinary position-independent shared object that
# exports one symbol:
#
#   int cmd_main(int argc, char **argv);
#
# argv[0] is the command's own name, exactly as an executable would receive it,
# so the same source can be built both ways. A resident host maps the object
# once and thereafter dispatches by jumping to cmd_main; the one-shot host
# cannot run it at all, because there is no address space to map it into.
set -e
SRC=$1; OUT=$2
[ -n "$SRC" ] && [ -n "$OUT" ] || { echo "usage: mkobj.sh <source.c> <out.dylib>" >&2; exit 1; }
case $(uname -s) in
  Darwin) cc -O2 -fPIC -dynamiclib -o "$OUT" "$SRC" ;;
  *)      cc -O2 -fPIC -shared     -o "$OUT" "$SRC" ;;
esac
# Fail loudly rather than shipping an object the host cannot dispatch to.
nm -gU "$OUT" 2>/dev/null | grep -q "cmd_main" || {
  echo "$OUT does not export cmd_main" >&2; exit 1; }
echo "$OUT  ($(stat -f%z "$OUT" 2>/dev/null || stat -c%s "$OUT") bytes, exports cmd_main)"
