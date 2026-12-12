#!/usr/bin/env bash
# Install yubikey-ssh: hook the plugin into ~/.zshrc and add the prompt segment
# to ~/.p10k.zsh. Safe to run again; every changed file is backed up first.
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: ./install.sh [--dry-run] [--no-p10k] [--yes] [--help]

  --dry-run   show what would change, change nothing
  --no-p10k   do not touch ~/.p10k.zsh
  --yes       do not ask; install missing Homebrew packages automatically
  --help      show this help

Adds a marked block to ~/.zshrc that sources yubikey-ssh.plugin.zsh, and adds
the `yubikey` segment to POWERLEVEL9K_RIGHT_PROMPT_ELEMENTS in ~/.p10k.zsh.
It never edits other agent setups; it only warns about them.
EOF
}

DRY_RUN=0 NO_P10K=0 YES=0
for arg in "$@"; do
  case $arg in
    --dry-run) DRY_RUN=1 ;;
    --no-p10k) NO_P10K=1 ;;
    --yes|-y)  YES=1 ;;
    --help|-h) usage; exit 0 ;;
    *) echo "install.sh: unknown option: $arg" >&2; usage >&2; exit 2 ;;
  esac
done

REPO_DIR=$(cd "$(dirname "$0")" && pwd -P)
PLUGIN="$REPO_DIR/yubikey-ssh.plugin.zsh"
ZSHRC="$HOME/.zshrc"
P10K="$HOME/.p10k.zsh"
STAMP=$(date +%Y%m%d%H%M%S)
BEGIN_MARK='# >>> yubikey-ssh >>>'
END_MARK='# <<< yubikey-ssh <<<'
P10K_LINE='    yubikey  # yubikey-ssh'
UNMARKED_RE='prompt_yubikey|libykcs11|ssh-agent .*-P'
# The multi-line array opener, as written by `p10k configure` (not a comment, not one-line).
P10K_OPEN_RE='^[[:space:]]*(typeset[[:space:]]+-g[[:space:]]+)?POWERLEVEL9K_RIGHT_PROMPT_ELEMENTS=\([[:space:]]*(#.*)?$'

say()  { printf '%s\n' "$*"; }
warn() { printf 'warning: %s\n' "$*"; }
ask()  { # ask "question" -> 0 for yes
  [ "$YES" = 1 ] && return 0
  local reply
  printf '%s [y/N] ' "$1"
  read -r reply || return 1
  case $reply in y|Y|yes|YES) return 0 ;; *) return 1 ;; esac
}

resolve_prefix() {
  if [ -n "${YK_SSH_PREFIX:-}" ]; then echo "$YK_SSH_PREFIX"
  elif [ -n "${HOMEBREW_PREFIX:-}" ]; then echo "$HOMEBREW_PREFIX"
  elif [ -d /opt/homebrew ]; then echo /opt/homebrew
  else echo /usr/local
  fi
}

backup() { # backup <file>
  [ -f "$1" ] || return 0
  cp -p "$1" "$1.yubikey-ssh.bak.$STAMP"
  say "backup: $1.yubikey-ssh.bak.$STAMP"
}

# write_if_changed <target> <new-content-file> <description>
write_if_changed() {
  if [ -f "$1" ] && cmp -s "$1" "$2"; then
    say "$3: already up to date"
    return 0
  fi
  if [ "$DRY_RUN" = 1 ]; then
    say "$3: would update $1"
    return 0
  fi
  backup "$1"
  cat "$2" > "$1"
  say "$3: updated $1"
}

# --- 1. prerequisites ---------------------------------------------------------
if [ "$(uname -s)" != Darwin ]; then
  echo "install.sh: macOS only (found $(uname -s))" >&2
  exit 1
fi
if ! command -v brew >/dev/null 2>&1; then
  echo "install.sh: Homebrew not found, install it first: https://brew.sh" >&2
  exit 1
fi

PREFIX=$(resolve_prefix)
missing=""
[ -x "$PREFIX/bin/ssh-agent" ] || missing="$missing openssh"
[ -e "$PREFIX/lib/libykcs11.dylib" ] || missing="$missing yubico-piv-tool"
command -v ykman >/dev/null 2>&1 || missing="$missing ykman"
if [ -n "$missing" ]; then
  say "missing Homebrew packages:$missing"
  if [ "$DRY_RUN" = 1 ]; then
    say "would run: brew install$missing"
  elif ask "Install missing packages with brew?"; then
    # shellcheck disable=SC2086
    brew install $missing
  else
    warn "continuing without:$missing (yk-doctor will report it)"
  fi
fi

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

# markers_ok <file>: no markers, or exactly one start followed by exactly one end.
markers_ok() {
  [ -f "$1" ] || return 0
  local b e bl el
  b=$(grep -cxF "$BEGIN_MARK" "$1" || true)
  e=$(grep -cxF "$END_MARK" "$1" || true)
  [ "$b" = 0 ] && [ "$e" = 0 ] && return 0
  [ "$b" = 1 ] && [ "$e" = 1 ] || return 1
  bl=$(grep -nxF "$BEGIN_MARK" "$1" | cut -d: -f1)
  el=$(grep -nxF "$END_MARK" "$1" | cut -d: -f1)
  [ "$bl" -lt "$el" ]
}
if ! markers_ok "$ZSHRC"; then
  echo "install.sh: the yubikey-ssh markers in $ZSHRC are damaged (need one '$BEGIN_MARK'" >&2
  echo "  followed by one '$END_MARK'). Fix or remove them by hand; nothing was changed." >&2
  exit 1
