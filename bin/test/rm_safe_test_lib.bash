# Shared setup for the implementation suites (rm-safe_test, rm-safe_atomicity_test), which
# run once per lane against RM_SAFE_BIN. Source it after setting RM_SAFE_TEST_NAME; it
# defines the isolated HOME/XDG/Trash fixture deleted with the system rm, the selected
# implementation on PATH_BASE, the run_cmd helpers, the tests/fails/skips counters and
# rm_safe_test_summary, which prints the totals and exits.

fails=0
tests=0
skips=0

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
. "$REPO_ROOT/bin/test/capture.bash"
# capture() fills out/err/rc only when its caller has declared them; suites call it at top level.
out="" err="" rc=""

# Portable temp-dir creation (GNU --tmpdir is unavailable on BSD mktemp).
_mk_tmpdir() { # $1 = name prefix
	mktemp -d "${TMPDIR:-/tmp}/$1.XXXXXX"
}

# Fixtures are deleted with the system rm, never a shim that would trash them.
. "$REPO_ROOT/bin/test/real_rm.bash"
REAL_RM=$(real_rm) || exit 1
if ! TEST_DIR=$(_mk_tmpdir "${RM_SAFE_TEST_NAME:-rm-safe-test}") || [[ -z $TEST_DIR || ! -d $TEST_DIR ]]; then
	echo "rm_safe_test_lib.bash: cannot create fixture directory" >&2
	exit 1
fi
TEST_CLEANUP_DIR=$TEST_DIR
trap '"$REAL_RM" -rf "$TEST_CLEANUP_DIR"' EXIT
# Selected contracts always run through a symlinked fixture root. This covers
# macOS /tmp spelling on every host without repeating whole suites per lane.
if [[ ${RM_SAFE_TEST_ALIAS_ROOT:-0} == 1 ]]; then
	_fixture_physical_root=$(cd -P -- "$TEST_DIR" && pwd -P) || exit 1
	mkdir "$TEST_DIR/contents" || exit 1
	ln -s "$_fixture_physical_root/contents" "$TEST_DIR/path-alias" || exit 1
	TEST_DIR="$TEST_DIR/path-alias"
fi

HOME_DIR="$TEST_DIR/home"
XDG_DIR="$TEST_DIR/xdg"
WORK_DIR="$TEST_DIR/work"
# The fixtures live under the system temp directory, where rm-safe deletes outright; give the
# temp-directory rule its own zone so every other test still exercises the Trash.
TEMP_ZONE="$TEST_DIR/temp-zone"
export RM_SAFE_TEMP_DIRS="$TEMP_ZONE"
# No daily retention maintainer may start in the background and race a suite's assertions;
# rm-safe_retention_test turns it on per call, in the foreground.
export RM_SAFE_RETENTION_DAYS=0
# No suite may see the host's volumes: an empty mount table, and a volumes directory that cannot
# exist. A test that needs the host table opts in with `env -u RM_SAFE_MOUNTS_FILE`. (A test run
# without these once expired real entries in a mounted volume's Trash; see MEMORIES.)
export RM_SAFE_MOUNTS_FILE=/dev/null RM_SAFE_VOLUMES_DIR=/dev/null/none
BIN_DIR="$TEST_DIR/bin"
BASH_DIR="$(dirname "$(command -v bash)")"
HOST_PATH="$PATH"
PATH_BASE="$BIN_DIR:$BASH_DIR:$REPO_ROOT/bin:$HOST_PATH"

mkdir -p "$HOME_DIR" "$XDG_DIR" "$WORK_DIR" "$BIN_DIR"
# No suite may reach a real Trash, even through a call that forgets to pass HOME and
# XDG_DATA_HOME: macOS keeps the Trash under HOME, Linux under XDG_DATA_HOME.
export HOME="$HOME_DIR" XDG_DATA_HOME="$XDG_DIR"

