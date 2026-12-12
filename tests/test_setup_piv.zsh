#!/usr/bin/env zsh
# setup-piv.sh is interactive and talks to a real YubiKey, so only its
# non-destructive surface is tested here.
source "${0:A:h}/lib/assert.zsh"
setup_tmp_home
S=$REPO_DIR/scripts/setup-piv.sh

out=$($S --help 2>&1); rc=$?
assert_status 0 $rc "--help exits 0"
assert_contains "$out" "Usage" "--help prints usage"
assert_contains "$out" "slot 9a" "--help mentions default slot 9a"

bash -n $S; assert_status 0 $? "bash syntax ok"

$S --bogus >/dev/null 2>&1
assert_status 2 $? "unknown option exits 2"

# No YubiKey (ykman reports nothing): aborts before any change.
make_stub ykman 'echo "Error: No YubiKey detected!" >&2; exit 1'
out=$(print -n | $S 2>&1); rc=$?
assert_status 1 $rc "no YubiKey: exits 1"
assert_contains "$out" "No YubiKey" "no YubiKey: explains"

# Slot parsing: valid slots reach the device check (exit 1), invalid ones are
# rejected at parse time (exit 2, before ykman runs).
make_stub ykman 'echo "Error: No YubiKey detected!" >&2; exit 1'

out=$(print -n | $S --slot 9c 2>&1); rc=$?
assert_status 1 $rc "--slot 9c accepted"
assert_contains "$out" "No YubiKey" "--slot 9c: reaches device check"

out=$(print -n | $S --slot 9A 2>&1); rc=$?
assert_status 1 $rc "--slot 9A normalized, accepted"
assert_contains "$out" "No YubiKey" "--slot 9A: reaches device check"

out=$(print -n | $S --slot 82 2>&1); rc=$?
assert_status 1 $rc "--slot 82 (retired) accepted"

$S --slot 99 >/dev/null 2>&1
assert_status 2 $? "--slot 99 rejected with exit 2"
out=$($S --slot 99 2>&1)
assert_contains "$out" "invalid slot '99'" "--slot 99: names the slot"
assert_contains "$out" "Usage" "--slot 99: prints usage"

$S --slot >/dev/null 2>&1
assert_status 2 $? "--slot without value exits 2"

$S --slot f9 >/dev/null 2>&1
assert_status 2 $? "--slot f9 exits 2"
out=$($S --slot f9 2>&1)
assert_contains "$out" "attestation" "--slot f9: attestation explanation"

out=$($S --help 2>&1)
assert_contains "$out" "--slot" "--help mentions --slot"

finish
