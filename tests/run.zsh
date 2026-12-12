#!/usr/bin/env zsh
# Run every tests/test_*.zsh in a clean zsh; exit non-zero if any fails.
emulate -L zsh
cd "${0:A:h}/.." || exit 1

local -i failed=0
local t
for t in tests/test_*.zsh(N); do
  print -r -- "== $t"
  if ! zsh -f "$t"; then
    (( failed++ ))
    print -r -- "!! $t failed"
  fi
done

if (( failed )); then
  print -r -- "FAILED: $failed test file(s)"
  exit 1
fi
print -r -- "All tests passed"
