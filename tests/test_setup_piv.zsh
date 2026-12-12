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
assert_contains "$out" "No YubiKey" "--slot 82: reaches device check"

$S --slot 99 >/dev/null 2>&1
assert_status 2 $? "--slot 99 rejected with exit 2"
out=$($S --slot 99 2>&1)
assert_contains "$out" "invalid slot '99'" "--slot 99: names the slot"
assert_contains "$out" "Usage" "--slot 99: prints usage"

$S --slot >/dev/null 2>&1
assert_status 2 $? "--slot without value exits 2"
out=$($S --slot 2>&1)
assert_contains "$out" "needs a value" "--slot without value: explains"
assert_contains "$out" "Usage" "--slot without value: prints usage"

$S --slot f9 >/dev/null 2>&1
assert_status 2 $? "--slot f9 exits 2"
out=$($S --slot f9 2>&1)
assert_contains "$out" "attestation" "--slot f9: attestation explanation"

out=$($S --help 2>&1)
assert_contains "$out" "--slot" "--help mentions --slot"

# --- End-to-end of the slot-aware body with a fully stubbed device -------------
# ykman logs every call to $HOME/ykman.log; piv info output comes from $YKMAN_PIV_INFO.
make_stub ykman '
  echo "ykman $*" >> "$HOME/ykman.log"
  case $1 in
    info) echo "Firmware version: 5.7.1" ;;
    piv)
      case $2 in
        info) [ -n "$YKMAN_PIV_INFO" ] && printf "%s\n" "$YKMAN_PIV_INFO" ;;
        keys)
          for a in "$@"; do :; done
          case $3 in
            generate) : > "$a" ;;
          esac ;;
      esac ;;
  esac
'
make_stub ssh-keygen '
  echo "ssh-keygen $*" >> "$HOME/ssh-keygen.log"
  if [ "$1" = "-i" ]; then
    echo "do_convert_from_pkcs8: unsupported pubkey type 1087" >&2
    exit 255
  elif [ "$1" = "-D" ]; then
    printf "%s\n" \
      "ssh-rsa ATTESTBLOB Public key for PIV Attestation" \
      "ssh-rsa RSA9ABLOB Public key for PIV Authentication" \
      "ssh-ed25519 ED9CBLOB Public key for Digital Signature" \
      "ssh-ed25519 ED82BLOB Public key for Retired Key 1" \
      "ssh-ed25519 ED8ABLOB Public key for Retired Key 9"
  else
    echo "384 SHA256:TESTFPR (ECDSA)"
  fi
'
# Keep the script away from the host Homebrew prefix: it prefers
# $PREFIX/bin/ssh-keygen over PATH, which would bypass the stub.
export YK_SSH_PREFIX=$HOME/prefix

# A. Success: --slot wins over YK_SSH_SLOT, uppercase retired slot normalized.
export YKMAN_PIV_INFO='Slot 9A (AUTHENTICATION):
  Private key type: ECCP384'
out=$(printf '\n\n\n\n\n\ny\n\n' | YK_SSH_SLOT=9c $S --slot 8A 2>&1); rc=$?
assert_status 0 $rc "e2e: --slot 8A completes despite YK_SSH_SLOT=9c"
assert_contains "$(cat $HOME/.ssh/id_piv.pub)" "yubikey-piv-8a" "e2e: pubkey comment follows the slot"
assert_contains "$(cat $HOME/.ssh/id_piv.pub)" "ED8ABLOB" "e2e: pubkey is the slot's labeled key (Retired Key 9, not Retired Key 1)"
assert_not_contains "$(cat $HOME/.ssh/id_piv.pub)" "ED82BLOB" "e2e: Retired Key 1's key is not picked"
assert_not_contains "$(cat $HOME/.ssh/id_piv.pub)" "ATTESTBLOB" "e2e: attestation key is not picked"
assert_contains "$(cat $HOME/ssh-keygen.log)" " -D " "e2e: keys listed via PKCS#11"
assert_not_contains "$(cat $HOME/ssh-keygen.log)" " -i " "e2e: no ssh-keygen -i PKCS8 conversion (breaks on Ed25519)"
assert_contains "$(cat $HOME/ykman.log)" "piv keys generate" "e2e: key generated"
assert_contains "$(cat $HOME/ykman.log)" " 8a " "e2e: generation targeted 8a"
assert_not_contains "$out" "invalid slot" "e2e: no slot errors"

# B. Destructive guard: target slot holds a key; wrong word aborts before generating.
export YKMAN_PIV_INFO='Slot 9C (SIGNATURE):
  Private key type: ECCP384
  Subject DN: CN=Old'
rm -f $HOME/.ssh/id_piv.pub $HOME/ykman.log
out=$(printf '\n\n\n\n\n\nnope\n' | $S --slot 9c 2>&1); rc=$?
assert_status 1 $rc "overwrite guard: wrong word aborts"
assert_contains "$out" "aborted, slot 9c left unchanged" "overwrite guard: explains and names slot"
assert_not_contains "$(cat $HOME/ykman.log)" "keys generate" "overwrite guard: nothing generated"

# C. Destructive guard: typing "overwrite" proceeds.
out=$(printf '\n\n\n\n\n\noverwrite\ny\n\n' | $S --slot 9c 2>&1); rc=$?
assert_status 0 $rc "overwrite guard: typing overwrite proceeds"
assert_contains "$(cat $HOME/.ssh/id_piv.pub)" "yubikey-piv-9c" "e2e 9c: pubkey comment follows slot"
assert_contains "$(cat $HOME/.ssh/id_piv.pub)" "ED9CBLOB" "e2e 9c: Digital Signature label matched"
rm -f $HOME/.ssh/id_piv.pub $HOME/ykman.log $HOME/ssh-keygen.log

# D. Interactive prompt: plain enter keeps the default 9a.
export YKMAN_PIV_INFO='Slot 9A (AUTHENTICATION):
  Private key type: ECCP384'
out=$(printf '\n\n\n\n\n\n\noverwrite\ny\n\n' | $S 2>&1); rc=$?
assert_status 0 $rc "interactive prompt: enter keeps default 9a"
assert_contains "$(cat $HOME/.ssh/id_piv.pub)" "yubikey-piv-9a" "prompt default: comment 9a"
assert_contains "$(cat $HOME/.ssh/id_piv.pub)" "RSA9ABLOB" "prompt default: PIV Authentication label matched"
rm -f $HOME/ssh-keygen.log

# E. Interactive prompt: f9 rejected with the attestation explanation.
out=$(printf '\n\n\n\n\n\nf9\n' | $S 2>&1); rc=$?
assert_status 1 $rc "interactive prompt: f9 rejected"
assert_contains "$out" "attestation" "interactive prompt: f9 explains attestation"

# F. Invalid slots are rejected before ykman runs at all.
rm -f $HOME/ykman.log
$S --slot "9a 9c" >/dev/null 2>&1
assert_status 2 $? "multi-token slot string rejected"
assert_file_absent $HOME/ykman.log "multi-token slot: ykman never called"
rm -f $HOME/ykman.log
$S --slot 99 >/dev/null 2>&1
assert_status 2 $? "99 still rejected"
assert_file_absent $HOME/ykman.log "99: ykman never called"
unset YKMAN_PIV_INFO

finish
