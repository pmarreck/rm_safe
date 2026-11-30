---
description: "rm_safe tests must never see the host's volumes: the test libraries default the mount table and volumes directory to empty, and empty-trash refuses the RM_SAFE_NOW test clock unless both are forged."
datetime: 2026-11-30T14:05:56-05:00 # EST
tags: [tests, testing, isolation, test-isolation, mount-table, volumes, trash, empty-trash, retention, data-loss, incident, clock-seam, fixtures]
---

Incident (2026-11-30): a retention test under development ran the real
`empty-trash --retention` with a fixture HOME and a forged clock
(`RM_SAFE_NOW` two months ahead) but no fixture mount table. empty-trash read
the host mount table, found a mounted volume's `.Trash-UID`, judged every
entry there older than the forged 30-day cutoff, and permanently deleted all
of it. Its log went to the fixture HOME, which the test then deleted.

A fixture HOME isolates only the home Trash. empty-trash, rm-safe's
volume-Trash classification and mount checks also discover roots through
`RM_SAFE_MOUNTS_FILE` (default `/proc/mounts`) and `RM_SAFE_VOLUMES_DIR`
(default `/Volumes`). So:

- `bin/test/run-all`, `rm_safe_test_lib.bash`, `shim_test_lib.bash` and
  `fs_shim_test` export `RM_SAFE_MOUNTS_FILE=/dev/null` (readable, empty) and
  `RM_SAFE_VOLUMES_DIR=/dev/null/none` (can never exist). Tests pass their own
  fixture table per call; the one host-table test opts in with
  `env -u RM_SAFE_MOUNTS_FILE` and only reads mount points.
- empty-trash refuses `RM_SAFE_NOW` (exit 2) unless both variables are set,
  so a test that forgets them fails instead of deleting. Its regression test
  is harmless even if the guard regresses: a dry run, and a retention run with
  a cutoff centuries back and a system rm that always fails.
- When a test of a destructive tool runs unexpectedly long, stop and inspect
  what it is touching before rerunning it.
