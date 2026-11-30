# PLAN

Open work in priority order. Completed items retire to docs/PLAN_LOG.md; background lives in docs/plan_context/.

## Active

- [x] With RM_SAFE_NOTICE=1 (set by bin/rm), report outright deletions (inside the temp directory, already in the Trash) on stderr in both implementations, alongside the Trash-move line; direct rm-safe calls stay quiet (inbox 2026-11-29, Peter). (done 2026-11-29 21:23 EST; commit cacde61)
- [x] Guard bin/rm's `# rm override shim:` header (first KiB) with a test; the dotfiles agent hook identifies the shim by it (inbox 2026-11-29). (done 2026-11-29 21:23 EST; commit cacde61)
- [x] Split rm-safe_test (564 code lines) so each suite stays under 500; the outright-deletion and notice tests became rm-safe_zones_test. (done 2026-11-29 21:23 EST; commit ef0257b)
- [x] Stop the outright-delete Trash zone from bypassing protection: `rm -r` of Trash/files, Trash/info or Trash/rm-safe-log permanently deleted the whole Trash or the undo log with no prompt and exit 0, in both implementations (found 2026-11-29; regression from the Trash-zone change). (done 2026-11-29 21:31 EST; commit 95833ed)
- [x] Exit non-zero when a protected path is refused (the LuaJIT implementation exited 0) and stop rm-safe.bash aborting on `REPLY: unbound variable` when no tty can answer a prompt (inbox 2026-10-13; abort found 2026-11-29). (done 2026-11-29 21:31 EST; commit 95833ed)
- [x] Accept the GNU rm long options callers pass (`--one-file-system`, `--preserve-root[=all]`) without weakening them, and name an unrecognized long option correctly instead of `--` (inbox 2026-10-13). Also: "/" is refused even with -f, and --no-preserve-root is refused. (done 2026-11-29 21:42 EST; commit d86f56d)

- [x] Make Mechatron Prime CI build rm_safe: every push failed at stage target-manifest because `.mechatron-prime/targets` was missing; add the manifest and the canonical badge, push, and confirm PASSING (inbox 2026-11-29). Run for 9c7476a: success on all three targets; badge PASSING. (done 2026-11-29 21:55 EST; commit 9c7476a)

## Decisions for Peter

- [ ] Decide whether `unlink` should join the safe-trash surface.
- [ ] Decide how to bring bin/rm-safe (1629 code lines) and bin/rm-safe.bash (1521) under the 500-line limit while each stays one installable executable the rm shim can exec (e.g. a build step that bundles modules), or record the single-file bypass with its reason.

## Follow-ups

- [x] The packaged Nix `rm` (flake.nix wrapProgram) was a makeWrapper script without the `# rm override shim:` header, so on a host that puts the package's rm on PATH the dotfiles agent hook blocked every plain rm. The wrapper now carries the header, the package's install check enforces it, and checks.package joins the push gate. (done 2026-11-29 21:47 EST; commit 8149560)

- [x] `sha256_hex_short` shelled out only to `shasum`, which is absent in the nix sandbox (coreutils provides `sha256sum`), so long-path fragments were all named "unhashed". Both implementations now try sha256sum first; the missing-tool test guards (env PATH=… command -v, which can never succeed) now use type -P. (done 2026-11-29 21:57 EST)
- [ ] `bin/rm` dispatches to the luajit impl on `command -v luajit` alone. That is now correct (any luajit works), but it is worth an explicit test.

## Recently completed

- [x] `--undo` restore uses the no-replace move with no pre-check (cross-device: copy-stage beside target); exclusive log fragments; private picker temp dir; tools invoked by path (immune to exported shell functions); bash posix mode (ln/ln -s) replaces BSD `mv -n`. Mutation-checked. (2026-11-08 EST)
