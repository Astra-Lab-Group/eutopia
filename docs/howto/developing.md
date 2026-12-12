# Developing

English | [中文](developing.zh.md)

Build, test and pin a module while iterating on it. This is a how-to: it
assumes a checkout and a Guix installation, and it does not explain why the
constraints exist — [Distribution](../explanation/distribution.md) does that.

## Scope

The commands below work on a checkout of this repository. They do not describe
how to add a module (that is a package definition plus a channel bump), nor how
to run a deployed instance.

## Enter the environment

```sh
guix shell -L . -m manifest.scm
```

The manifest carries the development environment — Guile, the build tools, and
the libraries this project uses. Nothing is installed into the host.

## Run the checks

```sh
make check
```

`make check` runs two things:

| Check | Fails when |
|:--|:--|
| `scripts/verify-pairing.py` | one side of a bilingual pair was edited without the other |
| `make lint` | a document or a package definition breaks its own rule |

## Edit a bilingual document

Every `foo.md` has a `foo.zh.md` and a `foo.i18n.yaml`. The record holds, per
heading position, the hash of each side's prose.

```sh
# edit both sides, then
python3 scripts/verify-pairing.py --write
python3 scripts/verify-pairing.py         # must report OK
```

`--write` records the new hashes; it is not a way to silence a failure. A check
that passes because the record was rewritten without reading the other side is
the same defect as no check at all.

## Test one module at another commit

```sh
guix build --with-commit=eutopia-kernel=<sha> -f guix.scm
```

The channel is untouched. This is the only sanctioned way to run a local or
alternative source; see the rule it protects in [Distribution](../explanation/distribution.md).

## Common failures

| Symptom | Cause | Fix |
|:--|:--|:--|
| `verify-pairing.py` reports a section missing on one side | a heading was added or removed on one side only | add or remove it on the other side, then `--write` |
| `guix build` rebuilds everything | the source hash changed | expected: a different commit is a different store path |
| a module loads from an unexpected place | something set `GUILE_LOAD_PATH` outside `guix shell` | run inside the shell, do not export load paths by hand |
| a constructor or accessor reports `Wrong type to apply: #<syntax-transformer …>` | a file that imports it was compiled before that name existed; freshness is per file, so editing a module recompiles nothing that imports it | delete **that importer's** `.go` under `~/.cache/guile/ccache/` and run again |
