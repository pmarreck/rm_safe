# PLAN

Open work in priority order. Completed items retire to docs/PLAN_LOG.md; background lives in docs/plan_context/.

## Active

- [x] Stop the outright-delete Trash zone from bypassing protection: `rm -r` of Trash/files, Trash/info or Trash/rm-safe-log permanently deleted the whole Trash or the undo log with no prompt and exit 0, in both implementations (found 2026-11-29; regression from the Trash-zone change). (done 2026-11-29 21:31 EST; commit 95833ed)
- [x] Exit non-zero when a protected path is refused (the LuaJIT implementation exited 0) and stop rm-safe.bash aborting on `REPLY: unbound variable` when no tty can answer a prompt (inbox 2026-10-13; abort found 2026-11-29). (done 2026-11-29 21:31 EST; commit 95833ed)
- [x] Accept the GNU rm long options callers pass (`--one-file-system`, `--preserve-root[=all]`) without weakening them, and name an unrecognized long option correctly instead of `--` (inbox 2026-10-13). Also: "/" is refused even with -f, and --no-preserve-root is refused. (done 2026-11-29 21:42 EST; commit d86f56d)

- [x] Make Mechatron Prime CI build rm_safe: every push failed at stage target-manifest because `.mechatron-prime/targets` was missing; add the manifest and the canonical badge, push, and confirm PASSING (inbox 2026-11-29). Run for 9c7476a: success on all three targets; badge PASSING. (done 2026-11-29 21:55 EST; commit 9c7476a)

- [x] Protected paths and immutable files are refused even with -f; -f no longer moves them to the Trash (Peter 2026-11-29, from a side agent's finding). Both implementations. (done 2026-11-29 22:17 EST)
- [ ] Add an `unlink` shadow that follows the same rules as rm (Peter 2026-11-29): one non-directory operand, routed through the rm shim; packaged, documented, tested.

## Decisions for Peter

- [x] Should `unlink` join the safe-trash surface? Answer: yes; it follows the same rules as rm (Peter, 2026-11-29). (done 2026-11-29 22:12 EST)
- [x] How should bin/rm-safe (1630 code lines) and bin/rm-safe.bash (1521) meet the 500-line limit? Answer: for now, a single-file exception (Peter, 2026-11-29): each stays one installable executable the rm shim can exec or copy; commits that touch them set the line-limit bypass. (done 2026-11-29 22:12 EST)

## Follow-ups

- [x] The packaged Nix `rm` (flake.nix wrapProgram) was a makeWrapper script without the `# rm override shim:` header, so on a host that puts the package's rm on PATH the dotfiles agent hook blocked every plain rm. The wrapper now carries the header, the package's install check enforces it, and checks.package joins the push gate. (done 2026-11-29 21:47 EST; commit 8149560)

- [x] `sha256_hex_short` shelled out only to `shasum`, which is absent in the nix sandbox (coreutils provides `sha256sum`), so long-path fragments were all named "unhashed". Both implementations now try sha256sum first; the missing-tool test guards (env PATH=… command -v, which can never succeed) now use type -P. (done 2026-11-29 21:57 EST)
- [x] `bin/rm` dispatches to the luajit impl on `command -v luajit` alone; does that need an explicit test? Answer: it already has one. rm_override_test Test 1 dispatches to rm-safe with a stub luajit that does nothing (so presence alone decides), Test 5 falls back to rm-safe.bash with no luajit, and fs_shim_test runs rm-safe under a bare luajit end to end. (done 2026-11-29 21:58 EST)

## Recently completed

