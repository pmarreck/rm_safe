rm-safe
======

[![CI](https://github.com/pmarreck/rm_safe/actions/workflows/ci.yml/badge.svg?branch=yolo)](https://github.com/pmarreck/rm_safe/actions/workflows/ci.yml)
[![Mechatron Prime CI](https://img.shields.io/endpoint?url=https%3A%2F%2Fthelio-nixos.tail66c90.ts.net%2Fbadges%2Frm_safe.json&style=for-the-badge)](https://thelio-nixos.tail66c90.ts.net/mechatron-prime/)

<!-- lead -->
Give `rm` an undo on macOS and Linux. The rm-safe shell wrappers move ordinary files and directories to the Trash. Inspect the log and restore a manual move without overwriting a newer file.

[Try `rm-safe --help` in your browser](https://pmarreck.github.io/rm_safe/README.html#demo) or [look inside the Trash](https://pmarreck.github.io/rm_safe/README.html#trash). Move a sample file and inspect its contents, its `.trashinfo` record and the undo log without touching your files.

Here’s a session with a sample file in `/demo` and the built-in Trash backend. The third log field tells you whether `--undo` applies.

```console
$ rm-safe draft.txt
$ rm-safe --log=1 | cut -f3
TRASH_MANUAL
$ rm-safe --undo
Path /demo/Trash/files/draft.txt restored to /demo/draft.txt successfully.
$ cat draft.txt
Meet at the lighthouse.
```

<!-- limits -->
`--undo` targets the latest `TRASH_MANUAL` entry. Check the path with `rm-safe --log` first. If Linux used `gio` or `trash-put`, restore that item through your desktop Trash or the helper. An undo could otherwise restore an earlier file.

**Permanent deletion.** Items inside system temp directories or already in the Trash are deleted outright without a log entry. By default a daily background check permanently expires Trash entries and logs older than 30 days. Set `RM_SAFE_RETENTION_DAYS=0` to turn that off before your first move.

## Quick install (no dependencies)

Clone the repository and put its wrappers first on PATH for this shell. Bash 3.2 or newer works on macOS and Linux.

```sh
git clone https://github.com/pmarreck/rm_safe.git
export PATH="$PWD/rm_safe/bin:$PATH"
type -a rm
rm-safe.bash --help
```

Check that `rm` resolves to the wrapper. The wrapper uses LuaJIT when available and falls back to Bash. For direct commands such as those above, use `rm-safe.bash` in place of `rm-safe` if you don't have LuaJIT. With Nix, run `nix build .#rm-safe` from the checkout for a package that includes both.

## Recovery and cleanup

- `rm-safe --log=10` shows the ten newest actions, including the original path.
- `rm-safe --undo -2` restores the second most recent manual move. Use `rm-safe --undo-picker` with gum or fzf to choose interactively.
- `empty-trash --dry-run --older-than=30` previews what would be permanently deleted. [Emptying the Trash](#emptying-the-trash) explains what happens to the tracking records.

### Emptying the Trash

After a successful purge, `empty-trash` retires matching per-action records. Remaining entries keep their history and the log directories stay in place. [Review selection, audit records and safeguards](docs/reference.md#emptying-the-trash) before deleting anything. Agents should only empty the Trash when explicitly asked.

### Automatic 30-day expiry

[How expiry works](docs/reference.md#automatic-30-day-expiry) covers the daily check, age calculation and configuration.

## Other commands and limitations

The wrappers also cover `rmdir`, `unlink` and a restricted form of `find -delete`. They require confirmation before shrinking a file with `truncate` or overwriting an existing target with `dd`. A different PATH, `sudo` policy or absolute executable path can bypass a wrapper.

Read the [command reference](docs/reference.md) for protected locations, platform setup, concurrency and tests. Run `./test` for the complete Nix suite. Build the interactive guide with `nix build .#pages` and open `result/README.html`.

[MIT license](LICENSE)
