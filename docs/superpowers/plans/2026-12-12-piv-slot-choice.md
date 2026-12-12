# PIV Slot Choice Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Let `scripts/setup-piv.sh` generate the SSH key in any ykman-supported PIV slot (not only 9a), and make `yk-doctor` check the slot the user actually uses.

**Architecture:** `setup-piv.sh` gains `--slot <slot>` plus an interactive prompt, validated at argument-parse time (before hardware), and threads `$SLOT` through the overwrite check, generate, certificate, export, and public-key comment. The plugin gains `YK_SSH_SLOT` (default `9a`) used by `yk-doctor`. Tests and docs follow.

**Tech Stack:** bash (macOS-compatible), zsh plugin, zsh test harness with stub binaries (`tests/lib/assert.zsh`).

**Spec:** `docs/superpowers/specs/2026-12-12-piv-slot-choice-design.md`

## Global Constraints

- Slot set, exactly: `9a 9c 9d 9e 82 83 84 85 86 87 88 89 8a 8b 8c 8d 8e 8f 90 91 92 93 94 95`. `f9` is rejected with an "attestation" explanation.
- Slot input is normalized to lowercase (accept `9A`, `9C`).
- Validation happens at argument-parse time, before any `ykman` call: invalid slot exits `2`, valid slot without a device exits `1` with "No YubiKey" (existing behavior).
- bash 3.2 compatible (macOS system bash): no `${var^^}`; use `tr` (the script already does).
- Public key file default stays `~/.ssh/id_piv.pub` for every slot; `YK_SSH_PUBKEY` overrides.
- Public key comment format: `yubikey-piv-$SLOT`.
- Plugin env var `YK_SSH_SLOT`, default `9a`; set before sourcing, like the other `YK_SSH_*` vars.
- Tests run with `zsh tests/run.zsh` (or `make test`); lint with `make lint`. Tests must not require a YubiKey.

## Review Focus

1. **Uppercase input** (`--slot 9C`): must be accepted and normalized, not rejected. → Pinned by `--slot 9A` test (Task 1).
2. **`--slot` with no value**: clear error, exit `2`, usage printed — not consumed as an unknown option. → Pinned by `--slot` (no value) test (Task 1).
3. **Invalid slot** (`99`, `f9`): rejected before any hardware interaction (exit `2`, ykman stub never reached). → Pinned by exit-code distinction in Task 1 tests.
4. **`YK_SSH_SLOT` mismatch**: configured `9c` while only 9a has a key → doctor warns, naming `9c`; no silent pass. → Pinned in Task 3.
5. **Retired slots** (`82`–`95`, two-char hex): accepted end to end. → Pinned by `--slot 82` (Task 1) and slot-82 doctor test (Task 3).

---

### Task 1: setup-piv.sh — slot argument parsing and validation

**Files:**
- Modify: `scripts/setup-piv.sh` (header comment lines 2–4, usage lines 7–22, arg parsing lines 24–29)
- Test: `tests/test_setup_piv.zsh`

**Interfaces:**
- Consumes: nothing new.
- Produces (for Task 2): bash vars `SLOT` (lowercase, validated, from `--slot` > `YK_SSH_SLOT` > `9a`), `SLOT_GIVEN` (`1` when `--slot` was passed, else empty); function `valid_slot <slot>` (returns 0 iff in the slot set).

- [ ] **Step 1: Write the failing tests**

Append to `tests/test_setup_piv.zsh` (before `finish`), after the existing no-YubiKey block:

```zsh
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

$S --slot 99 >/dev/null 2>&1
assert_status 2 $? "--slot 99 rejected with exit 2"
out=$($S --slot 99 2>&1)
assert_contains "$out" "invalid slot '99'" "--slot 99: names the slot"
assert_contains "$out" "Usage" "--slot 99: prints usage"

$S --slot >/dev/null 2>&1
assert_status 2 $? "--slot without value exits 2"

$S --slot f9 >/dev/null 2>&1
assert_status 2 $? "--slot f9 exits 2"
out=$($S --slot f9 2>&1)
assert_contains "$out" "attestation" "--slot f9: attestation explanation"

out=$($S --help 2>&1)
assert_contains "$out" "--slot" "--help mentions --slot"
```

