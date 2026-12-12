# Design: PIV slot choice for setup-piv.sh + slot-aware yk-doctor

Date: 2026-12-12
Status: approved

## Intent and why

`scripts/setup-piv.sh` can only provision slot 9a. The goal is to generate the
SSH key in any PIV slot ykman supports (e.g. 9c for a signing key). Once keys
live outside 9a, `yk-doctor` would falsely warn "slot 9a has no key", so the
plugin must become slot-aware too.

## Goals

- `setup-piv.sh`: choose the slot via `--slot <slot>` or an interactive prompt.
- Slot-aware inside the whole script: overwrite check, generate, certificate,
  export, public key comment, messages.
- `yubikey-ssh.plugin.zsh`: new `YK_SSH_SLOT` (default 9a); `yk-doctor` checks
  and reports that slot.
- Tests and docs updated.

## Non-goals

- Provisioning multiple slots in one run (one key per run).
- Importing existing keys.
- Attestation slot `f9`.
- Changes to `yk-add`, `yk-status`, or the prompt segment (they work off the
  pubkey file and the PKCS#11 library, not the slot).

## Anti-goals

- Slot validation that happens after the YubiKey check (must reject typos at
  argument-parse time, before touching hardware, so tests need no device).
- A prompt that cannot be skipped in automation.

## Approaches considered

1. **Script + plugin slot-aware (chosen).** New `YK_SSH_SLOT` env var,
   doctor checks that slot, setup script defaults to it. No false warnings;
   touches the plugin and its tests.
2. **Script only.** Smallest change, but `yk-doctor` would give a wrong
   warning for any non-9a slot.
3. **Script + docs, not plugin.** Middle ground; still leaves doctor wrong.

Rejected for slot selection: interactive-only choice (no automation path) and
flag-only (does not fit the script's guided, ask-first style).

## Constraints and decisions

- Slots accepted: exactly what ykman accepts for key generation:
  `9a 9c 9d 9e 82 83 84 85 86 87 88 89 8a 8b 8c 8d 8e 8f 90 91 92 93 94 95`.
  Input is normalized to lowercase; `f9` (attestation) is rejected with a
  clear message.
- Resolution order in `setup-piv.sh`: `--slot` flag wins; otherwise an
  interactive prompt in step 4 with slot purposes and default `9a`.
- Arg parsing moves from a plain `for arg` loop to indexed parsing so `--slot`
  can consume a value; unknown options still exit 2.
- Public key file default stays `~/.ssh/id_piv.pub` regardless of slot (the
  existing overwrite confirmation protects it; `YK_SSH_PUBKEY` overrides).
- Public key comment becomes `yubikey-piv-$SLOT`.
- `yk-doctor` greps `Slot ${YK_SSH_SLOT:u}` + `Subject DN` in `ykman piv info`
  and names the slot in ok/warn output.

## What's left to the builder

- Exact wording of prompts and messages.
- CHANGELOG entry placement under `Unreleased`.
