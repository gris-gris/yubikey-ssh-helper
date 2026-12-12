#!/usr/bin/env zsh
# yk-doctor: read-only health checks.
source "${0:A:h}/lib/assert.zsh"
setup_tmp_home

P=$HOME/prefix
good_fixture() {
  rm -rf $P; mkdir -p $P/bin $P/lib
  print '#!/bin/sh' > $P/bin/ssh-agent; chmod +x $P/bin/ssh-agent
  : > $P/lib/libykcs11.dylib
  make_stub ssh-add 'exit 0'
  make_stub ykman 'printf "Slot 9A (AUTHENTICATION):\n  Private key type: ECCP384\n  Subject DN: CN=Test\n"'
  make_stub pgrep 'echo 4242'
  make_stub ps "echo \"$P/bin/ssh-agent -a $HOME/.ssh/agent.sock -P $P/lib/*,$P/Cellar/*/lib/*\""
  print 'plugins=(git)' > $HOME/.zshrc
  print '  typeset -g POWERLEVEL9K_RIGHT_PROMPT_ELEMENTS=(\n    yubikey  # yubikey-ssh\n  )' > $HOME/.p10k.zsh
  print 'ecdsa-sha2-nistp384 AAAA k' > $HOME/.ssh/id_piv.pub
}
doctor() { ( YK_SSH_MANAGE_AGENT=0; YK_SSH_PREFIX=$P; source $PLUGIN; yk-doctor ) }

good_fixture
out=$(doctor 2>&1); rc=$?
assert_not_contains "$out" "[fail]" "healthy setup: no [fail]"
assert_not_contains "$out" "[warn]" "healthy setup: no [warn]"
assert_status 0 $rc "healthy setup returns 0"

good_fixture; rm $P/lib/libykcs11.dylib
out=$(doctor 2>&1); rc=$?
assert_contains "$out" "[fail]" "missing library is a failure"
assert_contains "$out" "libykcs11" "failure names the library"
assert_status 1 $rc "missing library returns 1"

good_fixture
make_stub ps "echo \"$P/bin/ssh-agent -a $HOME/.ssh/agent.sock -P $P/lib/*\""
out=$(doctor 2>&1)
assert_contains "$out" "[warn]" "agent without Cellar allowlist warns"
assert_contains "$out" "Cellar" "warning mentions Cellar"

good_fixture
print 'plugins=(\n  git\n  # ssh-agent\n)' > $HOME/.zshrc
assert_not_contains "$(doctor 2>&1)" "ssh-agent plugin" "commented-out ssh-agent plugin is ignored"
print 'plugins=(\n  git\n  ssh-agent\n)' > $HOME/.zshrc
out=$(doctor 2>&1)
assert_contains "$out" "[warn]" "oh-my-zsh ssh-agent plugin warns"
assert_contains "$out" "ssh-agent plugin" "warning names the ssh-agent plugin"

good_fixture
print 'export A=1\nexport B=2\nfunction prompt_yubikey() {\n}' > $HOME/.zshrc
out=$(doctor 2>&1)
assert_contains "$out" ".zshrc:3" "unmarked prompt_yubikey reported with file:line"

good_fixture
print '# >>> yubikey-ssh >>>\nsource "/x/yubikey-ssh.plugin.zsh"\n# <<< yubikey-ssh <<<' > $HOME/.zshrc
assert_not_contains "$(doctor 2>&1)" "[warn]" "marked block is not reported"

good_fixture; rm $HOME/.ssh/id_piv.pub
assert_contains "$(doctor 2>&1)" "id_piv.pub" "missing public key reported"

good_fixture; print '  typeset -g POWERLEVEL9K_RIGHT_PROMPT_ELEMENTS=(\n    status\n  )' > $HOME/.p10k.zsh
assert_contains "$(doctor 2>&1)" "yubikey" "p10k without segment reported"

# Slot-aware doctor check (YK_SSH_SLOT must be exported to reach the doctor subshell).
good_fixture
export YK_SSH_SLOT=9c
make_stub ykman 'printf "Slot 9C (SIGNATURE):\n  Private key type: ECCP384\n  Subject DN: CN=Test\n"'
out=$(doctor 2>&1); rc=$?
assert_status 0 $rc "slot 9c configured and present: returns 0"
assert_not_contains "$out" "[warn]" "slot 9c configured and present: no warn"
assert_contains "$out" "slot 9c has a key and certificate" "ok message names slot 9c"

good_fixture
export YK_SSH_SLOT=9c
out=$(doctor 2>&1); rc=$?
assert_contains "$out" "[warn]" "slot 9c configured but only 9a present: warns"
assert_contains "$out" "slot 9c has no key" "warning names the configured slot"
assert_status 0 $rc "mismatch warns but does not fail (warns never fail yk-doctor)"
unset YK_SSH_SLOT

good_fixture
export YK_SSH_SLOT=82
make_stub ykman 'printf "Slot 82 (RETIRED1):\n  Private key type: ECCP384\n  Subject DN: CN=Test\n"'
assert_not_contains "$(doctor 2>&1)" "[warn]" "retired slot 82 supported"
unset YK_SSH_SLOT

# Slot matching is scoped to the configured slot's section of ykman piv info.
good_fixture
export YK_SSH_SLOT=9a
make_stub ykman 'printf "Slot 9A (AUTHENTICATION):\n  Private key type: ECCP384\nSlot 9C (SIGNATURE):\n  Private key type: ECCP384\n  Subject DN: CN=Other\n"'
out=$(doctor 2>&1)
assert_contains "$out" "[warn]" "9a without cert + 9c with cert: warns for 9a"
assert_not_contains "$out" "slot 9a has a key and certificate" "no false ok for 9a"

good_fixture
export YK_SSH_SLOT=9
make_stub ykman 'printf "Slot 9A (AUTHENTICATION):\n  Private key type: ECCP384\n  Subject DN: CN=Test\n"'
assert_contains "$(doctor 2>&1)" "not a valid PIV slot" "prefix slot 9 is rejected"

good_fixture
export YK_SSH_SLOT=f9
assert_contains "$(doctor 2>&1)" "attestation" "f9 explains attestation"

good_fixture
export YK_SSH_SLOT=99
assert_contains "$(doctor 2>&1)" "not a valid PIV slot" "99 is rejected"

good_fixture
export YK_SSH_SLOT=9C
make_stub ykman 'printf "Slot 9C (SIGNATURE):\n  Private key type: ECCP384\n  Subject DN: CN=Test\n"'
assert_not_contains "$(doctor 2>&1)" "[warn]" "uppercase 9C accepted"
unset YK_SSH_SLOT

finish