# Select the implementation under test. RM_SAFE_BIN (absolute path) wins;
# default is the luajit impl. We expose it as $BIN_DIR/rm-safe, and $BIN_DIR
# is first on PATH_BASE, so every `rm-safe` invocation hits the selected impl.
RM_SAFE_BIN=${RM_SAFE_BIN:-"$REPO_ROOT/bin/rm-safe"}
if [[ ! -x $RM_SAFE_BIN ]]; then
	echo "rm-safe_test: RM_SAFE_BIN=$RM_SAFE_BIN is not executable" >&2
	exit 2
fi
ln -sf -- "$RM_SAFE_BIN" "$BIN_DIR/rm-safe"

cat >"$BIN_DIR/gio" <<'GIO'
#!/bin/sh
exit 1
GIO
chmod +x "$BIN_DIR/gio"

cat >"$BIN_DIR/trash-put" <<'TRASHPUT'
#!/bin/sh
exit 1
TRASHPUT
chmod +x "$BIN_DIR/trash-put"

if [[ $(uname) == "Darwin" ]]; then
	TRASH_BASE="$HOME_DIR/.Trash"
else
	TRASH_BASE="$XDG_DIR/Trash"
fi

TRASH_FILES="$TRASH_BASE/files"
TRASH_INFO="$TRASH_BASE/info"
LOG_DIR="$TRASH_BASE/rm-safe-log"

reset_trash() {
	mkdir -p "$TRASH_FILES" "$TRASH_INFO" "$LOG_DIR"
	find "$TRASH_FILES" -mindepth 1 -maxdepth 1 -exec "$REAL_RM" -rf {} + 2>/dev/null || true
	find "$TRASH_INFO" -mindepth 1 -maxdepth 1 -exec "$REAL_RM" -rf {} + 2>/dev/null || true
	find "$LOG_DIR" -mindepth 1 -maxdepth 1 -exec "$REAL_RM" -rf {} + 2>/dev/null || true
}

# Concatenate all log fragments in temporal order (filenames start with
# an epoch-ns timestamp, so lex sort == time sort). Reproduces what the
# old single-file log used to give us in one `cat`.
read_all_logs() {
	if [[ -d "$LOG_DIR" ]]; then
		# NUL-delimited: fragment names keep spaces when printable-binary is absent.
		# Sort by basename (epoch-ns prefix) so legacy flat fragments and days/YYYY-MM-DD/*
		# shards merge in temporal order.
		local f
		find "$LOG_DIR" -type f -print0 2>/dev/null \
			| while IFS= read -r -d '' f; do printf '%s\t%s\0' "${f##*/}" "$f"; done \
			| sort -z \
			| while IFS=$'\t' read -r -d '' _ f; do cat -- "$f" 2>/dev/null; done
	fi
}

skip_test() {
	local name=$1
	local reason=$2
	echo "SKIP $name: $reason" >&2
	((skips++))
}

