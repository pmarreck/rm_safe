# PLAN

Open work in priority order. Completed items retire to docs/PLAN_LOG.md; background lives in docs/plan_context/.

## Active

- [x] Fix Ctrl+C cancellation and false-success tracking: LuaJIT decodes signal termination and aborts before fallback/logging; Bash traps deferred SIGINT; real foreground-PTY checks pass for both backends, completed moves, normal success and fallback; full Linux/macOS suites pass all six lanes, including Bash 3.2 and detached retention. (done 2026-12-02 16:15 EST; commit 30afc35)


- [x] Add a cross-platform (macOS, Linux) empty-trash command so agents never rm the Trash (Peter 2026-11-29, via the orchestrator): home and volume Trashes, logged targets, --dry-run, optional --older-than, no symlink following, fixture-only tests; docs say agents ask Peter before running it. (done 2026-11-30 01:12 EST)
- [x] May agents run empty-trash unprompted? Answer: no; agents run it only when Peter asks (Peter, 2026-11-30, via the orchestrator). The README's "ask first" wording stands, and the canonical agent brief says the same. (done 2026-11-30 13:22 EST)
- [x] Should rm-safe-log, which grows without bound (an earlier note measured 178 MB), be pruned? Answer: yes, with the Trash: log entries and the Trash entries they reference are discarded after 30 days, checked at most once a day by a process a normal rm-safe run forks; no daemon (Peter, 2026-11-30, via the orchestrator). (done 2026-11-30 13:34 EST)
- [x] empty-trash --match=GLOB (repeatable; the original name from .trashinfo, else the Trash name), so the 381 .llmsend-note.* copies can be emptied alone; and never treat rm-safe's own .rm-safe-* state at a Trash root (in-flight cross-device staging) as an entry (inbox 2026-11-30). (done 2026-11-30 13:40 EST)
- [x] Fix the macOS shim failures that run-all on m4max shows at 6bb14ae in both bash lanes (and GitHub's macOS job since 2026-11-08): rmdir shadow does not trash an empty directory; find shadow fails "terminal -delete" and "hid a failed safe deletion". Answer: not a product bug; those tests set only XDG_DATA_HOME, so on macOS the shims trashed fixtures into the real ~/.Trash and the assertions looked in the fixture XDG Trash. Both test libraries now default HOME and XDG_DATA_HOME to fixtures; on m4max the three fail at 7462c5b and pass with the fix (find_shim_test 15/15, run-all 6/6 lanes). (done 2026-11-30 14:45 EST)
- [x] Fix Bash protection through symlinked paths: canonical Trash and fixture system roots match resolved operands; retain CLI and zone contracts under a symlinked fixture root in every lane. Linux and macOS full suites and Nix checks pass; GitHub macOS/Ubuntu and Mechatron pass 3431936. (done 2026-11-30 15:34 EST; commit 3431936)
- [ ] Finish the ordinary-move storage latency investigation; size collection batches ordinary files and skips retention size walks, with bounded subprocess checks and byte-sensitive filename coverage (context: docs/plan_context/trash-performance.md).
- [ ] Verify the first live retention run after it completes: EXPIRE log, daily stamp, no staging leftovers, and no entries newer than its cutoff touched (context: docs/plan_context/trash-performance.md).
- [x] Make the aarch64-darwin Nix checks build: the flake's bash-3.2.57 fails to link with the current Darwin clang (m4max and GitHub macos-latest), so checks.aarch64-darwin.tests and the GitHub macOS job never reach the tests. Answer: on macOS configure builds bash's bundled termcap, whose globals readline also defines, and clang's default -fno-common makes that a duplicate symbol; -fcommon fixes it. checks.aarch64-darwin.tests passes on m4max (the package already built). (done 2026-11-30 14:52 EST)
- [x] 30-day retention: once a day a normal rm-safe run forks `empty-trash --retention`, which expires Trash entries and log fragments older than RM_SAFE_RETENTION_DAYS (default 30), deleting through atomic renames into a private staging dir so it never races --undo; lock only dedupes; injectable clock; fixture-only tests (inbox 2026-11-30). Detached with every inherited descriptor closed; host volumes only under the account's own HOME; RM_SAFE_NOW refused without forged volume sources. (done 2026-11-30 14:21 EST)

- [x] RM_SAFE_NOTICE=0 lets a caller mute the rm shim's outcome notices (tiffz request for the owner, 2026-11-30; their silent-stderr tests broke); errors, refusals and the OBLITERATE warning still print. Commit 367e84c. (done 2026-11-30 15:00 EST)
- [x] Publish a browser demo of a manual Trash move, log inspection and undo from a shared README example. Verify the public page and preserve existing log readers. (impact: 5, exposure: 5, upfront: 4, carrying: 2, id: 01a293cbd92a71b8b686c3b76b189de0, done: 2026-12-20T09:37:55.454301040-05:00)
- [x] Migrate both interactive README URLs to Elm with the real Lua command path, editable samples, responsive Trash inspector and browser checks. (impact: 5, exposure: 10, upfront: 6, carrying: 3, id: 01a294e98d557b659757ddd9e93a607d, done: 2026-12-20T15:14:40.031099475-05:00)

## Decisions for Peter


## Follow-ups

- [ ] Review held inbox suggestions for link-count selection, original-path filtering, streamed dry-run feedback and machine-readable output; owner: rm_safe; blocker: your explicit inbox hold; next action: reconcile the two forwarded suggestion notes when you release the hold; tracking cleanup is already delivered in 7b34bc9.
- [ ] Reconcile the four held cleanup-status notes with the existing storage investigation; owner: rm_safe; blocker: your explicit inbox hold; next action: retain the final verified 372-target completion as superseding the earlier stalled collectors, with no further copy cleanup.


## Recently completed

