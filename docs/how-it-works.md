# How it works

## The agent

On shell start the plugin sets `SSH_AUTH_SOCK` to a fixed socket
(`~/.ssh/agent.sock`) and runs `ssh-add -l`. Exit code 2 means nothing answers there,
so it starts Homebrew's agent:

```sh
$PREFIX/bin/ssh-agent -a ~/.ssh/agent.sock -P "$PREFIX/lib/*,$PREFIX/Cellar/*/lib/*"
```

Every terminal shares this one agent; it lives until you log out or stop it.

### Why the `-P` allowlist has two entries

`ssh-agent` only loads PKCS#11 libraries whose path matches its allowlist (default:
`/usr/lib*/*,/usr/local/lib*/*`), so Homebrew's `/opt/homebrew/lib` is refused with
`agent refused operation`. On top of that, the agent **resolves symlinks before
matching**: `lib/libykcs11.dylib` is a symlink into
`Cellar/yubico-piv-tool/<version>/lib/`, so the Cellar path must be allowed too. The
`Cellar/*` wildcard keeps working after `brew upgrade`.

### Why not macOS's built-in agent

The agent macOS starts through launchd is Apple's build with the default allowlist; it
cannot be given `-P`. The oh-my-zsh `ssh-agent` plugin also starts an agent without
`-P` and points `SSH_AUTH_SOCK` at it, which is why `install.sh` warns about it.

Set `YK_SSH_MANAGE_AGENT=0` if you manage the agent yourself; the commands then use
whatever `SSH_AUTH_SOCK` points at.

## Loading the key with a lifetime

`yk-add 4h` runs `ssh-add -t 4h -s <libykcs11>`. The agent opens a PKCS#11 session
(asking for the PIN) and drops the key by itself after the lifetime. ssh-agent cannot
report how much time is left, so `yk-add` also writes the expiry time (epoch seconds)
to `$YK_SSH_STATE_DIR/expiry`.

`yk-remove` closes the session (`ssh-add -e`) and deletes that file.

## yk-status

Decides "loaded" by looking for the fingerprint of `$YK_SSH_PUBKEY` in `ssh-add -l`,
then reads the expiry file for the time left. If the key is gone, it deletes the stale
expiry file.

## The prompt segment

`prompt_yubikey` is a Powerlevel10k user segment. It only reads the expiry file (no
subprocesses), so it is cheap on every prompt. States `OK` and `LOW`
(below `YK_SSH_LOW_SECONDS`) have separate colours. There is no
`instant_prompt_yubikey`: instant prompt replays a cached snapshot and would show a
stale time.

Nothing is printed while the shell starts, because Powerlevel10k's instant prompt
warns about console output during initialization.

## Limitations

- The timer refreshes when a prompt is drawn, not live.
- Unplugging the YubiKey ends the agent's PKCS#11 session, but the expiry file stays,
  so the segment keeps counting down. Run `yk-reload`.
