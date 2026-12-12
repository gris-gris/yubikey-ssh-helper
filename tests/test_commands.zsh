#!/usr/bin/env zsh
# yk-add / yk-remove / yk-reload / yk-status with stubbed ssh-add and ssh-keygen.
source "${0:A:h}/lib/assert.zsh"
setup_tmp_home
zmodload zsh/datetime

make_stub ssh-add "echo \"\$@\" >> $HOME/ssh-add.log
[ \"\$1\" = -l ] && printf '%s\n' \"\$STUB_L_OUT\"
exit \${STUB_RC:-0}"
make_stub ssh-keygen 'echo "384 SHA256:TESTFPR yubikey-piv-9a (ECDSA)"'

YK_SSH_MANAGE_AGENT=0
YK_SSH_PREFIX=/fake
source $PLUGIN
LIB=/fake/lib/libykcs11.dylib
EXP=$HOME/.local/state/yubikey-ssh/expiry
reset_log() { rm -f $HOME/ssh-add.log; : > $HOME/ssh-add.log }
near() { (( $1 >= $2 - 5 && $1 <= $2 + 5 )) }

# --- yk-add -----------------------------------------------------------------
reset_log
yk-add
assert_status 0 $? "yk-add succeeds"
assert_contains "$(cat $HOME/ssh-add.log)" "-t 4h -s $LIB" "yk-add uses default 4h lifetime"
near "$(cat $EXP)" $(( EPOCHSECONDS + 14400 )); assert_status 0 $? "yk-add writes expiry now+4h"

reset_log
yk-add 30m
assert_contains "$(cat $HOME/ssh-add.log)" "-t 30m -s $LIB" "yk-add 30m passes lifetime"
near "$(cat $EXP)" $(( EPOCHSECONDS + 1800 )); assert_status 0 $? "yk-add 30m writes expiry now+30m"

reset_log; rm -f $EXP
STUB_RC=1 yk-add 2>/dev/null
assert_status 1 $? "yk-add propagates ssh-add failure"
assert_file_absent $EXP "failed yk-add writes no expiry"

# Review focus 1: invalid lifetime
reset_log
err=$(yk-add 4x 2>&1); rc=$?
assert_status 2 $rc "yk-add 4x returns 2"
assert_contains "$err" "invalid lifetime" "yk-add 4x explains the error"
assert_eq "" "$(cat $HOME/ssh-add.log)" "yk-add 4x does not call ssh-add"
assert_file_absent $EXP "yk-add 4x writes no expiry"

# --- yk-remove / yk-reload ----------------------------------------------------
yk-add >/dev/null; reset_log
yk-remove
assert_contains "$(cat $HOME/ssh-add.log)" "-e $LIB" "yk-remove unloads the library"
assert_file_absent $EXP "yk-remove deletes expiry"

reset_log
yk-reload 1h
log=$(cat $HOME/ssh-add.log)
assert_contains "$log" "-e $LIB" "yk-reload removes first"
assert_contains "$log" "-t 1h -s $LIB" "yk-reload adds with given lifetime"

# --- yk-status ----------------------------------------------------------------
print "ecdsa-sha2-nistp384 AAAA yubikey-piv-9a" > $HOME/.ssh/id_piv.pub
export STUB_L_OUT="384 SHA256:TESTFPR yubikey-piv-9a (ECDSA)"

print $(( EPOCHSECONDS + 5430 )) > $EXP   # margin so a ticking second still shows 1h 30m
out=$(yk-status); rc=$?
assert_contains "$out" "loaded, 1h 30m left (until " "yk-status shows time left"
assert_status 0 $rc "yk-status loaded returns 0"

rm -f $EXP
assert_eq "YubiKey key: loaded, no time limit recorded" "$(yk-status)" "yk-status without expiry"

# Review focus 2: corrupt expiry
print garbage > $EXP
out=$(yk-status 2>&1)
assert_eq "YubiKey key: loaded, no time limit recorded" "$out" "garbage expiry: no error, no limit"
: > $EXP
out=$(yk-status 2>&1)
assert_eq "YubiKey key: loaded, no time limit recorded" "$out" "empty expiry: no error, no limit"

export STUB_L_OUT="256 SHA256:OTHER other (ED25519)"
print $(( EPOCHSECONDS + 5400 )) > $EXP
out=$(yk-status); rc=$?
assert_eq "YubiKey key: not loaded" "$out" "yk-status not loaded"
assert_status 1 $rc "yk-status not loaded returns 1"
assert_file_absent $EXP "not loaded clears stale expiry"

rm -f $HOME/.ssh/id_piv.pub
out=$(yk-status); rc=$?
assert_contains "$out" "public key" "yk-status without pubkey explains"
assert_status 1 $rc "yk-status without pubkey returns 1"

finish
