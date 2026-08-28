# Resolution done inside the calling shell: no dispatcher process at all.
# $(<file) is a zsh builtin read — it does not fork.
graft() {
  local home=${GRAFT_HOME:-$HOME/.graft} h obj line k n hash
  h=$(<$home/HEAD)
  _obj() { hash=${1#b3:}; obj=$home/objects/${hash[1,2]}/${hash[3,-1]} }
  _obj $h; h=${${(M)${(f)"$(<$obj)"}:#root	*}#root	}
  local -a rest=("$@")
  while (( $#rest )); do
    _obj $h
    line=${(M)${(f)"$(<$obj)"}:#(leaf|node)	${rest[1]}	*}
    [[ -z $line ]] && { print -u2 "graft: no child \`${rest[1]}\` here"; return 1 }
    k=${line%%	*}; h=${${(s:	:)line}[3]}
    shift rest
    [[ $k == leaf ]] && { _obj $h; command $obj "${rest[@]}"; return }
  done
  print -u2 "graft: that is a node"; return 1
}
