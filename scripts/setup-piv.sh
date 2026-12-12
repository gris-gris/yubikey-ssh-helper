#!/usr/bin/env bash
# Guided one-time YubiKey PIV setup for SSH: PIN/PUK/management key, a key in
# a PIV slot (default 9a) with a self-signed certificate, and the SSH public
# key file. Every step that changes the YubiKey asks first (default: No).
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: scripts/setup-piv.sh [--slot <slot>] [--help]

Walks you through preparing a YubiKey (firmware 5+) for SSH via PIV:
  1. shows the YubiKey and its PIV status
  2. optionally changes the PIN, PUK and management key
  3. lets you choose algorithm, PIN policy and touch policy
  4. generates a key in slot 9a by default (--slot accepts 9a, 9c, 9d, 9e
     or 82-95); asks before overwriting an existing key
  5. creates a self-signed certificate (needed for SSH to see the key)
  6. writes the SSH public key to $YK_SSH_PUBKEY (default ~/.ssh/id_piv.pub)
  7. prints how to add the key to GitHub and use it for commit signing

Environment: YK_SSH_SLOT, YK_SSH_PREFIX / HOMEBREW_PREFIX, YK_SSH_PKCS11_LIB,
YK_SSH_PUBKEY.
EOF
}

valid_slot() {
  case $1 in
    9a|9c|9d|9e|8[2-9a-f]|9[0-5]) return 0 ;;
    *) return 1 ;;
  esac
}
slot_reject_msg() {
  case $1 in
    f9) printf 'slot f9 (attestation) cannot hold a generated key; use 9a, 9c, 9d, 9e or 82-95' ;;
    *)  printf "invalid slot '%s' (use 9a, 9c, 9d, 9e or 82-95)" "$1" ;;
  esac
}

SLOT=$(printf '%s' "${YK_SSH_SLOT:-9a}" | tr '[:upper:]' '[:lower:]')
SLOT_GIVEN=""
while [ $# -gt 0 ]; do
  case $1 in
    --help|-h) usage; exit 0 ;;
    --slot)
      [ $# -ge 2 ] || { echo "setup-piv.sh: --slot needs a value (9a, 9c, 9d, 9e or 82-95)" >&2; usage >&2; exit 2; }
      SLOT=$(printf '%s' "$2" | tr '[:upper:]' '[:lower:]')
      SLOT_GIVEN=1
      shift ;;
    *) echo "setup-piv.sh: unknown option: $1" >&2; usage >&2; exit 2 ;;
  esac
  shift
done

if ! valid_slot "$SLOT"; then
  echo "setup-piv.sh: $(slot_reject_msg "$SLOT")" >&2
  usage >&2
  exit 2
fi

if [ -n "${YK_SSH_PREFIX:-}" ]; then PREFIX=$YK_SSH_PREFIX
elif [ -n "${HOMEBREW_PREFIX:-}" ]; then PREFIX=$HOMEBREW_PREFIX
elif [ -d /opt/homebrew ]; then PREFIX=/opt/homebrew
else PREFIX=/usr/local
fi
LIB=${YK_SSH_PKCS11_LIB:-$PREFIX/lib/libykcs11.dylib}
PUBKEY=${YK_SSH_PUBKEY:-$HOME/.ssh/id_piv.pub}
SSH_KEYGEN=ssh-keygen
[ -x "$PREFIX/bin/ssh-keygen" ] && SSH_KEYGEN="$PREFIX/bin/ssh-keygen"

step()    { printf '\n== %s\n' "$*"; }
die()     { printf 'setup-piv.sh: %s\n' "$*" >&2; exit 1; }
confirm() { # confirm "question" -> 0 only for y/yes
  local reply
  printf '%s [y/N] ' "$1"
  read -r reply || { echo; return 1; }
  case $(printf '%s' "$reply" | tr '[:upper:]' '[:lower:]') in y|yes) return 0 ;; *) return 1 ;; esac
}
choose() { # choose "prompt" default option... -> prints chosen option
  local prompt=$1 def=$2 reply opt
  shift 2
  printf '%s (%s) [%s]: ' "$prompt" "$*" "$def" >&2
  read -r reply || reply=""
  reply=$(printf '%s' "${reply:-$def}" | tr '[:lower:]' '[:upper:]')
  for opt in "$@"; do
    [ "$opt" = "$reply" ] && { printf '%s' "$opt"; return 0; }
  done
  printf 'Unknown choice %s, using %s\n' "$reply" "$def" >&2
  printf '%s' "$def"
}

