# One-time YubiKey setup (by hand)

`scripts/setup-piv.sh` does all of this interactively. These are the same steps if you
prefer to run them yourself. Paths assume Apple Silicon Homebrew (`/opt/homebrew`);
on Intel use `/usr/local`.

## 1. Install the tools

```sh
brew install openssh yubico-piv-tool ykman
ykman info                      # firmware version, must be 5.x
```

## 2. Change PIN, PUK and management key

Factory defaults are PIN `123456`, PUK `12345678` and a well-known management key.

```sh
ykman piv access change-pin
ykman piv access change-puk
ykman piv access change-management-key --generate --protect
```

Three wrong PINs lock PIV (unblock with the PUK). Three wrong PUKs: `ykman piv reset`
(erases all PIV keys).

## 3. Choose algorithm and policies

| Algorithm | Notes |
|---|---|
| `ECCP384` | Recommended. ~192-bit security, works with every SSH tool. |
| `ECCP256` | ~128-bit, works everywhere. |
| `RSA2048` | For old servers that only accept RSA. |
| `RSA3072`, `RSA4096`, `ED25519` | Firmware 5.7+. Ed25519 over PKCS#11 needs recent tooling. |

- **PIN policy**: `ONCE` (once per agent session), `ALWAYS`, `NEVER`.
- **Touch policy**: `ALWAYS` (every use), `CACHED` (remembered ~15 s), `NEVER`.
  It cannot be changed without generating a new key.

## 4. Generate the key in a slot

This **destroys** any key already in that slot. `9a` (PIV Authentication) is the usual SSH
slot; `9c` (Digital Signature) works for a second key, as do `9d`, `9e` and retired `82`–`95`.
(`scripts/setup-piv.sh --slot <slot>` does this for you.)

```sh
ykman piv keys generate --algorithm ECCP384 \
  --pin-policy ONCE --touch-policy CACHED 9a /tmp/9a.pub.pem
```

Replace `9a` with your slot in the commands below, together with its label and the
`yubikey-piv-9a` comment in section 6.

## 5. Create the certificate

SSH only sees PIV keys that have a certificate. It is self-signed and its contents are
ignored by SSH.

```sh
ykman piv certificates generate --subject "CN=Jane Doe,O=Example" --valid-days 3650 \
  9a /tmp/9a.pub.pem
rm /tmp/9a.pub.pem
ykman piv info                  # your slot shows the key type and Subject DN
```

Escape commas inside values (`O=Example\, Inc.`). `C=` must be a two-letter ISO country
code or be left out.

## 6. Export the SSH public key

The YubiKey exposes more than one key over PKCS#11 (for example an attestation key).
ykcs11 labels each key with its slot's name; keep only your slot's:

```sh
ssh-keygen -D /opt/homebrew/lib/libykcs11.dylib -e \
  | awk -v lbl="Public key for PIV Authentication" -v c="yubikey-piv-9a" \
      '$0 ~ lbl { print $1 " " $2 " " c; exit }' > ~/.ssh/id_piv.pub
cat ~/.ssh/id_piv.pub           # exactly one line
```

Slot labels: `PIV Authentication` (9a), `Digital Signature` (9c), `Key Management`
(9d), `Card Authentication` (9e), `Retired Key 1`–`Retired Key 20` (82–95). Matching
by label works for every algorithm; the older `ssh-keygen -i -m PKCS8` conversion
cannot handle Ed25519.

## 7. Add it to GitHub

Settings → SSH and GPG keys → New SSH key → type **Authentication Key**, paste the one
line. Optionally add it again as **Signing Key** and:

```sh
git config --global gpg.format ssh
git config --global user.signingkey ~/.ssh/id_piv.pub
git config --global commit.gpgsign true
```

Then `yk-add` and `ssh -T git@github.com`.
