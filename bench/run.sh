#!/bin/sh
# Run every benchmark. Requires a built graft and a corpus.
set -e
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(dirname "$HERE")
export GRAFT_HOME=${GRAFT_HOME:-/tmp/graftcorpus}
[ -f "$GRAFT_HOME/HEAD" ] || { echo "no corpus; run corpus/build.sh first" >&2; exit 1; }

echo "== resolution I/O: read vs mmap vs packed =="
cc -O2 -o /tmp/graft-bench-io "$HERE/io.c" && /tmp/graft-bench-io 2>/dev/null

echo
echo "== node lookup: linear scan vs hash probe =="
cc -O2 -o /tmp/graft-bench-hash "$HERE/hashnode.c" && /tmp/graft-bench-hash 2>/dev/null

echo
echo "== process floor and dispatch =="
perl -e "require '$HERE/lib.pl';
  bench_fork_only(300);
  bench(300, 'graft --help  (3 children)',   '$HOME/.local/bin/graft', '--help');
  bench(300, 'graft git --help  (166)',      '$HOME/.local/bin/graft', 'git', '--help');
  bench(300, 'graft sys --help  (786)',      '$HOME/.local/bin/graft', 'sys', '--help');
  bench(300, 'graft sys uname   (ref)',      '$HOME/.local/bin/graft', 'sys', 'uname', '-sm');
  bench(300, 'graft git version (leaf)',     '$HOME/.local/bin/graft', 'git', 'version');
  bench(300, '/usr/bin/uname    (direct)',   '/usr/bin/uname', '-sm');
  bench(300, '/usr/bin/git      (Apple shim)','/usr/bin/git', 'version');
  bench(100, 'git help -a       (native)',   'git', '--no-pager', 'help', '-a');
"
