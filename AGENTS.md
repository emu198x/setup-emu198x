# setup-emu198x

The GitHub Action that installs Emu198x machines on a runner and stages
their ROMs. See [`../AGENTS.md`](../AGENTS.md) for the Emu198x org container
and [`../../AGENTS.md`](../../AGENTS.md) for umbrella context and
cross-project rules. User-facing overview is in [`README.md`](README.md).

## What this is

A composite action: `action.yml` calls `setup.sh install`, then
`setup.sh roms`. `known-roms.tsv` lists the official ROM images the action
recognises. Nothing here emulates; the emulators are `emu198x/emu198x`.

## Working here

- **No ROM enters this repository, its CI or its logs.** It is public. The
  tests run a snapshot that never calls the ROM against 16 KB of zeros.
- `known-roms.tsv` holds hashes of unmodified official images only. Add a
  row from a set whose provenance is known, never from a patched or
  replacement ROM.
- The action is its own test. `ci.yml` installs with `uses: ./` on every
  runner type and runs the fixture. A change to `setup.sh` is not checked
  until that has run.
- Every check that can refuse something has a control proving it refuses: a
  wrong digest, an unofficial ROM under `require-known-roms`, and a run with
  no ROM staged must each fail.
- Run `shellcheck setup.sh` and `actionlint` before pushing.
- Inputs only gain defaults that keep existing callers unchanged. Changing
  what an input means, or removing one, is a new major version.
- `main` is protected: changes arrive by pull request and merge by rebase.
  Pull requests run the Linux jobs; a push to `main` runs every runner type,
  and a release waits for that run to pass.
- Callers pin `@v1`, a moving tag. Merging to `main` releases: once CI
  passes there, `release.yml` tags the next `vX.Y.Z` and moves `v1` to it.
  `feat` is a minor version; `fix`, `perf`, `revert` and `refactor` a patch;
  other types release nothing. Never move a `vX.Y.Z` tag.
- When Emu198x changes its release archive names, its checksum files or
  where it looks for ROMs, this action changes with it.