command -v ykman >/dev/null 2>&1 || die "ykman not found (brew install ykman)"
command -v "$SSH_KEYGEN" >/dev/null 2>&1 || die "ssh-keygen not found"

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

# --- 1. YubiKey status ----------------------------------------------------------
step "1. YubiKey"
if ! INFO=$(ykman info 2>&1); then
  printf '%s\n' "$INFO" >&2
  die "No YubiKey detected. Insert it and run again."
fi
printf '%s\n' "$INFO"
FW=$(printf '%s\n' "$INFO" | sed -n 's/.*Firmware version: *\([0-9][0-9.]*\).*/\1/p' | head -n1)
FW_MAJOR=${FW%%.*}
FW_MINOR=$(printf '%s' "$FW" | cut -d. -f2)
[ -n "$FW_MAJOR" ] || die "could not read the firmware version"
[ "$FW_MAJOR" -ge 5 ] || die "firmware $FW is too old; this script needs a YubiKey 5 (firmware 5.x)"
NEW_ALGOS=0
if [ "$FW_MAJOR" -gt 5 ] || { [ "$FW_MAJOR" -eq 5 ] && [ "${FW_MINOR:-0}" -ge 7 ]; }; then NEW_ALGOS=1; fi

PIV_INFO=$(ykman piv info 2>&1 || true)
printf '%s\n' "$PIV_INFO"

# --- 2. PIN, PUK, management key ---------------------------------------------------
step "2. PIN, PUK and management key"
echo "Factory defaults are PIN 123456, PUK 12345678 and a well-known management key."
echo "Three wrong PINs lock PIV (unlock with the PUK); three wrong PUKs require a PIV reset."
if confirm "Change the PIN now?"; then ykman piv access change-pin; fi
if confirm "Change the PUK now?"; then ykman piv access change-puk; fi
if confirm "Replace the management key with a random one stored on the YubiKey (protected by your PIN)?"; then
  ykman piv access change-management-key --generate --protect
fi

# --- 3. algorithm and policies -------------------------------------------------------
step "3. Key options"
ALGOS="ECCP384 ECCP256 RSA2048"
[ "$NEW_ALGOS" = 1 ] && ALGOS="$ALGOS RSA3072 RSA4096 ED25519"
# shellcheck disable=SC2086
ALGO=$(choose "Algorithm" ECCP384 $ALGOS)
if [ "$ALGO" = ED25519 ]; then
  echo "Note: Ed25519 over PKCS#11 needs recent OpenSSH and yubico-piv-tool; ECCP384 is the safe choice."
fi
echo "PIN policy: ONCE = PIN once per agent session, ALWAYS = every use, NEVER = no PIN."
PIN_POLICY=$(choose "PIN policy" ONCE DEFAULT NEVER ONCE ALWAYS)
echo "Touch policy: ALWAYS = touch every use, CACHED = touch remembered ~15s, NEVER = no touch."
echo "The touch policy cannot be changed later without generating a new key."
TOUCH_POLICY=$(choose "Touch policy" CACHED NEVER ALWAYS CACHED)

# --- 4/5. key and certificate in the chosen slot --------------------------------------
if [ -z "$SLOT_GIVEN" ]; then
  echo "Slots: 9a PIV Authentication (default), 9c Digital Signature, 9d Key Management,"
  echo "       9e Card Authentication, 82-95 Retired."
  printf 'Slot [%s]: ' "$SLOT"
  read -r reply || reply=""
  if [ -n "$reply" ]; then
    SLOT=$(printf '%s' "$reply" | tr '[:upper:]' '[:lower:]')
    valid_slot "$SLOT" || die "$(slot_reject_msg "$SLOT")"
  fi
