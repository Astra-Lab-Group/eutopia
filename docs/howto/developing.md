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

`make check` runs three groups, and a change must satisfy all of them:

| Group | Fails when |
|:--|:--|
| `make docs` — pairing, contract, links, privacy | one side of a bilingual pair was edited without the other, a document or a package definition breaks its own rule, a relative link does not resolve, or a document names an internal host, a fleet domain or a credential path |
| `make impl` — the component contracts as Guile assertions | the implementation does not satisfy what the contracts state |
| `make acceptance` — the components assembled and driven | each repository's own suite is green while the parts do not fit together |

`make docs` is green whenever the documents are consistent, independent of whether any
component is implemented. `make impl` fails while a component is unimplemented: that is the
suite doing its job, not a broken build.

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
| `Unbound variable:` a primitive that "should" exist, such as `string->utf8` | a VM primitive is visible to the compiler but not bound as a value, and the module you expected does not export it — `(ice-9 iconv)` exports `string->bytevector`, not `string->utf8` | use the exported procedure: `(string->bytevector s "UTF-8")`, with `(rnrs bytevectors)` for `bytevector-length` and `bytevector-u8-ref` |