fi

# --- 2/3. ~/.zshrc block ---------------------------------------------------------
{
  printf '%s\n' "$BEGIN_MARK"
  printf 'source "%s"\n' "$PLUGIN"
  printf '%s\n' "$END_MARK"
} > "$TMP/block"

if [ -f "$ZSHRC" ] && grep -qxF "$BEGIN_MARK" "$ZSHRC"; then
  # Replace the existing block in place.
  awk -v b="$BEGIN_MARK" -v e="$END_MARK" -v blk="$TMP/block" '
    $0 == b { while ((getline l < blk) > 0) print l; skip = 1; next }
    skip && $0 == e { skip = 0; next }
    !skip { print }
  ' "$ZSHRC" > "$TMP/zshrc"
else
  : > "$TMP/zshrc"
  if [ -s "$ZSHRC" ]; then
    cat "$ZSHRC" > "$TMP/zshrc"
    [ -z "$(tail -c1 "$ZSHRC")" ] || printf '\n' >> "$TMP/zshrc"
    printf '\n' >> "$TMP/zshrc"
  fi
  cat "$TMP/block" >> "$TMP/zshrc"
fi
# shellcheck disable=SC2088  # tilde is the user-facing display form
write_if_changed "$ZSHRC" "$TMP/zshrc" "~/.zshrc"

# --- 4. ~/.p10k.zsh segment --------------------------------------------------------
if [ "$NO_P10K" = 1 ]; then
  # shellcheck disable=SC2088  # tilde is the user-facing display form
  say '~/.p10k.zsh: skipped (--no-p10k)'
elif [ ! -f "$P10K" ]; then
  # shellcheck disable=SC2088  # tilde is the user-facing display form
  say '~/.p10k.zsh: not found, skipping the prompt segment'
elif grep -qxF "$P10K_LINE" "$P10K"; then
  # shellcheck disable=SC2088  # tilde is the user-facing display form
  say '~/.p10k.zsh: yubikey segment already installed'
elif grep -Eq '^[[:space:]]*yubikey([[:space:]]|$)' "$P10K"; then
  # shellcheck disable=SC2088  # tilde is the user-facing display form
  say '~/.p10k.zsh: yubikey already listed, leaving as is'
elif grep -Eq "$P10K_OPEN_RE" "$P10K"; then
  # The regex goes through ENVIRON: awk -v would eat the backslash in \(.
  P10K_OPEN_RE="$P10K_OPEN_RE" awk -v line="$P10K_LINE" '
    BEGIN { re = ENVIRON["P10K_OPEN_RE"] }
    { print }
    !done && $0 ~ re { print line; done = 1 }
  ' "$P10K" > "$TMP/p10k"
  # shellcheck disable=SC2088  # tilde is the user-facing display form
  write_if_changed "$P10K" "$TMP/p10k" "~/.p10k.zsh"
else
  # shellcheck disable=SC2088  # tilde is the user-facing display form
  say '~/.p10k.zsh: POWERLEVEL9K_RIGHT_PROMPT_ELEMENTS not found;'
  say "  add 'yubikey' to your right prompt elements by hand."
fi

# --- 5. warn about other agent setups (never edited) ------------------------------
omz_ssh_agent_lines() { # print line numbers of an enabled oh-my-zsh ssh-agent plugin
  awk '
    { line = $0; sub(/#.*/, "", line) }
    !inlist && line ~ /plugins=\(/ { inlist = 1; sub(/.*plugins=\(/, "", line) }
    inlist {
      chunk = line; sub(/\).*/, "", chunk)
      if ((" " chunk " ") ~ /[[:space:]]ssh-agent[[:space:]]/) print NR
      if (line ~ /\)/) inlist = 0
    }
  ' "$1"
}
unmarked_lines() { # print line numbers of YubiKey/agent code outside our markers
  awk -v b="$BEGIN_MARK" -v e="$END_MARK" -v re="$UNMARKED_RE" '
    index($0, b) == 1 { inb = 1; next }
    index($0, e) == 1 { inb = 0; next }
    inb { next }
    /# yubikey-ssh$/ { next }
    $0 ~ re { print NR }
  ' "$1"
}

for f in "$ZSHRC" "$HOME/.zprofile"; do
  [ -f "$f" ] || continue
  for n in $(omz_ssh_agent_lines "$f"); do
    warn "${f/#$HOME/~}:$n enables the oh-my-zsh ssh-agent plugin; it starts a second agent without the PKCS#11 allowlist. Remove ssh-agent from plugins=(...)."
  done
  # shellcheck disable=SC2013  # iterating line numbers, not content
  for n in $(grep -nE '^[^#]*ssh-agent( |$|\))' "$f" | grep -vE 'plugins=|# yubikey-ssh|-P ' | cut -d: -f1); do
    warn "${f/#$HOME/~}:$n starts or configures another ssh-agent; remove it so SSH_AUTH_SOCK points at the yubikey-ssh agent."
  done
done
for f in "$ZSHRC" "$P10K"; do
  [ -f "$f" ] || continue
  for n in $(unmarked_lines "$f"); do
    warn "${f/#$HOME/~}:$n looks like a hand-written YubiKey setup; remove it, the plugin replaces it."
  done
done

# --- 6. next steps ------------------------------------------------------------------
cat <<EOF

Next steps:
  1. Open a new terminal (or run: exec zsh)
  2. No YubiKey key yet?   $REPO_DIR/scripts/setup-piv.sh
  3. Load the key:         yk-add          (asks for your PIV PIN)
  4. Check everything:     yk-doctor
EOF
