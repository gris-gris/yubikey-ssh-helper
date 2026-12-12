# yubikey-ssh: use a YubiKey PIV key with ssh-agent from zsh.
#
# Source this file from ~/.zshrc (install.sh does it for you), or load it as an
# oh-my-zsh / zinit / antidote plugin. It prints nothing while the shell starts.
#
# Configuration: set any of these before the file is sourced.
#   YK_SSH_PREFIX        Homebrew prefix (default: $HOMEBREW_PREFIX, /opt/homebrew or /usr/local)
#   YK_SSH_PKCS11_LIB    PKCS#11 library (default: $YK_SSH_PREFIX/lib/libykcs11.dylib)
#   YK_SSH_AGENT_SOCK    ssh-agent socket (default: ~/.ssh/agent.sock)
#   YK_SSH_LIFETIME      default lifetime for yk-add (default: 4h)
#   YK_SSH_PUBKEY        public key of the YubiKey key (default: ~/.ssh/id_piv.pub)
#   YK_SSH_SLOT          PIV slot yk-doctor checks (default: 9a)
#   YK_SSH_STATE_DIR     where the expiry time is kept (default: $XDG_STATE_HOME/yubikey-ssh)
#   YK_SSH_MANAGE_AGENT  1 = start/use the agent on YK_SSH_AGENT_SOCK, 0 = leave the agent alone
#   YK_SSH_LOW_SECONDS   prompt segment turns red below this many seconds (default: 900)

zmodload zsh/datetime 2>/dev/null

() {
  if [[ -z $YK_SSH_PREFIX ]]; then
    if [[ -n $HOMEBREW_PREFIX ]]; then
      YK_SSH_PREFIX=$HOMEBREW_PREFIX
    elif [[ -d /opt/homebrew ]]; then
      YK_SSH_PREFIX=/opt/homebrew
    elif [[ -d /usr/local/Homebrew || -d /usr/local/Cellar ]]; then
      YK_SSH_PREFIX=/usr/local
    else
      YK_SSH_PREFIX=/opt/homebrew
    fi
  fi
  typeset -g YK_SSH_PREFIX
  typeset -g YK_SSH_PKCS11_LIB=${YK_SSH_PKCS11_LIB:-$YK_SSH_PREFIX/lib/libykcs11.dylib}
  typeset -g YK_SSH_AGENT_SOCK=${YK_SSH_AGENT_SOCK:-$HOME/.ssh/agent.sock}
  typeset -g YK_SSH_LIFETIME=${YK_SSH_LIFETIME:-4h}
  typeset -g YK_SSH_PUBKEY=${YK_SSH_PUBKEY:-$HOME/.ssh/id_piv.pub}
  typeset -g YK_SSH_SLOT=${YK_SSH_SLOT:-9a}
  typeset -g YK_SSH_STATE_DIR=${YK_SSH_STATE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/yubikey-ssh}
  typeset -g YK_SSH_MANAGE_AGENT=${YK_SSH_MANAGE_AGENT:-1}
  typeset -g YK_SSH_LOW_SECONDS=${YK_SSH_LOW_SECONDS:-900}
}

# _yk_secs <lifetime>: ssh time format (90, 30m, 4h, 1h30m, 2d, 1w) -> seconds.
# Prints nothing and returns 1 if the value is empty, malformed or zero.
_yk_secs() {
  emulate -L zsh
  local t=$1 total=0 n u
  if [[ $t == <-> ]]; then
    total=$t
  else
    [[ -n $t ]] || return 1
    while [[ -n $t ]]; do
      [[ $t =~ '^([0-9]+)([smhdwSMHDW])(.*)$' ]] || return 1
      n=$match[1] u=${(L)match[2]} t=$match[3]
      case $u in
        s) (( total += n ));;
        m) (( total += n * 60 ));;
        h) (( total += n * 3600 ));;
        d) (( total += n * 86400 ));;
        w) (( total += n * 604800 ));;
      esac
    done
  fi
  (( total > 0 )) || return 1
  print -r -- $total
}

