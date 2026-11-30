# Shared setup for the shim suites (rm_override_test, find_shim_test, resize_shim_test).
# Source it after setting SHIM_TEST_NAME; it defines the shim paths, a disposable fixture
# directory deleted with the system rm, the PATHs the shims need, the run_cmd helper, the
# tests/fails counters and shim_test_summary, which prints the totals and exits.

fails=0
tests=0

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
RM_SHIM="$REPO_ROOT/bin/rm"
RMDIR_SHIM="$REPO_ROOT/bin/rmdir"
FIND_SHIM="$REPO_ROOT/bin/find"
TRUNCATE_SHIM="$REPO_ROOT/bin/truncate"
DD_SHIM="$REPO_ROOT/bin/dd"
UNLINK_SHIM="$REPO_ROOT/bin/unlink"
SELF="$RM_SHIM"

# Fixtures are deleted with the system rm, never a shim that would trash them.
source "$REPO_ROOT/bin/test/real_rm.bash"
REAL_RM=$(real_rm) || exit 1
if ! test_dir=$(mktemp -d "${TMPDIR:-/tmp}/${SHIM_TEST_NAME:-shim-test}.XXXXXX") || [[ -z $test_dir || ! -d $test_dir ]]; then
	echo "shim_test_lib.bash: cannot create fixture directory" >&2
	exit 1
fi
trap '"$REAL_RM" -rf "$test_dir"' EXIT
# Fixtures sit in the system temp directory, where rm-safe deletes outright; these tests
# exercise the Trash, so the temp-directory rule gets an empty zone of its own.
mkdir -p "$test_dir/temp-zone"
export RM_SAFE_TEMP_DIRS="$test_dir/temp-zone"
# No suite may reach a real Trash: macOS keeps it under HOME, Linux under XDG_DATA_HOME, so both
# default to fixtures; a test that needs its own passes them per call. (A test that set only
# XDG_DATA_HOME once trashed its fixtures into the real macOS Trash.)
export HOME="$test_dir/home" XDG_DATA_HOME="$test_dir/xdg"
mkdir -p "$HOME" "$XDG_DATA_HOME"
# The Trash files directory rm-safe uses on this OS for HOME=$1 and XDG_DATA_HOME=$2.
fixture_trash_files() {
	if [[ $(uname) == Darwin ]]; then printf '%s\n' "$1/.Trash/files"; else printf '%s\n' "$2/Trash/files"; fi
}
# No daily retention maintainer may start in the background and race a suite's assertions.
export RM_SAFE_RETENTION_DAYS=0
# No suite may see the host's volumes: an empty mount table, and a volumes directory that cannot
# exist. Tests pass their own fixture table and volumes directory per call.
export RM_SAFE_MOUNTS_FILE=/dev/null RM_SAFE_VOLUMES_DIR=/dev/null/none

# PATH must still contain bash/dirname/etc for the shim's shebang; avoid rm-safe presence.
# The Nix build sandbox has none of the system directories, so the check passes its own
# shim-free PATH in RM_SAFE_TEST_SYSTEM_PATH.
if [[ -n ${RM_SAFE_TEST_SYSTEM_PATH:-} ]]; then
	PATH_SAFE=$RM_SAFE_TEST_SYSTEM_PATH
else
	PATH_SAFE="/usr/local/bin:/usr/bin:/bin"
	[[ -d /run/current-system/sw/bin ]] && PATH_SAFE="/run/current-system/sw/bin:$PATH_SAFE"
fi

# A bin dir with a FAKE luajit, so the shim's luajit fast-path fires regardless
# of whether this machine actually has luajit installed.
LUAJIT_STUB_DIR="$test_dir/with_luajit"
mkdir -p "$LUAJIT_STUB_DIR"
printf '#!/bin/sh\nexit 0\n' >"$LUAJIT_STUB_DIR/luajit"
chmod +x "$LUAJIT_STUB_DIR/luajit"

# A PATH guaranteed to have no luajit. Filtering PATH_SAFE per-directory is too
# coarse: on NixOS bash and luajit share /run/current-system/sw/bin, so dropping
# that directory also drops the `bash` the shim's `#!/usr/bin/env bash` needs.
# The shim then never executes at all and the fallback assertions below fail for
# a reason that has nothing to do with the behavior under test. Build a
# symlink-only overlay instead: the tools the shim needs, and no luajit.
NO_LUAJIT_DIR="$test_dir/no_luajit"
mkdir -p "$NO_LUAJIT_DIR"
for _c in bash dirname find truncate dd stat; do
	_p=$(PATH="$PATH_SAFE" type -P "$_c" 2>/dev/null)
	[[ -n $_p ]] && ln -sf -- "$_p" "$NO_LUAJIT_DIR/$_c"
done
NO_LUAJIT_PATH="$NO_LUAJIT_DIR"

# Without REAL_FIND, the find and rmdir shadows take find from the standard system
# directories. Those differ by host and the Nix build sandbox has none, so the suite
# supplies its own: a directory holding only the underlying find.
SYSTEM_BIN_DIR="$test_dir/system-bin"
mkdir -p "$SYSTEM_BIN_DIR"
ln -sf -- "$(PATH="$PATH_SAFE" type -P find)" "$SYSTEM_BIN_DIR/find"
export RM_SAFE_SYSTEM_BIN_DIRS="$test_dir/no-such-dir:$SYSTEM_BIN_DIR"

# helper: run command, capture stdout/stderr, exit status
run_cmd() {
	local cmd="$1"; shift
	local outfile="$test_dir/out"; local errfile="$test_dir/err"
	( "$cmd" "$@" ) >"$outfile" 2>"$errfile"
	echo "$outfile" "$errfile" $?
}

shim_test_summary() {
	echo "=== Test Summary ==="
	echo "Passed: $((tests - fails))"
	echo "Failed: $fails" >&2
	exit $fails
}
