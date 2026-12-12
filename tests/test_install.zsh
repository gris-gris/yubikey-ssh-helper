#!/usr/bin/env zsh
# install.sh / uninstall.sh against a temp HOME.
source "${0:A:h}/lib/assert.zsh"
setup_tmp_home

P=$HOME/prefix
mkdir -p $P/bin $P/lib
print '#!/bin/sh' > $P/bin/ssh-agent; chmod +x $P/bin/ssh-agent
: > $P/lib/libykcs11.dylib
make_stub brew 'echo "brew $*" >> "$HOME/brew.log"'
make_stub ykman 'exit 0'
export YK_SSH_PREFIX=$P

P10K_ORIG=$'# p10k\n  typeset -g POWERLEVEL9K_RIGHT_PROMPT_ELEMENTS=(\n    status\n  )\n'
reset() {
  rm -f $HOME/.zshrc $HOME/.p10k.zsh $HOME/.zshrc.yubikey-ssh.bak.*(N) $HOME/.p10k.zsh.yubikey-ssh.bak.*(N)
  print -rn -- $'export FOO=1\n' > $HOME/.zshrc
  print -rn -- "$P10K_ORIG" > $HOME/.p10k.zsh
  cp $HOME/.zshrc $HOME/zshrc.orig; cp $HOME/.p10k.zsh $HOME/p10k.orig
}
count() { grep -c -- "$1" "$2" }
INSTALL=$REPO_DIR/install.sh
UNINSTALL=$REPO_DIR/uninstall.sh