Also change line 11's message from `"--help mentions slot 9a"` to `"--help mentions default slot 9a"` (assertion text stays `"slot 9a"`).

- [ ] **Step 2: Run tests to verify they fail**

Run: `zsh tests/test_setup_piv.zsh`
Expected: FAIL on `--slot 9c accepted` (unknown option exits 2).

- [ ] **Step 3: Implement parsing and validation in `scripts/setup-piv.sh`**

Header comment (lines 2–3): change "a key in slot 9a" to "a key in a PIV slot (default 9a)".

Usage heredoc (lines 8–21): first line becomes `Usage: scripts/setup-piv.sh [--slot <slot>] [--help]`; item 4 becomes "generates a key in a PIV slot (default 9a; `--slot` accepts 9a, 9c, 9d, 9e or 82-95)"; environment line gains `YK_SSH_SLOT`.

Replace the `for arg in "$@"` loop (lines 24–29) with:

```bash
VALID_SLOTS="9a 9c 9d 9e 82 83 84 85 86 87 88 89 8a 8b 8c 8d 8e 8f 90 91 92 93 94 95"
valid_slot() { case " $VALID_SLOTS " in *" $1 "*) return 0 ;; *) return 1 ;; esac; }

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
  case $SLOT in
    f9) echo "setup-piv.sh: slot f9 (attestation) cannot hold a generated key; use 9a, 9c, 9d, 9e or 82-95" >&2 ;;
    *)  echo "setup-piv.sh: invalid slot '$SLOT' (use 9a, 9c, 9d, 9e or 82-95)" >&2 ;;
  esac
  usage >&2
  exit 2
fi
```

- [ ] **Step 4: Run tests to verify they pass**

Run: `zsh tests/test_setup_piv.zsh`
Expected: PASS (all, including the pre-existing ones).

- [ ] **Step 5: Lint and full suite**

Run: `make check`
Expected: lint ok, all test files pass.

- [ ] **Step 6: Commit**

```bash
git add scripts/setup-piv.sh tests/test_setup_piv.zsh
git commit -m "feat(setup-piv): --slot flag with parse-time validation"
```

### Task 2: setup-piv.sh — slot-aware key generation, certificate, export

**Files:**
- Modify: `scripts/setup-piv.sh` (step 4 block lines 111–123, certificate line 132, step 6 block lines 135–140, step 6 comment line 138)

**Interfaces:**
- Consumes: `SLOT`, `SLOT_GIVEN`, `valid_slot` from Task 1.
- Produces: public key comment `yubikey-piv-$SLOT`; all ykman commands target `$SLOT`.

- [ ] **Step 1: Replace the step 4 block (lines 111–123)**

Slot choice (when no flag) comes first, then the step heading prints the final slot:

```bash
# --- 4/5. key and certificate in the chosen slot --------------------------------------
if [ -z "$SLOT_GIVEN" ]; then
  echo "Slots: 9a PIV Authentication (default), 9c Digital Signature, 9d Key Management,"
  echo "       9e Card Authentication, 82-95 Retired."
  printf 'Slot [%s]: ' "$SLOT"
  read -r reply || reply=""
  if [ -n "$reply" ]; then
    SLOT=$(printf '%s' "$reply" | tr '[:upper:]' '[:lower:]')
    valid_slot "$SLOT" || die "invalid slot '$SLOT' (use 9a, 9c, 9d, 9e or 82-95)"
  fi
fi
step "4. Key in slot $SLOT"
SLOT_UP=$(printf '%s' "$SLOT" | tr '[:lower:]' '[:upper:]')
if printf '%s\n' "$PIV_INFO" | grep -q "Slot $SLOT_UP"; then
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
```

Note: `SLOT_UP` via `tr`, not `${SLOT^^}` (bash 3.2).

- [ ] **Step 2: Point certificate generation at `$SLOT` (line 132)**

