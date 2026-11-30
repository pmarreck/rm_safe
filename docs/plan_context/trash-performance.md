# Trash collection and latency

The initial report measured roughly 2.3 seconds for an empty-file Trash move,
6 seconds for a small directory, and hours to collect a roughly 199,000-entry
Trash. These are separate paths and require separate evidence.

## Ordinary Trash moves

A diagnostic profile at 0a67398 used isolated fixtures containing 0, 4,000,
16,000 and 64,000 existing entries. Both default and manual LuaJIT backends
stayed near 0.14 to 0.19 seconds under strace. Directory enumeration syscall
counts stayed fixed at 26 and 24, respectively. This does not establish an
entry-count scan defect in the normal move path. The fixture storage and
tracing overhead do not reproduce the reported live storage latency.

## Collection changes

Previously every selected target spawned both du and awk. Retention also
recursively sized expired directory trees before deleting them.

Retention now omits that optional size census and logs
`size_kib=not_measured`. Interactive reports batch nondirectory operands using
GNU du's NUL-delimited input and output. Separate hardlinked file operands
count separately; directory totals still deduplicate hardlinks within their
own subtree. Stock BSD du uses individual calls and reads only the numeric
first field, which also fixes newline-containing names entering arithmetic.

The required collection suite checks 8, 16, 32 and 64 files against direct
per-entry du. The GNU path makes two calls at each size, including its
capability probe. Retention makes none. The corpus covers empty and larger
files, hardlinks, directory hardlinks, symlinks, spaces, tabs, newlines and
option-looking names, plus the BSD capability fallback.

A before/after strace diagnostic on isolated fixtures recorded:

| Entries | Dry-run execve calls, before | After | Retention execve calls, before | After |
| --- | --- | --- | --- | --- |
| 16 | 49 | 19 | 92 | 60 |
| 64 | 145 | 19 | 284 | 156 |
| 256 | 529 | 19 | 1052 | 540 |

These are diagnostic syscall counts, not a timing baseline. Each size and
mode ran once, with tracing, on disposable fixture storage. No production
speedup or historical timing gate is claimed. SIMD is deferred: filesystem
traversal and subprocess startup dominate this path.

## Remaining verification

The original live retention run and the narrow matching dry run were still
in disk sleep during this investigation. Read-only storage sampling showed
I/O activity and pressure, but does not diagnose their waits. Neither run
was restarted or signaled. The new code affects future invocations.

After retention completes, verify its EXPIRE log, daily stamp, absence of
staging leftovers and preservation of entries newer than its cutoff. Ordinary
move latency still needs a representative storage profile. Collection must
inspect candidate records to honor original-name and DeletionDate filters;
batching size probes does not remove that required scan.
