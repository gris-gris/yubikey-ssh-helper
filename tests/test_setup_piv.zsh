#!/usr/bin/env zsh
# setup-piv.sh is interactive and talks to a real YubiKey, so only its
# non-destructive surface is tested here.
source "${0:A:h}/lib/assert.zsh"
setup_tmp_home
S=$REPO_DIR/scripts/setup-piv.sh

out=$($S --help 2>&1); rc=$?
assert_status 0 $rc "--help exits 0"
assert_contains "$out" "Usage" "--help prints usage"
assert_contains "$out" "slot 9a" "--help mentions slot 9a"

bash -n $S; assert_status 0 $? "bash syntax ok"

$S --bogus >/dev/null 2>&1
assert_status 2 $? "unknown option exits 2"

# No YubiKey (ykman reports nothing): aborts before any change.
make_stub ykman 'echo "Error: No YubiKey detected!" >&2; exit 1'
out=$(print -n | $S 2>&1); rc=$?
assert_status 1 $rc "no YubiKey: exits 1"
assert_contains "$out" "No YubiKey" "no YubiKey: explains"

finish
