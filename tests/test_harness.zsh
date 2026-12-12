#!/usr/bin/env zsh
# Sanity checks for the test helpers themselves.
source "${0:A:h}/lib/assert.zsh"

assert_eq "a" "a" "assert_eq passes on equal strings"

real_home=$HOME
setup_tmp_home
[[ $HOME != $real_home ]]; assert_status 0 $? "setup_tmp_home changes HOME"
[[ $HOME == ${TMPDIR:-/tmp}* || $HOME == /private${TMPDIR:-/tmp}* || $HOME == /tmp/* || $HOME == /private/tmp/* || $HOME == /var/folders/* || $HOME == /private/var/folders/* ]]
assert_status 0 $? "HOME is under a temp dir"
[[ -d $HOME/.ssh ]]; assert_status 0 $? "HOME/.ssh exists"

make_stub hello 'echo hi "$@"'
assert_eq "hi there" "$(hello there)" "make_stub creates an executable on PATH"

finish