```bash
ykman piv certificates generate --subject "$SUBJECT" --valid-days 3650 "$SLOT" "$TMP/pub.pem"
```

- [ ] **Step 3: Make step 6 slot-aware (lines 135–140)**

```bash
ykman piv keys export "$SLOT" "$TMP/slot.pem"
EXPECTED=$("$SSH_KEYGEN" -i -m PKCS8 -f "$TMP/slot.pem" | awk '{print $2}')
# The YubiKey also exposes other keys (e.g. attestation); keep only this slot's.
LINE=$("$SSH_KEYGEN" -D "$LIB" -e 2>/dev/null | awk -v k="$EXPECTED" -v c="yubikey-piv-$SLOT" '$2 == k { print $1 " " $2 " " c; exit }')
[ -n "$LINE" ] || die "slot $SLOT key not found via $LIB; check yubico-piv-tool and run again"
```

- [ ] **Step 4: Lint and full suite**

Run: `make check`
Expected: lint ok (shellcheck included), all tests pass. (The interactive body is behind the device check, so the suite can only prove syntax and that parsing still works.)

- [ ] **Step 5: Commit**

```bash
git add scripts/setup-piv.sh
git commit -m "feat(setup-piv): generate, certify and export the key in the chosen slot"
```

### Task 3: plugin — YK_SSH_SLOT and slot-aware yk-doctor

**Files:**
- Modify: `yubikey-ssh.plugin.zsh` (config comment list lines 6–14, init block lines 18–38, `yk-doctor` slot check lines 251–258)
- Test: `tests/test_doctor.zsh`

**Interfaces:**
- Consumes: nothing from Tasks 1–2.
- Produces: global `YK_SSH_SLOT` (default `9a`) documented in the plugin header; referenced by Task 4's docs.

- [ ] **Step 1: Write the failing tests**

Append to `tests/test_doctor.zsh` (before `finish`):

```zsh
# Slot-aware doctor check (YK_SSH_SLOT must be exported to reach the doctor subshell).
good_fixture
export YK_SSH_SLOT=9c
make_stub ykman 'printf "Slot 9C (SIGNATURE):\n  Private key type: ECCP384\n  Subject DN: CN=Test\n"'
out=$(doctor 2>&1); rc=$?
assert_status 0 $rc "slot 9c configured and present: returns 0"
assert_not_contains "$out" "[warn]" "slot 9c configured and present: no warn"
assert_contains "$out" "slot 9c has a key and certificate" "ok message names slot 9c"

good_fixture
export YK_SSH_SLOT=9c
out=$(doctor 2>&1); rc=$?
assert_contains "$out" "[warn]" "slot 9c configured but only 9a present: warns"
assert_contains "$out" "slot 9c has no key" "warning names the configured slot"
assert_status 1 $rc "mismatch returns 1"
unset YK_SSH_SLOT

good_fixture
export YK_SSH_SLOT=82
make_stub ykman 'printf "Slot 82 (RETIRED1):\n  Private key type: ECCP384\n  Subject DN: CN=Test\n"'
assert_not_contains "$(doctor 2>&1)" "[warn]" "retired slot 82 supported"
unset YK_SSH_SLOT
```

