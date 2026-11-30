# PLAN log

Completed PLAN.md items retired by plan-retire, oldest retirement first.

## Retired 2026-11-29

- [x] [Active] Add a RED integration case for a shadowed `rmdir`; it proves the empty Trash move and non-empty rejection. (2026-08-11 13:06 EDT)
- [x] [Active] Implement and package the `rmdir` shadow with fail-closed safe-implementation selection; unsupported rmdir-specific options cannot broaden the operation. (2026-08-11 13:06 EDT)
- [x] [Active] Update installation and file documentation, annotate new paths, and run the full local matrix plus sealed Nix check and package smoke. (2026-08-11 13:08 EDT)
- [x] [Active] Audit remaining destructive command surfaces. Priority paths are `unlink`, `find -delete`, the current `rm` system fallback, `shred`/`gshred`, `truncate`, `dd`, `rsync --delete`, and Git cleanup commands. Shadows cannot cover shell redirections, absolute paths, interpreter APIs, or direct syscalls. (2026-08-11 13:10 EDT)
- [x] [Active] Select the protection boundary with Peter: humans get command shadows; `rm` fails closed; `find` emulates only one terminal `-delete` with simple implicit-AND predicates; interpreter and syscall paths remain outside this layer. (2026-08-11 15:20 EDT)
- [x] [Active] Scope the next safeguards with Peter: leave `shred`/`gshred`, `rsync --delete`, and Git cleanup out of scope; treat human command-line protection as a first-class goal rather than relying only on agent gates. (2026-08-11 13:43 EDT)
- [x] [Active] Specify and reproduce `find -delete` semantics: one terminal action plus implicit-AND predicates only, then a null-delimited depth-first stream consumed by the appropriate safe shadow. (2026-08-11 15:28 EDT)
- [x] [Active] Add a RED fail-closed `rm` case, then remove its system-rm fallback. A copied shim without either safe implementation leaves its target untouched even when `REAL_RM` is configured. (2026-08-11 15:21 EDT)
- [x] [Active] Commit the verified rmdir unit after the audit decision. (`53de1ef`, 2026-08-11 15:21 EDT)
- [x] [Consumed lfs API surface (verified against 45d28f9)] Reconcile repo state: detached HEAD `fab9134`, 3 commits behind; fast-forwarded `yolo` to `45d28f9` (2026-07-24 21:44 EST)
- [x] [Consumed lfs API surface (verified against 45d28f9)] Witness RED under both a poisoned-`require` harness and a genuinely bare luajit (2026-07-24 21:47 EST)
- [x] [Consumed lfs API surface (verified against 45d28f9)] `bin/test/fs_shim_test`: static + differential-vs-lfs + end-to-end no-lfs controls (2026-07-24 22:00 EST)
- [x] [Consumed lfs API surface (verified against 45d28f9)] FFI shim implemented inline in `bin/rm-safe`; all 10 call sites rewritten (2026-07-24 21:55 EST)
- [x] [Consumed lfs API surface (verified against 45d28f9)] Mutation battery: 7/7 semantic corruptions killed on Linux, Darwin dirent offset killed on macOS (2026-07-24 22:10 EST)
- [x] [Consumed lfs API surface (verified against 45d28f9)] Wire the new suite into `run-all`, `--test`, and the flake check; drop the `require("lfs")` gate that silently skipped the luajit lane (2026-07-24 22:03 EST)
- [x] [Consumed lfs API surface (verified against 45d28f9)] macOS verification on peters-macbook-pro-m4-max (arm64): 5 lanes / 0 failed, incl. bash-3.2 lane 9/9 (2026-07-24 22:12 EST)
- [x] [Consumed lfs API surface (verified against 45d28f9)] `flake.nix`: package uses bare `pkgs.luajit`; lfs kept ONLY as the test oracle (2026-07-24 22:02 EST)
- [x] [Consumed lfs API surface (verified against 45d28f9)] README / CODE_MINIMAP / dirtree updated (2026-07-24 22:15 EST)
- [x] [Found and fixed en route (separate commits)] `pb_encode` fallback returned the raw path when `printable-binary` was absent, so fragment names kept their slashes, the write failed silently, and **`--undo` could never restore anything**. `printable-binary` is not a documented dependency, so this was the default experience for most installs. Both impls fixed + regression test. This was why `checks.tests` was red in the sealed sandbox. (2026-07-24 22:05 EST)
- [x] [Found and fixed en route (separate commits)] `rm_override_test` built its no-luajit PATH by dropping whole directories, which on NixOS also dropped `bash`, so the shim never ran and 2 assertions failed for unrelated reasons. Symlink-overlay instead; also stopped its cleanup trap using a bare `rm`. (2026-07-24 22:08 EST)

