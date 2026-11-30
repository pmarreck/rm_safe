---
description: "Check command resolution before editing a safety-tool worktree: automatic project bin discovery can expose it to other sessions."
datetime: 2026-11-30T15:34:00-05:00 # EST
tags: [worktree, path, installation, isolation, safety, deletion, trash]
---

A separate Git worktree isolates changes from another checkout, but does not
isolate command execution when an installation discovers project bin directories.
A sibling worktree's bin directory appeared on other sessions' PATH during
development here. That made uncommitted safety-tool changes eligible for execution.

Before editing, inspect `type -a rm-safe empty-trash` and the resolved installed
symlinks. Keep experimental worktrees beneath a private, ignored directory
outside automatic project discovery, then check command resolution again.
Preserve the worktree with `git worktree move`; do not delete its evidence or
recreate it from a clean commit when it contains uncommitted work.