_yk_expiry_file() { print -r -- "$YK_SSH_STATE_DIR/expiry" }

# Point SSH_AUTH_SOCK at our agent and start it if nothing answers there.
# The -P allowlist includes the Cellar path because ssh-agent resolves the
# lib/libykcs11.dylib symlink before matching it.
_yk_agent_ensure() {
  emulate -L zsh
  [[ $YK_SSH_MANAGE_AGENT == 1 ]] || return 0
  export SSH_AUTH_SOCK=$YK_SSH_AGENT_SOCK
  ssh-add -l >/dev/null 2>&1
  (( $? == 2 )) || return 0
  local agent=$YK_SSH_PREFIX/bin/ssh-agent
  [[ -x $agent ]] || return 0
  [[ -d ${YK_SSH_AGENT_SOCK:h} ]] || mkdir -m 700 -p -- ${YK_SSH_AGENT_SOCK:h}
  rm -f -- $YK_SSH_AGENT_SOCK
  $agent -a $YK_SSH_AGENT_SOCK -P "$YK_SSH_PREFIX/lib/*,$YK_SSH_PREFIX/Cellar/*/lib/*" >/dev/null 2>&1
}

# _yk_left: seconds until the recorded expiry (>= 0). Returns 1 if nothing valid is recorded.
_yk_left() {
  emulate -L zsh
  local f=$(_yk_expiry_file) at
  [[ -r $f ]] || return 1
  at=$(<$f)
  [[ $at == <-> ]] || return 1
  local left=$(( at - EPOCHSECONDS ))
  (( left < 0 )) && left=0
  print -r -- $left
}

# _yk_pubkey_fpr: SHA256 fingerprint of $YK_SSH_PUBKEY.
_yk_pubkey_fpr() {
  emulate -L zsh
  [[ -r $YK_SSH_PUBKEY ]] || return 1
  local -a f
  f=(${=$(ssh-keygen -lf $YK_SSH_PUBKEY 2>/dev/null)})
  [[ -n $f[2] ]] || return 1
  print -r -- $f[2]
}

# yk-add [lifetime]: load the YubiKey key into the agent for a limited time.
yk-add() {
  emulate -L zsh
  local life=${1:-$YK_SSH_LIFETIME} secs
  if ! secs=$(_yk_secs $life); then
    print -ru2 -- "yk-add: invalid lifetime '$life' (use e.g. 30m, 4h, 1h30m)"
    return 2
  fi
  ssh-add -t $life -s $YK_SSH_PKCS11_LIB || return
  mkdir -p -- $YK_SSH_STATE_DIR
  print -r -- $(( EPOCHSECONDS + secs )) > $(_yk_expiry_file)
}

# yk-remove: unload the YubiKey key; the next yk-add asks for the PIN again.
yk-remove() {
  emulate -L zsh
  ssh-add -e $YK_SSH_PKCS11_LIB
  local rc=$?
  rm -f -- $(_yk_expiry_file)
  return rc
}

# yk-reload [lifetime]: unload, then load again with a fresh timer.
yk-reload() {
  yk-remove >/dev/null 2>&1
  yk-add "$@"
}

# yk-status: is the key loaded, and for how long.
yk-status() {
  emulate -L zsh
  local fpr left
  if ! fpr=$(_yk_pubkey_fpr); then
    print -r -- "YubiKey key: unknown (public key $YK_SSH_PUBKEY not found; run scripts/setup-piv.sh or set YK_SSH_PUBKEY)"
    return 1
  fi
  if [[ $(ssh-add -l 2>/dev/null) != *"$fpr"* ]]; then
    print -r -- "YubiKey key: not loaded"
    rm -f -- $(_yk_expiry_file)
    return 1
  fi
  if left=$(_yk_left); then
    printf 'YubiKey key: loaded, %dh %02dm left (until %s)\n' \
      $(( left / 3600 )) $(( left % 3600 / 60 )) "$(strftime '%H:%M' $(( EPOCHSECONDS + left )))"
  else
    print -r -- "YubiKey key: loaded, no time limit recorded"
  fi
}