### Prose notes retired 2026-11-29 (verbatim, from the legacy PLAN.md)

- [x] [Active] Goal: protect ordinary `rmdir` invocations with an installable shadow that moves empty directories to Trash, while retaining `rmdir`'s non-recursive safety contract. Done when the package installs the shadow, documentation tells users to put it on `PATH`, and an integration test proves it intercepts an empty directory without accepting a non-empty one.
- [x] [Active] Found in the full gate: an inherited Bash `find` function could hide log fragments after `HOME` isolation, breaking Bash `--undo`. Executable-path resolvers and hostile-function regressions now keep that ambient shell state out of the Bash implementation and `rmdir` shadow. (2026-08-11 13:06 EDT)
- [x] [Active] Goal (done): remove the `luafilesystem` (lfs) dependency from `bin/rm-safe` so the LuaJIT implementation runs under ANY luajit. Design notes and the consumed lfs API table moved to docs/plan_context/lfs-ffi-shim.md.
- [x] [Recently completed] Implement the approved `find -delete` subset with a NUL-delimited sink that dispatches files/symlinks to `rm-safe` and directories to `rmdir`. Reject Boolean expressions and duplicate or non-terminal `-delete` actions before invoking the real `find`; distinguish literal predicate arguments from the deletion action. (2026-08-11 15:33 EDT)
- [x] [Recently completed] Commit the verified fail-closed `rm` and `find -delete` unit. (2026-08-11 15:33 EDT)
- [x] [Recently completed] Commit the verified `truncate --confirm` unit. (2026-08-11 15:52 EDT)
- [x] [Recently completed] Add a RED `truncate` guard, then require `--confirm` for shrinkage. The forecast reports current/requested/discarded bytes for absolute, relative, reference, rounding, and I/O-block forms; unproved expressions fail closed until confirmed. (2026-08-11 16:05 EDT)
- [x] [Recently completed] Add a RED `dd` guard, then require `--confirm` when `of=` names an existing regular, special, or directory/mount target. Report target type, resolved path, current regular-file size, transfer operands, and only honest bounds. (2026-08-11 16:04 EDT)
- [x] [Recently completed] Commit the verified `dd --confirm` unit. (2026-08-11 16:04 EDT)
- [x] [Recently completed] Diagnose and stop the reported burst of `find` processes. `bin/find` selected `~/bin/find` (another command wrapper), which selected this shadow again; a re-entry marker, direct real-binary resolution, and an `rmdir` resolver repair break the loop. (2026-08-12 EDT)
- [x] [Recently completed] Make concurrent trashing collision-free (inbox 2026-11-08, dotconfig): a stress test reproduced silent clobbering (31/32 payloads) and cross-device failures; replaced probe-then-move with O_EXCL .trashinfo reservation + no-replace rename + private cross-device staging; PID added to log fragment names. Mutation-checked. (2026-11-08 EST)
- [x] [Recently completed] Commit the verified `find` recursion incident repair. (2026-08-12 11:27 EDT)
- [x] [Recently completed] `--undo` restore uses the no-replace move with no pre-check (cross-device: copy-stage beside target); exclusive log fragments; private picker temp dir; tools invoked by path (immune to exported shell functions); bash posix mode (ln/ln -s) replaces BSD `mv -n`. Mutation-checked. (2026-11-08 EST)
- [x] [Active] With RM_SAFE_NOTICE=1 (set by bin/rm), report outright deletions (inside the temp directory, already in the Trash) on stderr in both implementations, alongside the Trash-move line; direct rm-safe calls stay quiet (inbox 2026-11-29, Peter). (done 2026-11-29 21:23 EST; commit cacde61)
- [x] [Active] Guard bin/rm's `# rm override shim:` header (first KiB) with a test; the dotfiles agent hook identifies the shim by it (inbox 2026-11-29). (done 2026-11-29 21:23 EST; commit cacde61)
- [x] [Active] Split rm-safe_test (564 code lines) so each suite stays under 500; the outright-deletion and notice tests became rm-safe_zones_test. (done 2026-11-29 21:23 EST; commit ef0257b)
- [x] [Active] Stop the outright-delete Trash zone from bypassing protection: `rm -r` of Trash/files, Trash/info or Trash/rm-safe-log permanently deleted the whole Trash or the undo log with no prompt and exit 0, in both implementations (found 2026-11-29; regression from the Trash-zone change). (done 2026-11-29 21:31 EST; commit 95833ed)