(`make_stub` overwrites the fixture's ykman stub; `unset` restores the default for any later fixture.)

- [ ] **Step 2: Run tests to verify they fail**

Run: `zsh tests/test_doctor.zsh`
Expected: FAIL on `slot 9c configured and present: no warn` (doctor still greps `Slot 9A`, so it warns).

- [ ] **Step 3: Implement in `yubikey-ssh.plugin.zsh`**

Config comment list: after the `YK_SSH_PUBKEY` line (line 11) add:

```zsh
#   YK_SSH_SLOT          PIV slot yk-doctor checks (default: 9a)
```

Init block: after line 34 (`YK_SSH_PUBKEY`) add:

```zsh
  typeset -g YK_SSH_SLOT=${YK_SSH_SLOT:-9a}
```

`yk-doctor` slot check (lines 251–258) becomes:

```zsh
  if (( has_ykman )); then
    local info=$(ykman piv info 2>/dev/null) slot_up=${(U)YK_SSH_SLOT}
    if [[ $info == *'Slot '$slot_up*'Subject DN'* ]]; then
      _yk_ok "YubiKey slot $YK_SSH_SLOT has a key and certificate"
    else
      _yk_warn "no YubiKey found, or slot $YK_SSH_SLOT has no key + certificate (run scripts/setup-piv.sh)"
    fi
  fi
```

(`${(U)...}` matches the plugin's existing `${(L)...}` style; `ykman piv info` prints slot names uppercase.)

- [ ] **Step 4: Run tests to verify they pass**

Run: `zsh tests/test_doctor.zsh`
Expected: PASS (existing healthy fixture with default 9a still green).

- [ ] **Step 5: Lint and full suite**

Run: `make check`
Expected: lint ok, all tests pass.

- [ ] **Step 6: Commit**

```bash
git add yubikey-ssh.plugin.zsh tests/test_doctor.zsh
git commit -m "feat(plugin): YK_SSH_SLOT for yk-doctor slot check"
```

### Task 4: docs and changelog

**Files:**
- Modify: `README.md` (line 41, config table line 107)
- Modify: `docs/setup-yubikey.md` (sections 4–6)
- Modify: `docs/troubleshooting.md` (lines 41, 47–48)
- Modify: `CHANGELOG.md` (`## [Unreleased]`)

**Interfaces:**
- Consumes: `--slot` flag, interactive slot prompt, `YK_SSH_SLOT` from Tasks 1–3.
- Produces: documentation only.

- [ ] **Step 1: README.md**

Line 41: "Already have a PIV key in slot 9a with a certificate?" → "Already have a PIV key in any slot (`9a`, `9c`, `9d`, `9e`, `82`–`95`) with a certificate?"

Config table: after the `YK_SSH_PUBKEY` row add:

```markdown
| `YK_SSH_SLOT` | `9a` | PIV slot `yk-doctor` checks; also `setup-piv.sh`'s default |
```

- [ ] **Step 2: docs/setup-yubikey.md**

Section 4 heading → `## 4. Generate the key in a slot`. Body becomes: "This **destroys** any key already in that slot. `9a` (PIV Authentication) is the usual SSH slot; `9c` (Digital Signature) works for a second key, as do `9d`, `9e` and retired `82`–`95`. (`scripts/setup-piv.sh --slot <slot>` does this for you.)" Keep the `9a` example command, followed by: "Replace `9a` with your slot in the commands below, including the `yubikey-piv-9a` comment in section 6."

Section 5 comment: `# slot 9A shows the key type and Subject DN` → `# your slot shows the key type and Subject DN`.

Section 6: "Keep only slot 9a's:" → "Keep only your slot's:".

- [ ] **Step 3: docs/troubleshooting.md**

Line 41: "Paste only the slot 9a key" → "Paste only your PIV slot's key".
Line 47–48: "`ykman piv info` must show a `Subject DN` under slot 9A" → "...under your slot (`9A` by default)".

- [ ] **Step 4: CHANGELOG.md**

Under `## [Unreleased]`:

```markdown
### Added

- `scripts/setup-piv.sh`: choose the PIV slot with `--slot <slot>` (9a, 9c, 9d, 9e,
  82-95) or an interactive prompt; the key, certificate, export and public key
  comment follow the chosen slot.
- `YK_SSH_SLOT` (default `9a`): PIV slot `yk-doctor` checks and `setup-piv.sh`
  defaults to.
```

- [ ] **Step 5: Full verification**

Run: `make check`
Expected: lint ok, all tests pass. Also sanity-check the diff mentions no remaining unqualified "slot 9a" outside of default-slot wording and examples.

- [ ] **Step 6: Commit**

```bash
git add README.md docs/setup-yubikey.md docs/troubleshooting.md CHANGELOG.md
git commit -m "docs: PIV slot choice and YK_SSH_SLOT"
```
