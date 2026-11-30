# PLAN

Open work in priority order. Completed items retire to docs/PLAN_LOG.md; background lives in docs/plan_context/.

## Active


- [x] Make Mechatron Prime CI build rm_safe: every push failed at stage target-manifest because `.mechatron-prime/targets` was missing; add the manifest and the canonical badge, push, and confirm PASSING (inbox 2026-11-29). Run for 9c7476a: success on all three targets; badge PASSING. (done 2026-11-29 21:55 EST; commit 9c7476a)

- [x] Protected paths and immutable files are refused even with -f; -f no longer moves them to the Trash (Peter 2026-11-29, from a side agent's finding). Both implementations. (done 2026-11-29 22:17 EST)
- [x] Add an `unlink` shadow that follows the same rules as rm (Peter 2026-11-29): one non-directory operand, routed through the rm shim; packaged, documented, tested. (done 2026-11-29 22:23 EST)
- [x] Should a flag (`--force --confirm`, or `--force`) or a variable move protected paths to the Trash without a prompt? Answer: no new override (Peter, 2026-11-30, taking the recommendation): plain rm rejects --confirm, macOS rm has no long options, and long-option scripts type --force. Protected paths stay three-tier: refused, confirmed at a terminal, or OBLITERATE=1 (permanent); routine maintenance areas leave the protected list instead. (done 2026-11-30 01:01 EST)
- [x] Narrow protection: entries inside /var/cache, /var/log and /var/tmp go to the Trash like anything else (the directories themselves, /var/lib, /etc, /usr and /nix/store stay protected); protect macOS's /private/etc and /private/var aliases, which lexical matching missed; the -f refusal names the real ways out; RM_SAFE_SYSTEM_ROOT test seam so all of it is tested on fixtures. Both implementations. (done 2026-11-30 01:08 EST)
- [ ] Add a cross-platform (macOS, Linux) empty-trash command so agents never rm the Trash (Peter 2026-11-29, via the orchestrator): home and volume Trashes, logged targets, --dry-run, optional --older-than, no symlink following, fixture-only tests; docs say agents ask Peter before running it.

## Decisions for Peter

- [x] Should `unlink` join the safe-trash surface? Answer: yes; it follows the same rules as rm (Peter, 2026-11-29). (done 2026-11-29 22:12 EST)
- [x] How should bin/rm-safe (1630 code lines) and bin/rm-safe.bash (1521) meet the 500-line limit? Answer: for now, a single-file exception (Peter, 2026-11-29): each stays one installable executable the rm shim can exec or copy; commits that touch them set the line-limit bypass. (done 2026-11-29 22:12 EST)

## Follow-ups

- [x] The packaged Nix `rm` (flake.nix wrapProgram) was a makeWrapper script without the `# rm override shim:` header, so on a host that puts the package's rm on PATH the dotfiles agent hook blocked every plain rm. The wrapper now carries the header, the package's install check enforces it, and checks.package joins the push gate. (done 2026-11-29 21:47 EST; commit 8149560)

- [x] `sha256_hex_short` shelled out only to `shasum`, which is absent in the nix sandbox (coreutils provides `sha256sum`), so long-path fragments were all named "unhashed". Both implementations now try sha256sum first; the missing-tool test guards (env PATH=… command -v, which can never succeed) now use type -P. (done 2026-11-29 21:57 EST)
- [x] `bin/rm` dispatches to the luajit impl on `command -v luajit` alone; does that need an explicit test? Answer: it already has one. rm_override_test Test 1 dispatches to rm-safe with a stub luajit that does nothing (so presence alone decides), Test 5 falls back to rm-safe.bash with no luajit, and fs_shim_test runs rm-safe under a bare luajit end to end. (done 2026-11-29 21:58 EST)

## Recently completed