## Retired 2026-11-30

- [x] [Active] Exit non-zero when a protected path is refused (the LuaJIT implementation exited 0) and stop rm-safe.bash aborting on `REPLY: unbound variable` when no tty can answer a prompt (inbox 2026-10-13; abort found 2026-11-29). (done 2026-11-29 21:31 EST; commit 95833ed)
- [x] [Active] Accept the GNU rm long options callers pass (`--one-file-system`, `--preserve-root[=all]`) without weakening them, and name an unrecognized long option correctly instead of `--` (inbox 2026-10-13). Also: "/" is refused even with -f, and --no-preserve-root is refused. (done 2026-11-29 21:42 EST; commit d86f56d)
- [x] [Follow-ups] The packaged Nix `rm` (flake.nix wrapProgram) was a makeWrapper script without the `# rm override shim:` header, so on a host that puts the package's rm on PATH the dotfiles agent hook blocked every plain rm. The wrapper now carries the header, the package's install check enforces it, and checks.package joins the push gate. (done 2026-11-29 21:47 EST; commit 8149560)
- [x] [Active] Make Mechatron Prime CI build rm_safe: every push failed at stage target-manifest because `.mechatron-prime/targets` was missing; add the manifest and the canonical badge, push, and confirm PASSING (inbox 2026-11-29). Run for 9c7476a: success on all three targets; badge PASSING. (done 2026-11-29 21:55 EST; commit 9c7476a)
- [x] [Follow-ups] `sha256_hex_short` shelled out only to `shasum`, which is absent in the nix sandbox (coreutils provides `sha256sum`), so long-path fragments were all named "unhashed". Both implementations now try sha256sum first; the missing-tool test guards (env PATH=… command -v, which can never succeed) now use type -P. (done 2026-11-29 21:57 EST)
- [x] [Follow-ups] `bin/rm` dispatches to the luajit impl on `command -v luajit` alone; does that need an explicit test? Answer: it already has one. rm_override_test Test 1 dispatches to rm-safe with a stub luajit that does nothing (so presence alone decides), Test 5 falls back to rm-safe.bash with no luajit, and fs_shim_test runs rm-safe under a bare luajit end to end. (done 2026-11-29 21:58 EST)
- [x] [Orchestrator backlog handoff 2026-11-30] rm_safe: drop-lfs FFI-shim fix (Peter's Option A, 2026-07-24). Skipped as already done: the shim, its witnessed-red regression, fs_shim_test and the Linux and macOS mutation battery were completed 2026-07-24 (entries above, verified against 45d28f9). (done 2026-11-30 14:08 EST)
- [x] [Orchestrator backlog handoff 2026-11-30] Split bin/test/rm_override_test (700 code lines) and rm-safe_test (672) under 500. Skipped as already done: they are now 203 and 319 code lines (split work through ef0257b, 2026-11-29). (done 2026-11-30 14:08 EST)
- [x] [Decisions for Peter] Should `unlink` join the safe-trash surface? Answer: yes; it follows the same rules as rm (Peter, 2026-11-29). (done 2026-11-29 22:12 EST)