# --- basic install -------------------------------------------------------------
reset
out=$($INSTALL --yes 2>&1); rc=$?
assert_status 0 $rc "install succeeds"
assert_eq 1 "$(count '# >>> yubikey-ssh >>>' $HOME/.zshrc)" "one zshrc block"
assert_contains "$(<$HOME/.zshrc)" "source \"$REPO_DIR/yubikey-ssh.plugin.zsh\"" "source line points at the repo"
assert_eq "    yubikey  # yubikey-ssh" "$(sed -n 3p $HOME/.p10k.zsh)" "p10k line right after the ( line"
b=($HOME/.zshrc.yubikey-ssh.bak.*(N)); assert_eq 1 ${#b} "zshrc backup created"
b=($HOME/.p10k.zsh.yubikey-ssh.bak.*(N)); assert_eq 1 ${#b} "p10k backup created"

# --- idempotent ------------------------------------------------------------------
$INSTALL --yes >/dev/null 2>&1
assert_eq 1 "$(count '# >>> yubikey-ssh >>>' $HOME/.zshrc)" "still one block after second install"
assert_eq 1 "$(count 'yubikey  # yubikey-ssh' $HOME/.p10k.zsh)" "still one p10k line after second install"

# --- uninstall restores byte-for-byte --------------------------------------------
$UNINSTALL >/dev/null 2>&1
cmp -s $HOME/.zshrc $HOME/zshrc.orig; assert_status 0 $? "uninstall restores .zshrc exactly"
cmp -s $HOME/.p10k.zsh $HOME/p10k.orig; assert_status 0 $? "uninstall restores .p10k.zsh exactly"

# --- dry run -----------------------------------------------------------------------
reset
$INSTALL --dry-run --yes >/dev/null 2>&1
cmp -s $HOME/.zshrc $HOME/zshrc.orig; assert_status 0 $? "dry-run leaves .zshrc"
cmp -s $HOME/.p10k.zsh $HOME/p10k.orig; assert_status 0 $? "dry-run leaves .p10k.zsh"
b=($HOME/.zshrc.yubikey-ssh.bak.*(N)); assert_eq 0 ${#b} "dry-run makes no backup"

# --- --no-p10k -----------------------------------------------------------------------
reset
$INSTALL --yes --no-p10k >/dev/null 2>&1
cmp -s $HOME/.p10k.zsh $HOME/p10k.orig; assert_status 0 $? "--no-p10k leaves .p10k.zsh"

# --- p10k pattern missing / already listed --------------------------------------------
reset; print 'nothing here' > $HOME/.p10k.zsh; cp $HOME/.p10k.zsh $HOME/p10k.orig
out=$($INSTALL --yes 2>&1)
cmp -s $HOME/.p10k.zsh $HOME/p10k.orig; assert_status 0 $? "p10k without pattern unchanged"
assert_contains "$out" "add 'yubikey'" "manual p10k instructions printed"

reset; print -rn -- $'  typeset -g POWERLEVEL9K_RIGHT_PROMPT_ELEMENTS=(\n    yubikey\n  )\n' > $HOME/.p10k.zsh; cp $HOME/.p10k.zsh $HOME/p10k.orig
out=$($INSTALL --yes 2>&1)
cmp -s $HOME/.p10k.zsh $HOME/p10k.orig; assert_status 0 $? "unmarked yubikey entry left as is"
assert_contains "$out" "already listed" "already-listed message"

# --- review fix: one-line array / commented pattern ------------------------------
reset; print -rn -- $'  typeset -g POWERLEVEL9K_RIGHT_PROMPT_ELEMENTS=(status time)\n' > $HOME/.p10k.zsh; cp $HOME/.p10k.zsh $HOME/p10k.orig
out=$($INSTALL --yes 2>&1)
cmp -s $HOME/.p10k.zsh $HOME/p10k.orig; assert_status 0 $? "one-line elements array left unchanged"
assert_contains "$out" "add 'yubikey'" "one-line array: manual instructions"

reset; print -rn -- $'  # typeset -g POWERLEVEL9K_RIGHT_PROMPT_ELEMENTS=(\n  typeset -g POWERLEVEL9K_RIGHT_PROMPT_ELEMENTS=(\n    status\n  )\n' > $HOME/.p10k.zsh
$INSTALL --yes >/dev/null 2>&1
assert_eq "    yubikey  # yubikey-ssh" "$(sed -n 3p $HOME/.p10k.zsh)" "commented pattern skipped, inserted after the real one"
zsh -n $HOME/.p10k.zsh; assert_status 0 $? "p10k still valid"

# --- review fix: damaged markers abort without changes ------------------------------
reset; print -rn -- $'export A=1\n# >>> yubikey-ssh >>>\nsource "/x"\nexport IMPORTANT=1\n' > $HOME/.zshrc; cp $HOME/.zshrc $HOME/zshrc.orig
$INSTALL --yes >/dev/null 2>&1; rc=$?
assert_status 1 $rc "install with damaged markers fails"
cmp -s $HOME/.zshrc $HOME/zshrc.orig; assert_status 0 $? "install leaves damaged .zshrc unchanged"
$UNINSTALL >/dev/null 2>&1; rc=$?
assert_status 1 $rc "uninstall with damaged markers fails"
cmp -s $HOME/.zshrc $HOME/zshrc.orig; assert_status 0 $? "uninstall leaves damaged .zshrc unchanged"

# --- review fix: uninstall only removes its own state -------------------------------
reset; mkdir -p $HOME/shared; print 1 > $HOME/shared/expiry; print keep > $HOME/shared/other
YK_SSH_STATE_DIR=$HOME/shared $UNINSTALL >/dev/null 2>&1
assert_file_absent $HOME/shared/expiry "uninstall removes the expiry file"
[[ -f $HOME/shared/other ]]; assert_status 0 $? "uninstall keeps other files in a custom state dir"

# --- review focus 3: missing .zshrc / no trailing newline ---------------------------
reset; rm $HOME/.zshrc
$INSTALL --yes >/dev/null 2>&1
assert_eq 1 "$(count '# >>> yubikey-ssh >>>' $HOME/.zshrc)" "missing .zshrc is created with block"

reset; print -rn -- 'export FOO=1' > $HOME/.zshrc
$INSTALL --yes >/dev/null 2>&1
assert_eq "export FOO=1" "$(head -n1 $HOME/.zshrc)" "first line kept intact"
zsh -n $HOME/.zshrc; assert_status 0 $? "zshrc without trailing newline stays valid"
assert_eq 1 "$(grep -c '^# >>> yubikey-ssh >>>$' $HOME/.zshrc)" "marker on its own line"

# --- review focus 4: repo path with a space ------------------------------------------
reset
mkdir -p "$HOME/my repo"
cp -R $REPO_DIR/yubikey-ssh.plugin.zsh $REPO_DIR/install.sh "$HOME/my repo/"
"$HOME/my repo/install.sh" --yes >/dev/null 2>&1
assert_contains "$(<$HOME/.zshrc)" "source \"${HOME:A}/my repo/yubikey-ssh.plugin.zsh\"" "path with space is quoted"
out=$(zsh -f -c 'YK_SSH_MANAGE_AGENT=0; source ~/.zshrc; whence -w yk-add' 2>&1)
assert_eq "yk-add: function" "$out" "sourcing installed .zshrc defines yk-add"

# --- warnings about other agent setups --------------------------------------------------
reset; print -rn -- $'plugins=(git ssh-agent)\nfunction prompt_yubikey() {}\n' > $HOME/.zshrc; cp $HOME/.zshrc $HOME/zshrc.orig
out=$($INSTALL --yes 2>&1)
assert_contains "$out" "ssh-agent" "warns about oh-my-zsh ssh-agent plugin"
assert_contains "$out" ".zshrc:2" "warns about unmarked code with file:line"
assert_eq "$(cat $HOME/zshrc.orig)" "$(sed -n '1,2p' $HOME/.zshrc)" "existing lines untouched"

# --- missing packages: asks brew (with --yes installs) -------------------------------------
reset; rm $P/lib/libykcs11.dylib; rm -f $HOME/brew.log
$INSTALL --yes >/dev/null 2>&1
assert_contains "$(cat $HOME/brew.log 2>/dev/null)" "install yubico-piv-tool" "--yes installs missing packages"
: > $P/lib/libykcs11.dylib

finish
