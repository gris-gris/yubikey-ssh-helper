#!/usr/bin/env zsh
# Plugin core: config defaults, lifetime parser, agent startup.
source "${0:A:h}/lib/assert.zsh"
setup_tmp_home
unset SSH_AUTH_SOCK HOMEBREW_PREFIX YK_SSH_PREFIX

# --- lifetime parser -------------------------------------------------------
secs() { ( YK_SSH_MANAGE_AGENT=0 source $PLUGIN; _yk_secs "$1"; print "rc=$?" ) }
assert_eq $'90\nrc=0'     "$(secs 90)"    "_yk_secs 90"
assert_eq $'1800\nrc=0'   "$(secs 30m)"   "_yk_secs 30m"
assert_eq $'14400\nrc=0'  "$(secs 4h)"    "_yk_secs 4h"
assert_eq $'5400\nrc=0'   "$(secs 1h30m)" "_yk_secs 1h30m"
assert_eq $'172800\nrc=0' "$(secs 2d)"    "_yk_secs 2d"
assert_eq $'604800\nrc=0' "$(secs 1w)"    "_yk_secs 1w"
assert_eq $'14400\nrc=0'  "$(secs 4H)"    "_yk_secs 4H (case-insensitive)"
assert_eq "rc=1" "$(secs 4x)"  "_yk_secs rejects 4x"
assert_eq "rc=1" "$(secs abc)" "_yk_secs rejects abc"
assert_eq "rc=1" "$(secs '')"  "_yk_secs rejects empty"
assert_eq "rc=1" "$(secs 0)"   "_yk_secs rejects 0"

# --- defaults ---------------------------------------------------------------
out=$( HOMEBREW_PREFIX=/fake YK_SSH_MANAGE_AGENT=0 source $PLUGIN; print -r -- "$YK_SSH_PKCS11_LIB|$YK_SSH_LIFETIME|$YK_SSH_AGENT_SOCK|$YK_SSH_PUBKEY|$YK_SSH_STATE_DIR|$YK_SSH_LOW_SECONDS" )
assert_eq "/fake/lib/libykcs11.dylib|4h|$HOME/.ssh/agent.sock|$HOME/.ssh/id_piv.pub|$HOME/.local/state/yubikey-ssh|900" "$out" "defaults derive from HOMEBREW_PREFIX and HOME"
out=$( YK_SSH_LIFETIME=8h; YK_SSH_MANAGE_AGENT=0; source $PLUGIN; print -r -- $YK_SSH_LIFETIME )
assert_eq "8h" "$out" "user-set YK_SSH_LIFETIME survives sourcing"
out=$( YK_SSH_PREFIX=/custom YK_SSH_MANAGE_AGENT=0 source $PLUGIN; print -r -- $YK_SSH_PKCS11_LIB )
assert_eq "/custom/lib/libykcs11.dylib" "$out" "YK_SSH_PREFIX wins over HOMEBREW_PREFIX"

# --- MANAGE_AGENT=0: silent, SSH_AUTH_SOCK untouched -----------------------
out=$( SSH_AUTH_SOCK=/keep; YK_SSH_MANAGE_AGENT=0; source $PLUGIN 2>&1; print -r -- "sock=$SSH_AUTH_SOCK" )
assert_eq "sock=/keep" "$out" "MANAGE_AGENT=0 prints nothing and keeps SSH_AUTH_SOCK"

# --- agent startup ----------------------------------------------------------
mkdir -p $HOME/prefix/bin
print -r -- "#!/bin/sh
echo \"\$@\" >> $HOME/agent.log" > $HOME/prefix/bin/ssh-agent
chmod +x $HOME/prefix/bin/ssh-agent

make_stub ssh-add 'exit 2'
out=$( YK_SSH_PREFIX=$HOME/prefix source $PLUGIN 2>&1; print -r -- "sock=$SSH_AUTH_SOCK" )
assert_eq "sock=$HOME/.ssh/agent.sock" "$out" "no agent: silent, SSH_AUTH_SOCK set"
log=$(cat $HOME/agent.log)
assert_contains "$log" "-a $HOME/.ssh/agent.sock" "agent started on the fixed socket"
assert_contains "$log" "-P $HOME/prefix/lib/*,$HOME/prefix/Cellar/*/lib/*" "agent allowlist covers lib and Cellar"

rm -f $HOME/agent.log
make_stub ssh-add 'exit 1'
( YK_SSH_PREFIX=$HOME/prefix source $PLUGIN )
assert_file_absent $HOME/agent.log "agent reachable: ssh-agent not started"

# --- review fix: missing ~/.ssh is created (0700) before the agent starts --------
rm -f $HOME/agent.log; rm -rf $HOME/.ssh
make_stub ssh-add 'exit 2'
( YK_SSH_PREFIX=$HOME/prefix; source $PLUGIN )
[[ -d $HOME/.ssh ]]; assert_status 0 $? "missing ~/.ssh is created"
assert_eq "700" "$(stat -f %Lp $HOME/.ssh 2>/dev/null)" "~/.ssh created with mode 700"
assert_contains "$(cat $HOME/agent.log 2>/dev/null)" "-a $HOME/.ssh/agent.sock" "agent started after creating ~/.ssh"
rm -f $HOME/agent.log

# --- sourcing twice ---------------------------------------------------------
make_stub ssh-add 'exit 0'
out=$( YK_SSH_PREFIX=$HOME/prefix source $PLUGIN 2>&1; source $PLUGIN 2>&1; whence -w _yk_secs )
assert_eq "_yk_secs: function" "$out" "sourcing twice is silent and keeps functions"
assert_file_absent $HOME/agent.log "sourcing twice does not start an agent"

finish
