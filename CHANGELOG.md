# Changelog

All notable changes to this project are documented here.
The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project follows [Semantic Versioning](https://semver.org/).

## [Unreleased]

## [0.1.0]

### Added

- `yubikey-ssh.plugin.zsh`: shared `ssh-agent` with a PKCS#11 allowlist that covers
  Homebrew's Cellar path; `yk-add`, `yk-remove`, `yk-reload`, `yk-status`,
  `yk-doctor`; Powerlevel10k `yubikey` segment.
- `install.sh` / `uninstall.sh` with backups, marker blocks, `--dry-run`.
- `scripts/setup-piv.sh`: guided YubiKey PIV setup.
- Documentation, tests, CI.