fi
step "4. Key in slot $SLOT"
SLOT_UP=$(printf '%s' "$SLOT" | tr '[:lower:]' '[:upper:]')
if grep -q "Slot $SLOT_UP" <<< "$PIV_INFO"; then
  echo "Slot $SLOT already holds a key. Generating a new one destroys it permanently,"
  echo "and every server/GitHub account using the old public key will stop accepting you."
  printf 'Type "overwrite" to continue: '
  read -r reply || reply=""
  [ "$reply" = overwrite ] || die "aborted, slot $SLOT left unchanged"
fi
confirm "Generate a $ALGO key in slot $SLOT (PIN policy $PIN_POLICY, touch policy $TOUCH_POLICY)?" \
  || die "aborted, nothing generated"
ykman piv keys generate --algorithm "$ALGO" --pin-policy "$PIN_POLICY" \
  --touch-policy "$TOUCH_POLICY" "$SLOT" "$TMP/pub.pem"

step "5. Certificate"
echo "SSH only sees PIV keys that have a certificate. It is self-signed; SSH ignores its contents."
echo "Subject example: CN=Jane Doe,O=Example. Escape commas inside values as \\,"
echo "C= must be a two-letter ISO country code (e.g. C=DE), or leave it out."
printf 'Certificate subject [CN=SSH key]: '
read -r SUBJECT || SUBJECT=""
SUBJECT=${SUBJECT:-CN=SSH key}
ykman piv certificates generate --subject "$SUBJECT" --valid-days 3650 "$SLOT" "$TMP/pub.pem"

# --- 6. SSH public key ------------------------------------------------------------------
step "6. SSH public key"
# ykcs11 labels every exposed key with its slot's name, so match by label; this
# works for every algorithm (ssh-keygen -i -m PKCS8 cannot convert Ed25519).
case $SLOT in
  9a) LABEL="PIV Authentication" ;;
  9c) LABEL="Digital Signature" ;;
  9d) LABEL="Key Management" ;;
  9e) LABEL="Card Authentication" ;;
  8[2-9a-f]|9[0-5]) LABEL="Retired Key $(( 16#$SLOT - 16#82 + 1 ))" ;;
esac
LINE=$("$SSH_KEYGEN" -D "$LIB" -e 2>/dev/null | awk -v lbl="Public key for $LABEL" -v c="yubikey-piv-$SLOT" '$0 ~ lbl { print $1 " " $2 " " c; exit }')
[ -n "$LINE" ] || die "no key found for slot $SLOT via $LIB (looked for 'Public key for $LABEL'); check yubico-piv-tool and run again"
if [ -e "$PUBKEY" ] && ! confirm "$PUBKEY exists. Overwrite it?"; then
  echo "Not written. Your public key is:"
  echo "$LINE"
else
  PUBKEY_DIR=$(dirname "$PUBKEY")
  if [ ! -d "$PUBKEY_DIR" ]; then
    mkdir -p "$PUBKEY_DIR"
    chmod 700 "$PUBKEY_DIR"
  fi
  printf '%s\n' "$LINE" > "$PUBKEY"
  chmod 644 "$PUBKEY"
  echo "Wrote $PUBKEY"
fi

# --- 7. next steps -----------------------------------------------------------------------
step "7. Use it"
echo "$LINE"
printf '%s\n' "$LINE" | "$SSH_KEYGEN" -lf - || true
cat <<EOF

GitHub: Settings -> SSH and GPG keys -> New SSH key
  - Key type "Authentication Key", paste the line above (one line only).
  - Optional: add it again as "Signing Key" to sign commits.
Copy to clipboard: pbcopy < "$PUBKEY"

Sign commits with it (key must be loaded with yk-add):
  git config --global gpg.format ssh
  git config --global user.signingkey "$PUBKEY"
  git config --global commit.gpgsign true

Then: yk-add   (enter the PIV PIN)   and   ssh -T git@github.com
EOF