# Hide the named commands from a PATH without hiding their neighbors. A directory that
# holds one of them is replaced by a symlink farm of its other entries: dropping the whole
# directory would also drop, for example, coreutils on NixOS, where nearly every system
# command shares /run/current-system/sw/bin.
path_without_commands() {
	local input_path=$1
	shift
	local filtered=""
	local part cmd skip_part farm entries
	IFS=: read -r -a parts <<<"$input_path"
	for part in "${parts[@]}"; do
		[[ -z $part ]] && continue
		skip_part=false
		for cmd in "$@"; do
			if [[ -x $part/$cmd ]]; then
				skip_part=true
				break
			fi
		done
		if [[ $skip_part == true ]]; then
			farm=$(mktemp -d "$TEST_DIR/path-mask.XXXXXX") || return 1
			entries=("$part"/*)
			[[ -e ${entries[0]} || -L ${entries[0]} ]] && ln -s -- "${entries[@]}" "$farm/"
			for cmd in "$@"; do "$REAL_RM" -f -- "$farm/$cmd"; done
			part=$farm
		fi
		if [[ -z $filtered ]]; then
			filtered=$part
		else
			filtered="$filtered:$part"
		fi
	done
	echo "$filtered"
}

build_path_with_fzf_only() {
	local fzf_source=$1
	local overlay_dir="$TEST_DIR/path-overlay"
	local cmd cmd_path
	mkdir -p "$overlay_dir"

	# Use symlinks only; never copy binaries into the overlay PATH.
	ln -sf -- "$fzf_source" "$overlay_dir/fzf"
	for cmd in bash luajit expect; do
		cmd_path=$(PATH="$PATH_BASE" command -v "$cmd" || true)
		[[ -n $cmd_path ]] && ln -sf -- "$cmd_path" "$overlay_dir/$cmd"
	done
	# Ensure core POSIX tools resolve to real system binaries, not any ~/bin wrapper
	# scripts that shadow them (e.g. ~/bin/date, ~/bin/tac).  Search known safe
	# locations in priority order; skip if none found.
	for cmd in date awk sed; do
		for sys_dir in /bin /usr/bin; do
			if [[ -x "$sys_dir/$cmd" ]]; then
				ln -sf -- "$sys_dir/$cmd" "$overlay_dir/$cmd"
				break
			fi
		done
	done
	if [[ ! -L $overlay_dir/fzf ]]; then
		return 1
	fi

	local host_filtered
	host_filtered=$(path_without_commands "$HOST_PATH" gum fzf)
	echo "$overlay_dir:$BIN_DIR:$REPO_ROOT/bin:$host_filtered"
}

run_cmd() {
	local out err rc
	capture env HOME="$HOME_DIR" XDG_DATA_HOME="$XDG_DIR" PATH="$PATH_BASE" rm-safe "$@"
	RM_OUT="$out"
	RM_ERR="$err"
	RM_RC="$rc"
}

# Like run_cmd but with an explicit PATH, for exercising degraded environments.
run_cmd_with_path() {
	local path_override=$1; shift
	local out err rc
	capture env HOME="$HOME_DIR" XDG_DATA_HOME="$XDG_DIR" PATH="$path_override" rm-safe "$@"
	RM_OUT="$out"
	RM_ERR="$err"
	RM_RC="$rc"
}

run_cmd_no_tty() {
	local out err rc
	capture env HOME="$HOME_DIR" XDG_DATA_HOME="$XDG_DIR" PATH="$PATH_BASE" bash -c 'rm-safe "$@"' _ "$@" </dev/null
	RM_OUT="$out"
	RM_ERR="$err"
	RM_RC="$rc"
}

# Runs a command with no controlling terminal, so /dev/tty cannot be opened and every prompt
# answers no: setsid, else perl's POSIX::setsid. Without either it runs the command only when
# this process has no terminal already (as in the Nix build sandbox); otherwise it returns 125
# rather than let a prompt wait on the developer's terminal.
no_ctty() {
	if command -v setsid >/dev/null 2>&1; then
		setsid -w "$@" </dev/null
	elif command -v perl >/dev/null 2>&1; then
		perl -MPOSIX -e 'POSIX::setsid(); exec @ARGV or exit 127' -- "$@" </dev/null
	elif ! { : </dev/tty; } 2>/dev/null; then
		"$@" </dev/null
	else
		echo "no_ctty: no setsid or perl to detach from the terminal" >&2
		return 125
	fi
}

run_cmd_no_ctty() {
	local out err rc
	capture no_ctty env HOME="$HOME_DIR" XDG_DATA_HOME="$XDG_DIR" PATH="$PATH_BASE" rm-safe "$@"
	RM_OUT="$out"
	RM_ERR="$err"
	RM_RC="$rc"
}

run_cmd_expect() {
	local path_override=$1
	local cmd_args=$2
	local out err rc
	capture env HOME="$HOME_DIR" XDG_DATA_HOME="$XDG_DIR" PATH="$path_override" expect -c "
		set timeout 5
		spawn -noecho rm-safe $cmd_args
		after 200
		send \"\\r\"
		set rc 1
		expect {
			eof { catch {lassign [wait] _p _s _e rc} }
			timeout { catch {exec kill -9 [exp_pid]}; catch {wait}; set rc 124 }
		}
		exit \$rc
	"
	RM_OUT="$out"
	RM_ERR="$err"
	RM_RC="$rc"
}


rm_safe_test_summary() {
	echo "=== Test Summary ==="
	echo "Passed: $((tests - fails - skips))"
	echo "Skipped: $skips" >&2
	echo "Failed: $fails" >&2
	exit $fails
}
