# PLAN

Open work in priority order. Completed items retire to docs/PLAN_LOG.md; background lives in docs/plan_context/.

## Active



- [x] Protected paths and immutable files are refused even with -f; -f no longer moves them to the Trash (Peter 2026-11-29, from a side agent's finding). Both implementations. (done 2026-11-29 22:17 EST)
- [x] Add an `unlink` shadow that follows the same rules as rm (Peter 2026-11-29): one non-directory operand, routed through the rm shim; packaged, documented, tested. (done 2026-11-29 22:23 EST)
- [x] Should a flag (`--force --confirm`, or `--force`) or a variable move protected paths to the Trash without a prompt? Answer: no new override (Peter, 2026-11-30, taking the recommendation): plain rm rejects --confirm, macOS rm has no long options, and long-option scripts type --force. Protected paths stay three-tier: refused, confirmed at a terminal, or OBLITERATE=1 (permanent); routine maintenance areas leave the protected list instead. (done 2026-11-30 01:01 EST)
- [x] Narrow protection: entries inside /var/cache, /var/log and /var/tmp go to the Trash like anything else (the directories themselves, /var/lib, /etc, /usr and /nix/store stay protected); protect macOS's /private/etc and /private/var aliases, which lexical matching missed; the -f refusal names the real ways out; RM_SAFE_SYSTEM_ROOT test seam so all of it is tested on fixtures. Both implementations. (done 2026-11-30 01:08 EST)
- [x] Add a cross-platform (macOS, Linux) empty-trash command so agents never rm the Trash (Peter 2026-11-29, via the orchestrator): home and volume Trashes, logged targets, --dry-run, optional --older-than, no symlink following, fixture-only tests; docs say agents ask Peter before running it. (done 2026-11-30 01:12 EST)
- [x] May agents run empty-trash unprompted? Answer: no; agents run it only when Peter asks (Peter, 2026-11-30, via the orchestrator). The README's "ask first" wording stands, and the canonical agent brief says the same. (done 2026-11-30 13:22 EST)
- [x] Should rm-safe-log, which grows without bound (an earlier note measured 178 MB), be pruned? Answer: yes, with the Trash: log entries and the Trash entries they reference are discarded after 30 days, checked at most once a day by a process a normal rm-safe run forks; no daemon (Peter, 2026-11-30, via the orchestrator). (done 2026-11-30 13:34 EST)
- [x] empty-trash --match=GLOB (repeatable; the original name from .trashinfo, else the Trash name), so the 381 .llmsend-note.* copies can be emptied alone; and never treat rm-safe's own .rm-safe-* state at a Trash root (in-flight cross-device staging) as an entry (inbox 2026-11-30). (done 2026-11-30 13:40 EST)
- [ ] Fix the macOS shim failures that run-all on m4max shows at 6bb14ae in both bash lanes (and GitHub's macOS job since 2026-11-08): rmdir shadow does not trash an empty directory; find shadow fails "terminal -delete" and "hid a failed safe deletion". Witness red on the Mac first; Peter's Mac must not pull until fixed.
- [ ] Large-Trash performance (~199K entries in the real Trash): agentconf measured 2.3 s to trash an empty file and 6 s for a small directory at 0a67398 (Hulk profiled it; report queued for handoff), and empty-trash's per-entry bash loop takes hours to collect (a dry run exceeded 55 minutes; the first live retention run started 14:10 on 2026-11-30). Profile and make both proportional to the work, not to the Trash size.
- [ ] Make the aarch64-darwin Nix checks build: nixpkgs bash-3.2.57 fails to link with the current Darwin clang (m4max and GitHub macos-latest), so checks.aarch64-darwin.tests and the GitHub macOS job never reach the tests.
- [x] 30-day retention: once a day a normal rm-safe run forks `empty-trash --retention`, which expires Trash entries and log fragments older than RM_SAFE_RETENTION_DAYS (default 30), deleting through atomic renames into a private staging dir so it never races --undo; lock only dedupes; injectable clock; fixture-only tests (inbox 2026-11-30). Detached with every inherited descriptor closed; host volumes only under the account's own HOME; RM_SAFE_NOW refused without forged volume sources. (done 2026-11-30 14:21 EST)

## Decisions for Peter

- [x] How should bin/rm-safe (1630 code lines) and bin/rm-safe.bash (1521) meet the 500-line limit? Answer: for now, a single-file exception (Peter, 2026-11-29): each stays one installable executable the rm shim can exec or copy; commits that touch them set the line-limit bypass. (done 2026-11-29 22:12 EST)

## Follow-ups



## Recently completed

