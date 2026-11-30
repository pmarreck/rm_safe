# PLAN

Open work in priority order. Completed items retire to docs/PLAN_LOG.md; background lives in docs/plan_context/.

## Active



- [x] Should a flag (`--force --confirm`, or `--force`) or a variable move protected paths to the Trash without a prompt? Answer: no new override (Peter, 2026-11-30, taking the recommendation): plain rm rejects --confirm, macOS rm has no long options, and long-option scripts type --force. Protected paths stay three-tier: refused, confirmed at a terminal, or OBLITERATE=1 (permanent); routine maintenance areas leave the protected list instead. (done 2026-11-30 01:01 EST)
- [x] Narrow protection: entries inside /var/cache, /var/log and /var/tmp go to the Trash like anything else (the directories themselves, /var/lib, /etc, /usr and /nix/store stay protected); protect macOS's /private/etc and /private/var aliases, which lexical matching missed; the -f refusal names the real ways out; RM_SAFE_SYSTEM_ROOT test seam so all of it is tested on fixtures. Both implementations. (done 2026-11-30 01:08 EST)
- [x] Add a cross-platform (macOS, Linux) empty-trash command so agents never rm the Trash (Peter 2026-11-29, via the orchestrator): home and volume Trashes, logged targets, --dry-run, optional --older-than, no symlink following, fixture-only tests; docs say agents ask Peter before running it. (done 2026-11-30 01:12 EST)
- [x] May agents run empty-trash unprompted? Answer: no; agents run it only when Peter asks (Peter, 2026-11-30, via the orchestrator). The README's "ask first" wording stands, and the canonical agent brief says the same. (done 2026-11-30 13:22 EST)
- [x] Should rm-safe-log, which grows without bound (an earlier note measured 178 MB), be pruned? Answer: yes, with the Trash: log entries and the Trash entries they reference are discarded after 30 days, checked at most once a day by a process a normal rm-safe run forks; no daemon (Peter, 2026-11-30, via the orchestrator). (done 2026-11-30 13:34 EST)
- [x] empty-trash --match=GLOB (repeatable; the original name from .trashinfo, else the Trash name), so the 381 .llmsend-note.* copies can be emptied alone; and never treat rm-safe's own .rm-safe-* state at a Trash root (in-flight cross-device staging) as an entry (inbox 2026-11-30). (done 2026-11-30 13:40 EST)
- [x] Fix the macOS shim failures that run-all on m4max shows at 6bb14ae in both bash lanes (and GitHub's macOS job since 2026-11-08): rmdir shadow does not trash an empty directory; find shadow fails "terminal -delete" and "hid a failed safe deletion". Answer: not a product bug; those tests set only XDG_DATA_HOME, so on macOS the shims trashed fixtures into the real ~/.Trash and the assertions looked in the fixture XDG Trash. Both test libraries now default HOME and XDG_DATA_HOME to fixtures; on m4max the three fail at 7462c5b and pass with the fix (find_shim_test 15/15, run-all 6/6 lanes). (done 2026-11-30 14:45 EST)
- [ ] Fix the bash implementation's symlinked-path parity bug that GitHub's macOS job (00e709f, first run to reach the tests) shows in the bash4 and bash32 lanes, with TMPDIR=/tmp/nix-shell.* and /tmp a symlink to /private/tmp: the protected-path classifier and Darwin /var protection fail (fixtures under RM_SAFE_SYSTEM_ROOT come back "trashed"), and rm-safe tries to move the fixture ~/.Trash itself ("protected refusal", "Trash directories deleted outright"). The LuaJIT lane passes, so the bash side likely fails to canonicalize RM_SAFE_SYSTEM_ROOT and the Trash base through symlinks. On m4max (fixtures under /var/folders, which resolves into protected /private/var) these passed by accident. Reproduce on m4max with TMPDIR under /tmp first.
- [ ] Large-Trash performance (~199K entries in the real Trash): agentconf measured 2.3 s to trash an empty file and 6 s for a small directory at 0a67398 (Hulk profiled it; report queued for handoff), and empty-trash's per-entry bash loop takes hours to collect (a dry run exceeded 55 minutes; the first live retention run started 14:10 on 2026-11-30). Profile and make both proportional to the work, not to the Trash size.
- [x] Make the aarch64-darwin Nix checks build: the flake's bash-3.2.57 fails to link with the current Darwin clang (m4max and GitHub macos-latest), so checks.aarch64-darwin.tests and the GitHub macOS job never reach the tests. Answer: on macOS configure builds bash's bundled termcap, whose globals readline also defines, and clang's default -fno-common makes that a duplicate symbol; -fcommon fixes it. checks.aarch64-darwin.tests passes on m4max (the package already built). (done 2026-11-30 14:52 EST)
- [x] 30-day retention: once a day a normal rm-safe run forks `empty-trash --retention`, which expires Trash entries and log fragments older than RM_SAFE_RETENTION_DAYS (default 30), deleting through atomic renames into a private staging dir so it never races --undo; lock only dedupes; injectable clock; fixture-only tests (inbox 2026-11-30). Detached with every inherited descriptor closed; host volumes only under the account's own HOME; RM_SAFE_NOW refused without forged volume sources. (done 2026-11-30 14:21 EST)

- [x] RM_SAFE_NOTICE=0 lets a caller mute the rm shim's outcome notices (tiffz request for the owner, 2026-11-30; their silent-stderr tests broke); errors, refusals and the OBLITERATE warning still print. Commit 367e84c. (done 2026-11-30 15:00 EST)

## Decisions for Peter


## Follow-ups



## Recently completed

