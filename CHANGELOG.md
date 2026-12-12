# Changelog

All notable changes to this project are documented here.
The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project follows [Semantic Versioning](https://semver.org/).

## [Unreleased]

### Added

- `scripts/setup-piv.sh`: choose the PIV slot with `--slot <slot>` (9a, 9c, 9d, 9e,
  82-95) or an interactive prompt; the key, certificate, export and public key
  comment follow the chosen slot.
- `YK_SSH_SLOT` (default `9a`): PIV slot `yk-doctor` checks and `setup-piv.sh`
  defaults to.

### Fixed

- `scripts/setup-piv.sh`: writing the public key failed with
  `unsupported pubkey type 1087` for Ed25519 keys (`ssh-keygen -i -m PKCS8`
  cannot convert them). The slot key is now identified by its ykcs11 label,
  which works for every algorithm.

## [0.1.0]

### Added

- `yubikey-ssh.plugin.zsh`: shared `ssh-agent` with a PKCS#11 allowlist that covers
  Homebrew's Cellar path; `yk-add`, `yk-remove`, `yk-reload`, `yk-status`,
  `yk-doctor`; Powerlevel10k `yubikey` segment.
- `install.sh` / `uninstall.sh` with backups, marker blocks, `--dry-run`.
- `scripts/setup-piv.sh`: guided YubiKey PIV setup.
- Documentation, tests, CI.
