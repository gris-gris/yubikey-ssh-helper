# Troubleshooting

Start with `yk-doctor`; it checks most of the below.

## `Could not add card ...: agent refused operation`

The agent will not load the PKCS#11 library. Causes, most likely first:

1. **`SSH_AUTH_SOCK` points at another agent.** `echo $SSH_AUTH_SOCK` should print
   `~/.ssh/agent.sock`. A path with `com.apple.launchd` is macOS's agent; a path like
   `~/.ssh/agent/s.*` is often the oh-my-zsh `ssh-agent` plugin. Remove the other
   setup and open a new terminal.
2. **The agent was started without the Cellar allowlist.** `ssh-agent` resolves the
   `lib/libykcs11.dylib` symlink to `Cellar/yubico-piv-tool/<ver>/lib/...` before
   checking `-P`. Check with `ps -o command= -p $(pgrep -f "ssh-agent -a")`; restart:
   `pkill -f "ssh-agent -a $HOME/.ssh/agent.sock"; exec zsh`.
3. **Wrong PIN.** `ykman piv info` shows the remaining tries.

To see the real reason, run an agent in the foreground:

```sh
/opt/homebrew/bin/ssh-agent -d -a /tmp/debug.sock -P '/opt/homebrew/lib/*,/opt/homebrew/Cellar/*/lib/*'
# other terminal:
SSH_AUTH_SOCK=/tmp/debug.sock ssh-add -s /opt/homebrew/lib/libykcs11.dylib
```

## oh-my-zsh `ssh-agent` plugin conflict

It starts its own agent without `-P` and exports its socket. Remove `ssh-agent` from
`plugins=(...)`, stop that agent, delete `~/.ssh/environment-*`, open a new terminal.

## Powerlevel10k: "Console output during zsh initialization detected"

Something printed while `.zshrc` ran, even from a first `precmd` hook. The plugin
prints nothing; use the prompt segment or run `yk-status` yourself. Don't call
`yk-status` from `.zshrc`.

## GitHub: "Key is invalid. You must supply a key in OpenSSH public key format"

You pasted more than one line. `ssh-keygen -D ... -e` lists every key the YubiKey
exposes, including an attestation key (often `ssh-rsa`). Paste only your PIV slot's key:
`cat ~/.ssh/id_piv.pub` must be exactly one line. See
[setup-yubikey.md](setup-yubikey.md#6-export-the-ssh-public-key).

## The key doesn't show up at all

PIV keys without a certificate are invisible to PKCS#11. `ykman piv info` must show a
`Subject DN` under your slot (`9A` by default); create one with `ykman piv certificates generate`.

## PIN blocked

Three wrong PINs: `ykman piv access unblock-pin` (needs the PUK). Three wrong PUKs:
`ykman piv reset` erases all PIV keys and restores factory defaults; then redo the
setup and replace the public key everywhere.

## Certificate subject rejected or odd warnings

`C=` must be a two-letter ISO code (`C=DE`, not `C=EU`). Commas inside a value must be
escaped (`O=Example\, Inc.`). Regenerating the certificate does not change the key.

## Prompt shows time but SSH asks for the PIN / fails

The YubiKey was unplugged or the agent restarted; the prompt only reads the stored
expiry. Run `yk-status`, then `yk-reload`.
