# Minimal assertion helpers for zsh tests. Source this file from a test script.
# Every test runs against a throwaway $HOME (see setup_tmp_home) and stub binaries.

typeset -gi FAILS=0 PASSES=0
typeset -g REPO_DIR=${${(%):-%x}:A:h:h:h}
typeset -g PLUGIN=$REPO_DIR/yubikey-ssh.plugin.zsh

_t_ok()   { (( PASSES++ )); print -r -- "  ok   $1" }
_t_fail() { (( FAILS++ ));  print -r -- "  FAIL $1"; [[ -n $2 ]] && print -r -- "       $2" }

assert_eq() { # <expected> <actual> <msg>
  if [[ $1 == "$2" ]]; then _t_ok "$3"; else _t_fail "$3" "expected [$1] got [$2]"; fi
}
assert_contains() { # <haystack> <needle> <msg>
  if [[ $1 == *"$2"* ]]; then _t_ok "$3"; else _t_fail "$3" "[$2] not found in [$1]"; fi
}
assert_not_contains() { # <haystack> <needle> <msg>
  if [[ $1 != *"$2"* ]]; then _t_ok "$3"; else _t_fail "$3" "[$2] unexpectedly found in [$1]"; fi
}
assert_status() { # <expected_rc> <actual_rc> <msg>
  if [[ $1 == "$2" ]]; then _t_ok "$3"; else _t_fail "$3" "expected rc $1 got $2"; fi
}
assert_file_absent() { # <path> <msg>
  if [[ ! -e $1 ]]; then _t_ok "$2"; else _t_fail "$2" "$1 exists"; fi
}

# Fresh temp HOME with .ssh and a stub bin dir first on PATH.
setup_tmp_home() {
  export HOME=$(mktemp -d "${TMPDIR:-/tmp}/yk-test.XXXXXX")
  export XDG_STATE_HOME=$HOME/.local/state
  export STUB_BIN=$HOME/stubbin
  mkdir -p $HOME/.ssh $STUB_BIN
  export PATH=$STUB_BIN:$PATH
# Test isolation: the host must not influence slot-dependent assertions.
unset YK_SSH_SLOT
  typeset -ga _T_HOMES
  _T_HOMES+=($HOME)
}

# make_stub <name> <sh body>: executable $STUB_BIN/<name>
make_stub() {
  print -r -- "#!/bin/sh
$2" > $STUB_BIN/$1
  chmod +x $STUB_BIN/$1
  rehash
}

finish() {
  local h
  for h in $_T_HOMES; do [[ $h == */yk-test.* ]] && rm -rf -- $h; done
  print -r -- "  -- $PASSES passed, $FAILS failed"
  (( FAILS == 0 ))
  exit $?
}
