#!/usr/bin/env zsh
# Powerlevel10k segment prompt_yubikey, with p10k stubbed.
source "${0:A:h}/lib/assert.zsh"
setup_tmp_home
zmodload zsh/datetime

YK_SSH_MANAGE_AGENT=0
source $PLUGIN
p10k() { print -r -- "p10k $*" }
EXP=$HOME/.local/state/yubikey-ssh/expiry
mkdir -p ${EXP:h}
ICON=$''

print $(( EPOCHSECONDS + 13900 )) > $EXP
assert_eq "p10k segment -s OK -f 70 -i $ICON -t 3h51m" "$(prompt_yubikey)" "OK state with zero-padded minutes"

print $(( EPOCHSECONDS + 600 )) > $EXP
assert_eq "p10k segment -s LOW -f 160 -i $ICON -t 0h10m" "$(prompt_yubikey)" "LOW state under 15 minutes"

out=$( YK_SSH_LOW_SECONDS=60; prompt_yubikey )
assert_contains "$out" "-s OK" "YK_SSH_LOW_SECONDS changes the threshold"

print $(( EPOCHSECONDS - 5 )) > $EXP
assert_eq "" "$(prompt_yubikey 2>&1)" "expired: hidden"
print garbage > $EXP
assert_eq "" "$(prompt_yubikey 2>&1)" "garbage expiry: hidden, no error"
rm -f $EXP
assert_eq "" "$(prompt_yubikey 2>&1)" "no expiry file: hidden"

assert_eq "" "${(k)parameters[(I)POWERLEVEL9K_YUBIKEY_*]}" "plugin sets no POWERLEVEL9K vars (p10k config may unset them)"
assert_eq "none" "$(whence -w instant_prompt_yubikey | cut -d' ' -f2)" "no instant prompt function"

finish
