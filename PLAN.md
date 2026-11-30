# PLAN

Open work in priority order. Completed items retire to docs/PLAN_LOG.md; background lives in docs/plan_context/.

## Active

- [x] With RM_SAFE_NOTICE=1 (set by bin/rm), report outright deletions (inside the temp directory, already in the Trash) on stderr in both implementations, alongside the Trash-move line; direct rm-safe calls stay quiet (inbox 2026-11-29, Peter). (done 2026-11-29 21:23 EST; commit cacde61)
- [x] Guard bin/rm's `# rm override shim:` header (first KiB) with a test; the dotfiles agent hook identifies the shim by it (inbox 2026-11-29). (done 2026-11-29 21:23 EST; commit cacde61)
- [x] Split rm-safe_test (564 code lines) so each suite stays under 500; the outright-deletion and notice tests became rm-safe_zones_test. (done 2026-11-29 21:23 EST; commit ef0257b)
- [ ] Stop the outright-delete Trash zone from bypassing protection: `rm -r` of Trash/files, Trash/info or Trash/rm-safe-log permanently deletes the whole Trash or the undo log with no prompt and exit 0, in both implementations (found 2026-11-29; regression from the Trash-zone change).
- [ ] Exit non-zero when a protected path is refused (the LuaJIT implementation exits 0 today) and stop rm-safe.bash crashing on `REPLY: unbound variable` when no tty can answer a prompt (inbox 2026-10-13; crash found 2026-11-29).
- [ ] Accept the GNU rm long options callers pass (`--one-file-system`, `--preserve-root[=all]`) without weakening them, and name an unrecognized long option correctly instead of `--` (inbox 2026-10-13; build-budget scratch cleanup fails on it).

## Decisions for Peter

- [ ] Decide whether `unlink` should join the safe-trash surface.
- [ ] Decide how to bring bin/rm-safe (1318 code lines) and bin/rm-safe.bash (1239) under the 500-line limit while each stays one installable executable the rm shim can exec (e.g. a build step that bundles modules), or record the single-file bypass with its reason.

## Follow-ups

- [ ] `sha256_hex_short` shells out to `shasum`, which is absent in the nix sandbox (coreutils provides `sha256sum`). Only reachable for paths whose encoded fragment name exceeds 200 chars, so it did not surface here, but it has the same silent-fallback shape as the old pb_encode bug.
- [ ] `bin/rm` dispatches to the luajit impl on `command -v luajit` alone. That is now correct (any luajit works), but it is worth an explicit test.

## Recently completed

- [x] Make concurrent trashing collision-free (inbox 2026-11-08, dotconfig): a stress test reproduced silent clobbering (31/32 payloads) and cross-device failures; replaced probe-then-move with O_EXCL .trashinfo reservation + no-replace rename + private cross-device staging; PID added to log fragment names. Mutation-checked. (2026-11-08 EST)
- [x] `--undo` restore uses the no-replace move with no pre-check (cross-device: copy-stage beside target); exclusive log fragments; private picker temp dir; tools invoked by path (immune to exported shell functions); bash posix mode (ln/ln -s) replaces BSD `mv -n`. Mutation-checked. (2026-11-08 EST)
- [x] Diagnose and stop the reported burst of `find` processes. `bin/find` selected `~/bin/find` (another command wrapper), which selected this shadow again; a re-entry marker, direct real-binary resolution, and an `rmdir` resolver repair break the loop. (2026-08-12 EDT)
- [x] Add a RED `truncate` guard, then require `--confirm` for shrinkage. The forecast reports current/requested/discarded bytes for absolute, relative, reference, rounding, and I/O-block forms; unproved expressions fail closed until confirmed. (2026-08-11 16:05 EDT)
- [x] Add a RED `dd` guard, then require `--confirm` when `of=` names an existing regular, special, or directory/mount target. Report target type, resolved path, current regular-file size, transfer operands, and only honest bounds. (2026-08-11 16:04 EDT)
- [x] Commit the verified `dd --confirm` unit. (2026-08-11 16:04 EDT)
- [x] Commit the verified `find` recursion incident repair. (2026-08-12 11:27 EDT)
