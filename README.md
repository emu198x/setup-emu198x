# setup-emu198x

A GitHub Action that installs [Emu198x](https://github.com/emu198x/emu198x)
emulators for 1980s home computers and consoles, puts them on the PATH, and
stages the ROMs they need. Use it to run what you have built, headless, and
check what it did.

```yaml
steps:
  - uses: actions/checkout@v7
  - uses: emu198x/setup-emu198x@v1
    with:
      machines: spectrum
      version: 0.53.3
      roms-dir: roms
  - run: emu198x-spectrum --script test.json
```

Each machine named in `machines` becomes an `emu198x-<machine>` command. The
action downloads the release built for the runner and checks it against a
SHA-256 digest.

It runs on GitHub's Linux, macOS and Windows runners, on x86-64 and, for
Linux and macOS, ARM64. The last release for Intel Macs is 0.71.0, so an Intel
runner needs `version` set to that or an older one.

## ROMs

Most machines need their system ROMs to start, and those are copyrighted.
**This action contains no ROMs and downloads none.** You supply your own, and
they stay out of your public repository.

### A folder you fill

`roms-dir` names a folder laid out as the emulators expect, for example
`sinclair-zx-spectrum-48k/48.rom` or `commodore-amiga/kick13.rom`. The action
copies it to where the emulators look. How the files get there is up to you.
One way is a private repository, checked out with a token kept in a secret:

```yaml
  - uses: actions/checkout@v7
    with:
      repository: your-name/your-private-roms
      token: ${{ secrets.ROMS_TOKEN }}
      path: roms
  - uses: emu198x/setup-emu198x@v1
    with:
      machines: spectrum amiga
      roms-dir: roms
```

This has no size limit, so it suits an Amiga Kickstart.

### A secret

A ROM of about 32 KB or less fits in a GitHub secret, base64-encoded. Larger
ones do not: a secret holds about 48 KB of text.

```yaml
  - uses: emu198x/setup-emu198x@v1
    with:
      machines: spectrum
      roms: |
        sinclair-zx-spectrum-48k/48.rom=${{ secrets.SPECTRUM_48K_ROM }}
```

### Pull requests from forks

GitHub gives a pull request from a fork no secrets. A `roms` line whose
secret is empty is skipped with a notice, and a checkout of a private
repository fails. Give jobs that need ROMs a condition, so they skip on
those pull requests:

```yaml
    if: github.event.pull_request.head.repo.fork != true
```

### Machines that need no ROM

Some need none, such as the NES. And a program that never calls the ROM can
run against a blank file of the right size: this action's own tests run a
Spectrum snapshot against 16 KB of zeros.

### Official ROMs

The action recognises the official ROM images for some machines by their
SHA-256, listed in [`known-roms.tsv`](known-roms.tsv). When a staged file sits
where one of those belongs and is not that image, the action warns, because
results may differ from the real machine. Set `require-known-roms: true` to
make that an error. A file the list does not cover is not judged.

## Inputs

| Input | Default | What it does |
|---|---|---|
| `machines` | required | The machines to install, separated by spaces. |
| `version` | `latest` | The release to install: `latest`, or a version such as `0.53.3`. |
| `sha256` | none | Digests the release archives must have, one `machine=digest` per line. |
| `roms-dir` | none | A folder of ROM images to stage. |
| `roms` | none | Small ROM images, one `path=base64` per line. |
| `require-known-roms` | `false` | Fail when a recognised ROM is not the official image. |
| `token` | the workflow's token | Reads the latest release when `version` is `latest`. |

## Outputs

| Output | What it holds |
|---|---|
| `version` | The release tag that was installed. |
| `path` | The folder holding the emulator binaries. |
| `roms` | The folder ROMs are staged in. |

## Licence

GPL-2.0-or-later, the same as Emu198x. See [`LICENSE`](LICENSE).
