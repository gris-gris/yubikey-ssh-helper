#!/usr/bin/env bash
# Uninstall yubikey-ssh: remove what install.sh added. Backs up files first.
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: ./uninstall.sh [--dry-run] [--help]

Removes the yubikey-ssh block from ~/.zshrc, the marked yubikey line from
~/.p10k.zsh and the state directory. The running ssh-agent is left alone.
EOF
}

DRY_RUN=0
for arg in "$@"; do
  case $arg in
    --dry-run) DRY_RUN=1 ;;
    --help|-h) usage; exit 0 ;;
    *) echo "uninstall.sh: unknown option: $arg" >&2; usage >&2; exit 2 ;;
  esac
done

ZSHRC="$HOME/.zshrc"
P10K="$HOME/.p10k.zsh"
STATE_DIR="${YK_SSH_STATE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/yubikey-ssh}"
SOCK="${YK_SSH_AGENT_SOCK:-$HOME/.ssh/agent.sock}"
STAMP=$(date +%Y%m%d%H%M%S)
BEGIN_MARK='# >>> yubikey-ssh >>>'
END_MARK='# <<< yubikey-ssh <<<'
P10K_LINE='    yubikey  # yubikey-ssh'

say() { printf '%s\n' "$*"; }

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

apply() { # apply <target> <new-content-file> <description>
  if cmp -s "$1" "$2"; then
    say "$3: nothing to remove"
  elif [ "$DRY_RUN" = 1 ]; then
    say "$3: would update $1"
  else
    cp -p "$1" "$1.yubikey-ssh.bak.$STAMP"
    cat "$2" > "$1"
    say "$3: updated $1 (backup: $1.yubikey-ssh.bak.$STAMP)"
  fi
}

if [ -f "$ZSHRC" ]; then
  b=$(grep -cxF "$BEGIN_MARK" "$ZSHRC" || true)
  e=$(grep -cxF "$END_MARK" "$ZSHRC" || true)
  if [ "$b" != "$e" ] || [ "$b" -gt 1 ] || { [ "$b" = 1 ] && \
     [ "$(grep -nxF "$BEGIN_MARK" "$ZSHRC" | cut -d: -f1)" -gt "$(grep -nxF "$END_MARK" "$ZSHRC" | cut -d: -f1)" ]; }; then
    echo "uninstall.sh: the yubikey-ssh markers in $ZSHRC are damaged; remove the block by hand." >&2
    echo "  Nothing was changed." >&2
    exit 1
  fi
  # Drop the block and the single blank line install.sh put in front of it.
  awk -v b="$BEGIN_MARK" -v e="$END_MARK" '
    $0 == b { skip = 1; pending = 0; next }
    skip { if ($0 == e) skip = 0; next }
    pending { print ""; pending = 0 }
    $0 == "" { pending = 1; next }
    { print }
    END { if (pending) print "" }
  ' "$ZSHRC" > "$TMP/zshrc"
  # shellcheck disable=SC2088  # tilde is the user-facing display form
  apply "$ZSHRC" "$TMP/zshrc" "~/.zshrc"
fi

if [ -f "$P10K" ]; then
  grep -vxF "$P10K_LINE" "$P10K" > "$TMP/p10k" || true
  # shellcheck disable=SC2088  # tilde is the user-facing display form
  apply "$P10K" "$TMP/p10k" "~/.p10k.zsh"
fi

# Only remove our own file; the directory goes only if it is then empty.
if [ -f "$STATE_DIR/expiry" ]; then
  if [ "$DRY_RUN" = 1 ]; then
    say "would remove $STATE_DIR/expiry"
  else
    rm -f "$STATE_DIR/expiry"
    rmdir "$STATE_DIR" 2>/dev/null || true
    say "removed $STATE_DIR/expiry"
  fi
fi

cat <<EOF

The ssh-agent started by yubikey-ssh is still running. To stop it:
  pkill -f "ssh-agent -a $SOCK"
Open a new terminal afterwards.
EOF