# Powerlevel10k segment: add `yubikey` to POWERLEVEL9K_RIGHT_PROMPT_ELEMENTS.
# Reads only the expiry file (no forks), so it is cheap to run on every prompt.
# There is deliberately no instant_prompt_yubikey: instant prompt would show a stale time.
# Colours are passed with -f (defaults); POWERLEVEL9K_YUBIKEY_{OK,LOW}_FOREGROUND override them.
# They are not set as variables because a wizard-generated ~/.p10k.zsh unsets POWERLEVEL9K_*.

prompt_yubikey() {
  emulate -L zsh
  local f=$YK_SSH_STATE_DIR/expiry at
  [[ -r $f ]] || return
  at=$(<$f)
  [[ $at == <-> ]] || return
  local -i left=$(( at - EPOCHSECONDS ))
  (( left > 0 )) || return
  local state=OK fg=70
  (( left < YK_SSH_LOW_SECONDS )) && state=LOW fg=160
  p10k segment -s $state -f $fg -i $'' -t "$(( left / 3600 ))h${(l:2::0:)$(( left % 3600 / 60 ))}m"
}

# _yk_omz_has_ssh_agent <file>: true if an oh-my-zsh plugins=(...) list enables ssh-agent.
_yk_omz_has_ssh_agent() {
  emulate -L zsh
  [[ -r $1 ]] || return 1
  local line inlist=0
  for line in "${(@f)$(<$1)}"; do
    line=${line%%\#*}
    if (( ! inlist )) && [[ $line == *plugins=\(* ]]; then
      inlist=1; line=${line#*plugins=\(}
    fi
    if (( inlist )); then
      [[ " ${line%%\)*} " == *[[:space:]]ssh-agent[[:space:]]* ]] && return 0
      [[ $line == *\)* ]] && inlist=0
    fi
  done
  return 1
}

# _yk_unmarked_code <file>: print "file:line" for YubiKey/agent code outside yubikey-ssh markers.
_yk_unmarked_code() {
  emulate -L zsh
  [[ -r $1 ]] || return 0
  local line inblock=0 n=0
  for line in "${(@f)$(<$1)}"; do
    (( n++ ))
    [[ $line == '# >>> yubikey-ssh >>>'* ]] && { inblock=1; continue }
    [[ $line == '# <<< yubikey-ssh <<<'* ]] && { inblock=0; continue }
    (( inblock )) && continue
    [[ $line == *'# yubikey-ssh' ]] && continue
    [[ $line =~ 'prompt_yubikey|libykcs11|ssh-agent .*-P' ]] && print -r -- "$1:$n"
  done
}

# yk-doctor: read-only checks of everything this plugin depends on.
yk-doctor() {
  emulate -L zsh
  local -i fails=0
  _yk_ok()   { print -r -- "[ok]   $*" }
  _yk_warn() { print -r -- "[warn] $*" }
  _yk_fail() { print -r -- "[fail] $*"; (( fails++ )) }

  local agent=$YK_SSH_PREFIX/bin/ssh-agent
  [[ -x $agent ]] && _yk_ok "Homebrew OpenSSH: $agent" \
    || _yk_fail "Homebrew OpenSSH not found at $agent (brew install openssh)"
  [[ -e $YK_SSH_PKCS11_LIB ]] && _yk_ok "PKCS#11 library: $YK_SSH_PKCS11_LIB" \
    || _yk_fail "libykcs11 not found at $YK_SSH_PKCS11_LIB (brew install yubico-piv-tool)"
  local has_ykman=0
  (( $+commands[ykman] )) && { has_ykman=1; _yk_ok "ykman installed" } \
    || _yk_warn "ykman not found (brew install ykman)"

  local sock=${SSH_AUTH_SOCK:-$YK_SSH_AGENT_SOCK}
  SSH_AUTH_SOCK=$sock ssh-add -l >/dev/null 2>&1
  if (( $? == 2 )); then
    _yk_fail "no ssh-agent answers on $sock"
  else
    _yk_ok "ssh-agent answers on $sock"
    local pid cmd
    pid=$(pgrep -f "ssh-agent.*-a $sock" 2>/dev/null | head -n1)
    [[ -n $pid ]] && cmd=$(ps -o command= -p $pid 2>/dev/null)
    if [[ -z $cmd ]]; then
      _yk_warn "could not inspect the agent command line (started by something else?)"
    elif [[ $cmd == *'Cellar/*/lib/*'* ]]; then
      _yk_ok "agent allowlist includes the Cellar path"
    else
      _yk_warn "agent allowlist lacks $YK_SSH_PREFIX/Cellar/*/lib/* (yk-add will fail with 'agent refused operation'); restart it: kill $pid; exec zsh"
    fi
  fi

  _yk_omz_has_ssh_agent $HOME/.zshrc \
    && _yk_warn "oh-my-zsh ssh-agent plugin is enabled in ~/.zshrc; it starts a second agent without the PKCS#11 allowlist; remove it from plugins=(...)"
  local loc
  for loc in $(_yk_unmarked_code $HOME/.zshrc) $(_yk_unmarked_code $HOME/.p10k.zsh); do
    _yk_warn "hand-written YubiKey/agent code at ${loc/#$HOME/~}; remove it, this plugin replaces it"
  done

  [[ -r $YK_SSH_PUBKEY ]] && _yk_ok "public key: $YK_SSH_PUBKEY" \
    || _yk_warn "public key ${YK_SSH_PUBKEY:t} not found at $YK_SSH_PUBKEY (run scripts/setup-piv.sh)"

  local slot=${(L)YK_SSH_SLOT}
  case $slot in
    9a|9c|9d|9e|8[2-9a-f]|9[0-5]) ;;
    f9) _yk_warn "YK_SSH_SLOT=f9 (attestation) cannot hold a generated key; use 9a, 9c, 9d, 9e or 82-95"; slot="" ;;
    *)  _yk_warn "YK_SSH_SLOT='$YK_SSH_SLOT' is not a valid PIV slot (use 9a, 9c, 9d, 9e or 82-95)"; slot="" ;;
  esac
  if (( has_ykman )) && [[ -n $slot ]]; then
    local info=$(ykman piv info 2>/dev/null) line t slot_up=${(U)slot}
    local -i in_slot=0 has_cert=0
    for line in "${(@f)info}"; do
      t=$line
      while [[ $t == ' '* ]]; do t=${t# }; done
      t=${(U)t}
      if [[ $t == SLOT\ ?* ]]; then
        if [[ $t == SLOT\ ${slot_up}[^[:alnum:]]* || $t == SLOT\ ${slot_up} ]]; then in_slot=1; else in_slot=0; fi
      elif (( in_slot )) && [[ $line == *'Subject DN'* ]]; then
        has_cert=1
        break
      fi
    done
    if (( has_cert )); then
      _yk_ok "YubiKey slot $YK_SSH_SLOT has a key and certificate"
    else
      _yk_warn "no YubiKey found, or slot $YK_SSH_SLOT has no key + certificate (run scripts/setup-piv.sh)"
    fi
  fi

  if [[ -r $HOME/.p10k.zsh ]]; then
    [[ $(<$HOME/.p10k.zsh) =~ '(^|[[:space:]])yubikey([[:space:]]|$)' ]] \
      && _yk_ok "Powerlevel10k lists the yubikey segment" \
      || _yk_warn "Powerlevel10k: add yubikey to POWERLEVEL9K_RIGHT_PROMPT_ELEMENTS in ~/.p10k.zsh"
  fi

  unfunction _yk_ok _yk_warn _yk_fail
  (( fails == 0 ))
}

_yk_agent_ensure
