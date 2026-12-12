# yubikey-ssh

Use a YubiKey's **PIV** smart-card key as your SSH key on macOS, from zsh, with as
little friction as possible:

- a long-running `ssh-agent` that is allowed to load the YubiKey PKCS#11 library,
- `yk-add` / `yk-remove` to load and unload the key with a time limit, so the PIN is
  asked again after a few hours,
- a [Powerlevel10k](https://github.com/romkatv/powerlevel10k) prompt segment that shows
  how long the key stays loaded,
- `yk-doctor` to check the whole chain,
- a guided script for the one-time YubiKey setup.

The private key is generated on the YubiKey and never leaves it.

```
~/src/project  main ✓                                    3h52m  ⎈ my-cluster
❯ git push
```

## Requirements

- macOS with [Homebrew](https://brew.sh) (Apple Silicon or Intel)
- zsh (Powerlevel10k optional)
- A YubiKey 5 series (firmware 5.x)
- Homebrew packages `openssh`, `yubico-piv-tool`, `ykman` (`install.sh` offers to install them)

## Quick start

```sh
git clone <this repository> ~/yubikey-ssh
cd ~/yubikey-ssh
./install.sh                 # hooks the plugin into ~/.zshrc and ~/.p10k.zsh
exec zsh
scripts/setup-piv.sh         # once per YubiKey: PIN, key, certificate, public key
pbcopy < ~/.ssh/id_piv.pub   # add on GitHub as an "Authentication Key"
yk-add                       # enter the PIV PIN; key loaded for 4 hours
ssh -T git@github.com
```

Already have a PIV key in any slot (`9a`, `9c`, `9d`, `9e`, `82`–`95`) with a certificate? Skip `setup-piv.sh` and export
the public key yourself, see [docs/setup-yubikey.md](docs/setup-yubikey.md#6-export-the-ssh-public-key).

## Installation

### With install.sh (recommended)

```sh
./install.sh [--dry-run] [--no-p10k] [--yes]
```

It:

1. checks for macOS and Homebrew and offers to `brew install` missing packages,
2. backs up every file it changes (`<file>.yubikey-ssh.bak.<timestamp>`),
3. adds this block to the end of `~/.zshrc` (or updates it if present):
   ```sh
   # >>> yubikey-ssh >>>
   source "/path/to/yubikey-ssh/yubikey-ssh.plugin.zsh"
   # <<< yubikey-ssh <<<
   ```
4. adds `yubikey  # yubikey-ssh` to `POWERLEVEL9K_RIGHT_PROMPT_ELEMENTS` in `~/.p10k.zsh`,
5. **warns** (never edits) about things that conflict: the oh-my-zsh `ssh-agent` plugin,
   other `ssh-agent` startups, and hand-written YubiKey code.

Running it again is safe. `--dry-run` shows what would change.

### Manually

Add to the end of `~/.zshrc`:

```sh
source /path/to/yubikey-ssh/yubikey-ssh.plugin.zsh
```

and add `yubikey` to `POWERLEVEL9K_RIGHT_PROMPT_ELEMENTS` in `~/.p10k.zsh`.

### As an oh-my-zsh plugin

```sh
git clone <this repository> "${ZSH_CUSTOM:-$HOME/.oh-my-zsh/custom}/plugins/yubikey-ssh"
```

Add `yubikey-ssh` to `plugins=(...)` and **remove `ssh-agent`** from it. zinit and
antidote load `yubikey-ssh.plugin.zsh` the same way.

## Commands

| Command | What it does |
|---|---|
| `yk-add [lifetime]` | Load the YubiKey key into the agent (asks for the PIN). Default lifetime `4h`; accepts `90`, `30m`, `4h`, `1h30m`, `2d`, `1w`. |
| `yk-remove` | Unload the key now. The next `yk-add` asks for the PIN again. |
| `yk-reload [lifetime]` | Unload, then load with a fresh timer. Use after re-plugging the YubiKey. |
| `yk-status` | `loaded, 3h 52m left (until 21:47)`, `loaded, no time limit recorded` or `not loaded`. |
| `yk-doctor` | Read-only checks of packages, agent, allowlist, conflicts, public key, YubiKey slot and prompt. |

## Configuration

Set these in `~/.zshrc` **before** the plugin is sourced. All are optional.

| Variable | Default | Purpose |
|---|---|---|
| `YK_SSH_PREFIX` | `$HOMEBREW_PREFIX`, else `/opt/homebrew` or `/usr/local` | Homebrew prefix |
| `YK_SSH_PKCS11_LIB` | `$YK_SSH_PREFIX/lib/libykcs11.dylib` | PKCS#11 library |
| `YK_SSH_AGENT_SOCK` | `~/.ssh/agent.sock` | Agent socket |
| `YK_SSH_LIFETIME` | `4h` | Default lifetime for `yk-add` |
| `YK_SSH_PUBKEY` | `~/.ssh/id_piv.pub` | Public key; `yk-status` uses its fingerprint |
| `YK_SSH_SLOT` | `9a` | PIV slot `yk-doctor` checks; `export` it and `setup-piv.sh` uses it as its default slot too |
| `YK_SSH_STATE_DIR` | `${XDG_STATE_HOME:-~/.local/state}/yubikey-ssh` | Where the expiry time is kept |
| `YK_SSH_MANAGE_AGENT` | `1` | `0` = don't start or select an agent; just provide commands and prompt |
| `YK_SSH_LOW_SECONDS` | `900` | Prompt segment turns red below this |

Prompt colours default to green (70) and red (160). Override them with the usual
Powerlevel10k variables, set **in `~/.p10k.zsh`** (it unsets `POWERLEVEL9K_*` set elsewhere), e.g.
`POWERLEVEL9K_YUBIKEY_OK_FOREGROUND=70`, `POWERLEVEL9K_YUBIKEY_LOW_FOREGROUND=160`,
`POWERLEVEL9K_YUBIKEY_VISUAL_IDENTIFIER_EXPANSION='🔑'`. To show it only while typing
certain commands: `POWERLEVEL9K_YUBIKEY_SHOW_ON_COMMAND='ssh|git|scp|rsync|sftp'`.

## Migrating from a hand-written setup

If you set this up by hand before (an `ssh-agent -P ...` line, `yk-*` aliases, a
`prompt_yubikey` function), `install.sh` and `yk-doctor` list those lines as
`file:line`. Remove them, keep the installed block, then `exec zsh`. If an old agent
is still running on the same socket without the Cellar allowlist, stop it
(`pkill -f "ssh-agent -a $HOME/.ssh/agent.sock"`) and open a new terminal.

## Uninstall

```sh
./uninstall.sh [--dry-run]
```

Removes the `~/.zshrc` block, the marked `~/.p10k.zsh` line and the state directory
(with backups). The agent keeps running until you stop it or log out.

## FAQ

**Why PIV and not FIDO2 (`ed25519-sk`)?** FIDO2 keys are simpler to create but normally
need a touch for every single use; turning that off (`-O no-touch-required`) must also
be allowed by each server. PIV lets you choose: touch always, touch cached for ~15 s,
or never, and PIN once per agent session.

**Which algorithm?** `ECCP384` works everywhere. `ECCP256` and `RSA2048` too. Ed25519
needs firmware 5.7+ and recent OpenSSH/yubico-piv-tool over PKCS#11.

**Does the prompt know if I unplug the YubiKey?** No. It only reads the expiry time, so
it keeps counting down. `yk-status` asks the agent and is authoritative; after
re-plugging run `yk-reload`.

**Can I lock it when I step away?** `yk-remove`. Or a shorter default:
`YK_SSH_LIFETIME=1h`.

## Documentation

- [docs/setup-yubikey.md](docs/setup-yubikey.md) – the one-time YubiKey setup, by hand
- [docs/how-it-works.md](docs/how-it-works.md) – agent, allowlist, expiry, prompt
- [docs/troubleshooting.md](docs/troubleshooting.md) – known errors and fixes

## Development

```sh
make lint   # zsh -n, bash -n, shellcheck (if installed)
make test   # tests run against a temporary $HOME with stub binaries
```

## License

[MIT](LICENSE)
