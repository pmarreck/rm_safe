# LuaJIT filesystem shim (replaced luafilesystem)

Goal (done 2026-07-24): remove the `luafilesystem` (lfs) dependency from
`bin/rm-safe` so the LuaJIT implementation runs under ANY luajit, bare or
stocked. It used to die with `module 'lfs' not found` inside any flake dev
shell that puts a bare luajit first on PATH, i.e. inside project directories,
which is where agents do most of their work.

## Consumed lfs API surface (verified against 45d28f9)

| lfs call | sites | replacement |
|---|---|---|
| `attributes(p)` / `attributes(p,"mode")` | 3 | `access(2)` |
| `symlinkattributes(p)` | 3 | `readlink(2)` + `access(2)` |
| `mkdir(p)` | 1 | `mkdir(2)` |
| `currentdir()` | 2 | `getcwd(3)` |
| `dir(p)` | 1 | `opendir`/`readdir`/`closedir` |

`lfs.dir` was NOT in the kickoff brief; it arrived in `1167cc2`
(fragment-per-action log). The working copy was on a detached HEAD 3 commits
behind, so building on that base would have missed it entirely.

## Key design call

Only three distinctions are ever consumed: *exists?*, *is-directory?*,
*is-symlink?*. None require reading `struct stat`, so the shim uses
`access`/`readlink` and the `struct stat` layout minefield (Linux x86_64 vs
aarch64 vs Darwin, `stat64`/`__xstat`/`$INODE64` symbol variants) is avoided
entirely. `dirent` is the one platform-divergent struct left, and the test pins
it: a wrong `d_name` offset cannot produce the "." and ".." every directory has.

`bin/test/fs_shim_test` holds the controls: static (no lfs in live code),
differential (the extracted shim against real lfs), and end-to-end round trips
under a poisoned `require` and a bare luajit. The completed checklist is in
`docs/PLAN_LOG.md`.
