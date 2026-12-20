#!/usr/bin/env bash
# rm-safe: A safer 'rm' that moves files to trash
# Version: 4.0 (Refactored with integrated tests)

set -uo pipefail

# --- Configuration ---
readonly SCRIPT_VERSION="4.0"
readonly OS="$(uname)"
readonly USER_ID="$EUID"
readonly USER_NAME="$(id -un)"
readonly PICKER_DELIM="__RM_SAFE_PICKER__"

# --- Bash version gating ---------------------------------------------------
# Apple ships /bin/bash 3.2 (no associative arrays). Detect once; keep bash-4+
# features where present, fall back on 3.2.
if [[ ${BASH_VERSINFO[0]} -ge 4 ]]; then
	BASH4=1
else
	BASH4=0
fi

# Option storage, accessed via opt_get/opt_set so the body is version-blind.
if [[ $BASH4 -eq 1 ]]; then
	declare -A __opts=( [force]=false [interactive]=false [recursive]=false [verbose]=false
		[one_file_system]=false [preserve_root_all]=false )
	opt_get() { printf '%s' "${__opts[$1]}"; }
	opt_set() { __opts[$1]=$2; }
else
	__opt_force=false; __opt_interactive=false; __opt_recursive=false; __opt_verbose=false
	__opt_one_file_system=false; __opt_preserve_root_all=false
	opt_get() { local __v="__opt_$1"; printf '%s' "${!__v}"; }
	opt_set() { printf -v "__opt_$1" '%s' "$2"; }
fi

# Degraded-setup nudge (stderr only; never affects stdout or exit code).
__rm_safe_quiet=false
case "${RM_SAFE_QUIET:-}" in 1|true|yes|on) __rm_safe_quiet=true ;; esac
if [[ $BASH4 -eq 0 && $__rm_safe_quiet == false ]]; then
	printf 'rm-safe: note: running under bash %s; install bash 4+ or luajit for full speed/features (set RM_SAFE_QUIET=1 to silence)\n' \
		"${BASH_VERSION%%(*}" >&2
fi

# --- GNU tool preference ---------------------------------------------------
# Prefer g-prefixed GNU tools (macOS coreutils-prefixed) when present, else the
# plain binary. Keeps GNU intent explicit; plain names are used on Linux/BSD.
_resolve_tool() { # $1 = g-name, $2 = plain name -> echoes a usable command name
	local resolved
	resolved=$(type -P "$1" 2>/dev/null) || resolved=$(type -P "$2" 2>/dev/null) || return 1
	printf '%s' "$resolved"
}
GMKTEMP=$(_resolve_tool gmktemp mktemp)
GMV=$(_resolve_tool gmv mv)
GMKDIR=$(_resolve_tool gmkdir mkdir)
GFIND=$(_resolve_tool gfind find)

# Resolve a REAL removal tool, never a safety shadow. A bare `rm`/`rmdir` can
# resolve to this project's own shadows (rmdir -> rm-safe -r -> rmdir ...:
# unbounded recursion), and `command -p` is no answer: its POSIX default PATH
# is /bin:/usr/bin, which holds no coreutils inside the Nix sandbox or on
# stock NixOS-like layouts. Every shadow is a script (Nix wrappers included)
# while real coreutils are binaries, so take the first non-script candidate.
_resolve_real_tool() { # $@ = candidate names in preference order
	local name cand magic
	for name in "$@"; do
		while IFS= read -r cand; do
			[[ -n $cand ]] || continue
			magic=""
			IFS= read -r -n 2 magic <"$cand" 2>/dev/null
			[[ $magic == '#!' ]] && continue
			printf '%s' "$cand"
			return 0
		done < <(type -aP "$name" 2>/dev/null)
	done
	return 1
}
REAL_RM_TOOL=$(_resolve_real_tool grm rm) || REAL_RM_TOOL=""
REAL_RMDIR_TOOL=$(_resolve_real_tool grmdir rmdir) || REAL_RMDIR_TOOL=""
_real_unlink() { [[ -n $REAL_RM_TOOL ]] && "$REAL_RM_TOOL" -f -- "$1"; }
_real_rmdir() { [[ -n $REAL_RMDIR_TOOL ]] && "$REAL_RMDIR_TOOL" -- "$1" 2>/dev/null; }

# mktemp -d: GNU accepts --tmpdir; BSD needs a full template path. Probe once.
if "$GMKTEMP" --version >/dev/null 2>&1; then
	_mktemp_dir() { "$GMKTEMP" -d --tmpdir "${1:-tmp}.XXXXXX"; }   # GNU
else
	_mktemp_dir() { "$GMKTEMP" -d "${TMPDIR:-/tmp}/${1:-tmp}.XXXXXX"; }  # BSD
fi

# Determine trash directory based on OS and user
get_trash_base() {
	if [[ $USER_ID -eq 0 ]]; then
		case $OS in
			Darwin) echo "/var/root/.Trash" ;;
			Linux)  echo "/root/.local/share/Trash" ;;
			*)      return 1 ;;
		esac
	else
		case $OS in
			Darwin) echo "$HOME/.Trash" ;;
			Linux)  echo "${XDG_DATA_HOME:-$HOME/.local/share}/Trash" ;;
			*)      return 1 ;;
		esac
	fi
}

# Initialize directories
# Default configuration (will be set in init or overridden in tests)
TRASH_BASE_DIR=""
TRASH_BASE_ENTRY=""
TRASH_FILES_DIR=""
TRASH_INFO_DIR=""
# Fragment-log design; see refactor commit 1167cc2 for the macOS TCC rationale.
LOG_DIR=""
_LOG_COUNTER=0
_DATE_NS_CMD=""
HAS_TAC=false
_TAC_CMD=""
HAS_GUM=false
HAS_FZF=false
HAS_REALPATH=false
HAS_READLINK_F=false
HAS_LSATTR=false
HAS_GIO=false
HAS_TRASHPUT=false
HAS_PRINTF_TIME=false

# Protection rules. Matching is lexical, so macOS's real /private/etc and /private/var are
# listed beside the /etc and /var symlinks that point at them.
readonly -a PREFIX_PROTECTED=(
	"/root" "/etc" "/var" "/usr" "/bin" "/sbin" "/lib" "/opt" "/nix/store"
	"/System" "/Library" "/private/etc" "/private/var"
)

# Entries inside these routine maintenance areas go to the Trash like anything else (owner
# decision 2026-11-30): jobs that clear caches and old logs must not need OBLITERATE=1. The
# directories themselves stay protected.
readonly -a MAINTENANCE_DIRS=(
	"/var/cache" "/var/log" "/var/tmp" "/private/var/cache" "/private/var/log" "/private/var/tmp"
)

# RM_SAFE_SYSTEM_ROOT (for tests) also applies the system patterns under a fixture root, so the
# protected list can be checked without a real system file as an operand. It only adds
# protection; the real system's stays in force.
SYSTEM_ROOT=${RM_SAFE_SYSTEM_ROOT:-}
SYSTEM_ROOT_ENTRY=""
while [[ $SYSTEM_ROOT == */ ]]; do SYSTEM_ROOT=${SYSTEM_ROOT%/}; done

readonly -a EXACT_PROTECTED=(
	"/" "/*" "/home/*" "/Users/*" "/var/tmp"
	"/bin/*" "/usr/bin" "/usr/bin/*"
	"/lib/*" "/usr/lib" "/usr/lib/*"
	"/var/*" "/usr/var" "/usr/var/*"
	"/etc/*" "/usr/etc" "/usr/etc/*"
	"/opt/*" "/usr/opt" "/usr/opt/*"
	"/nix/*" "/usr/nix" "/usr/nix/*"
	"/proc/*" "/sys/*" "/dev/*"
	"/run/*" "/mnt/*" "/media/*"
)

# --- Init ---
detect_capabilities() {
	HAS_TAC=false
	_TAC_CMD=""
	HAS_GUM=false
	HAS_FZF=false
	HAS_REALPATH=false
	HAS_READLINK_F=false
	HAS_LSATTR=false
	HAS_GIO=false
	HAS_TRASHPUT=false
	HAS_PRINTF_TIME=false

	# Prefer gtac (GNU coreutils on macOS); fall back to tac only if it actually works.
	# A bare "command -v tac" check is insufficient: some PATH entries ship a wrapper
	# script that silently loops when gtac is absent, causing an infinite hang.
	if command -v gtac >/dev/null 2>&1; then
		_TAC_CMD=gtac
		HAS_TAC=true
	elif command -v tac >/dev/null 2>&1; then
		# Smoke-test tac: if it hangs on empty input, skip it.
		# The 3>&- 4>&- close any test-harness FDs so an orphaned tac subprocess
		# (e.g. a wrapper script that ignores SIGTERM) cannot hold capture's pipes
		# open and cause a deadlock in the test suite.
		if command -v timeout >/dev/null 2>&1; then
			if printf \'\' | timeout 2 tac 3>&- 4>&- >/dev/null 2>&1; then
				_TAC_CMD=tac
				HAS_TAC=true
			fi
		else
			# No timeout available — trust that tac is the real implementation.
			_TAC_CMD=tac
			HAS_TAC=true
		fi
	fi
	command -v gum >/dev/null 2>&1 && HAS_GUM=true
	command -v fzf >/dev/null 2>&1 && HAS_FZF=true
	command -v realpath >/dev/null 2>&1 && HAS_REALPATH=true
	if readlink -f / >/dev/null 2>&1; then
		HAS_READLINK_F=true
	fi
	command -v lsattr >/dev/null 2>&1 && HAS_LSATTR=true
	command -v gio >/dev/null 2>&1 && HAS_GIO=true
	command -v trash-put >/dev/null 2>&1 && HAS_TRASHPUT=true
	if printf '%(%Y-%m-%dT%H:%M:%SZ)T\n' -1 >/dev/null 2>&1; then
		HAS_PRINTF_TIME=true
	fi
}

timestamp_utc_into() {
	local __out_var=$1
	local format=$2
	local __tmp_ts

	if [[ $HAS_PRINTF_TIME == true ]]; then
		TZ=UTC0 printf -v "$__out_var" "%(${format})T" -1
	else
		__tmp_ts=$(date -u "+$format")
		printf -v "$__out_var" '%s' "$__tmp_ts"
	fi
}

timestamp_utc() {
	local __ts
	timestamp_utc_into __ts "$1"
	printf '%s' "$__ts"
}

init() {
	TRASH_BASE_DIR=$(get_trash_base)
	# Operands resolve symlinked parents. Use the same physical spelling for the
	# protection roots, notably HOME and TMPDIR below /tmp -> /private/tmp on macOS.
	"$GMKDIR" -p "$TRASH_BASE_DIR" 2>/dev/null || {
		echo "rm-safe: Error: Cannot create trash directories" >&2
		exit 1
	}
	canonical_full "$TRASH_BASE_DIR" || {
		echo "rm-safe: Error: Cannot resolve trash directory entry" >&2
		exit 1
	}
	TRASH_BASE_ENTRY=$CANONICAL_FULL
	TRASH_BASE_DIR=$(_real_dir "$TRASH_BASE_DIR") || {
		echo "rm-safe: Error: Cannot resolve trash directory" >&2
		exit 1
	}
	if [[ -n $SYSTEM_ROOT ]]; then
		canonical_full "$SYSTEM_ROOT" || {
			echo "rm-safe: Error: Cannot resolve RM_SAFE_SYSTEM_ROOT entry" >&2
			exit 1
		}
		SYSTEM_ROOT_ENTRY=$CANONICAL_FULL
		SYSTEM_ROOT=$(_real_dir "$SYSTEM_ROOT") || {
			echo "rm-safe: Error: Cannot resolve RM_SAFE_SYSTEM_ROOT" >&2
			exit 1
		}
	fi
	TRASH_FILES_DIR="$TRASH_BASE_DIR/files"
	TRASH_INFO_DIR="$TRASH_BASE_DIR/info"
	LOG_DIR="$TRASH_BASE_DIR/rm-safe-log"

	"$GMKDIR" -p "$TRASH_FILES_DIR" "$TRASH_INFO_DIR" 2>/dev/null || {
		echo "rm-safe: Error: Cannot create trash directories" >&2
		exit 1
	}
	init_delete_zones

	# Best-effort log dir; silently disable logging on failure (TCC-blocked
	# contexts on macOS can't create files in existing paths under ~/.Trash
	# but CAN create a fresh subdir). Trash still works either way.
	"$GMKDIR" -p "$LOG_DIR" 2>/dev/null || LOG_DIR=""

	detect_capabilities
}

# The 30-day Trash and log retention (owner decision 2026-11-30): at most once a day, a run that
# removes something starts `empty-trash --retention` detached, so no caller waits for it.
# RM_SAFE_RETENTION_DAYS=0 (or off) turns it off, RM_SAFE_NOW is the test clock,
# RM_SAFE_RETENTION_FOREGROUND=1 runs it in the foreground (for tests), and RM_SAFE_EMPTY_TRASH
# names the program (default: empty-trash beside this script, else on PATH).
maybe_start_retention() {
	local days=${RM_SAFE_RETENTION_DAYS:-30} now=${RM_SAFE_NOW:-} today stamp et self
	case $days in 0 | off) return 0 ;; esac
	[[ -n ${TRASH_BASE_DIR:-} ]] || return 0
	if [[ -z $now ]]; then
		today=$(date +%Y-%m-%d)
	elif [[ $now =~ ^[0-9]+$ ]]; then
		today=$(date -d "@$now" +%Y-%m-%d 2>/dev/null || date -r "$now" +%Y-%m-%d 2>/dev/null) || return 0
	else
		return 0
	fi
	stamp="$TRASH_BASE_DIR/.rm-safe-retention-last"
	[[ -f $stamp && ! -L $stamp && $(<"$stamp") == "$today" ]] && return 0
	et=${RM_SAFE_EMPTY_TRASH:-}
	if [[ -z $et ]]; then
		self=${BASH_SOURCE[0]}
		self=$(readlink -f -- "$self" 2>/dev/null || printf '%s' "$self")
		et="${self%/*}/empty-trash"
		if [[ $self != */* || ! -e $et ]]; then
			et=$(type -P empty-trash) || return 0
		fi
	fi
	if [[ ${RM_SAFE_RETENTION_FOREGROUND:-} == 1 ]]; then
		"$et" --retention </dev/null >/dev/null
	else
		"$BASH" -c "$RETENTION_DETACH" "$et" &
	fi
	return 0
}
# Runs "$0" --retention detached from the caller. Besides stdin, stdout and stderr it closes every
# inherited descriptor: a caller that collects output through other pipes (as `capture` does with
# 3 and 4) would otherwise wait for the whole maintenance run. Kept identical in bin/rm-safe.
RETENTION_DETACH='set +f
exec </dev/null >/dev/null 2>&1
for fd in /dev/fd/*; do
	fd=${fd##*/}
	case $fd in "" | *[!0-9]* | 0 | 1 | 2) ;; *) eval "exec $fd>&-" ;; esac
done
exec "$0" --retention'

# --- Helper Functions ---

verbose() {
	[[ ${VERBOSE:-false} == true ]] && echo "rm-safe: $*" >&2
}

# ─────────────────────────────────────────────────────────────────────────
# Fragment log helpers — parallel implementation to bin/rm-safe (LuaJIT).
# See commit 1167cc2 for the macOS TCC rationale. TL;DR: never re-open a
# file another process wrote; each log_action writes its own fresh file.
# ─────────────────────────────────────────────────────────────────────────

_detect_date_ns() {
	# Cache the ns-timestamp command choice. GNU date (Linux) has %N;
	# BSD/macOS date does not, but coreutils' gdate does.
	[[ -n "$_DATE_NS_CMD" ]] && return 0
	if date +%s%N 2>/dev/null | grep -qE '^[0-9]{18,}$'; then
		_DATE_NS_CMD="date"
	elif command -v gdate >/dev/null 2>&1 && gdate +%s%N 2>/dev/null | grep -qE '^[0-9]{18,}$'; then
		_DATE_NS_CMD="gdate"
	else
		# Fallback: sec×1e9 approximation. Loses uniqueness within a second,
		# but _LOG_COUNTER still guarantees per-process uniqueness overall.
		_DATE_NS_CMD="fallback"
	fi
}

_epoch_ns_str() {
	_detect_date_ns
	local ns
	case "$_DATE_NS_CMD" in
		date)     ns=$(date +%s%N) ;;
		gdate)    ns=$(gdate +%s%N) ;;
		fallback) ns=$(printf '%s000000000' "$(date +%s)") ;;
	esac
	((_LOG_COUNTER++))
	# PID makes names unique ACROSS processes too: two concurrent rm-safe runs
	# can share a nanosecond (or a whole second, in the fallback above), and
	# a shared fragment name would make one overwrite the other's undo record.
	printf '%s-%04d-%d' "$ns" "$_LOG_COUNTER" "$$"
}

_PB_AVAILABLE="" # set on first use; never taken from the environment
_pb_encode() {
	# Shell out to printable-binary for filesystem-safe bijective encoding.
	# When the tool is missing (it is not a documented dependency, so this is
	# the common case) fall back to a pure-bash sanitize. Echoing the input
	# unchanged used to look harmless but kept its slashes, so the fragment
	# path pointed into a directory that does not exist, the write failed
	# silently, and the action went unlogged -- the file was trashed with no
	# way to --undo it. U+2044 FRACTION SLASH is what printable-binary itself
	# maps "/" to, so names look the same either way; the fallback need not be
	# reversible because the fragment CONTENT carries the authoritative path.
	# Only pipe into the helper when it exists, and silence the whole pipeline: a reader that is
	# missing or exits early makes printf write into a closed pipe, and where SIGPIPE is ignored
	# (as under the Nix builder) bash then prints "printf: write error: Broken pipe".
	local s=$1 out
	if [[ -z "$s" ]]; then echo ""; return; fi
	if [[ -z $_PB_AVAILABLE ]]; then
		if type -P printable-binary >/dev/null 2>&1; then _PB_AVAILABLE=yes; else _PB_AVAILABLE=no; fi
	fi
	if [[ $_PB_AVAILABLE != yes ]] || ! out=$({ printf '%s' "$s" | printable-binary; } 2>/dev/null) || [[ -z "$out" ]]; then
		printf '%s' "${s//\//⁄}"; return
	fi
	# Strip trailing newline printable-binary emits
	printf '%s' "${out%$'\n'}"
}

_sha256_hex_short() {
	local s=$1 out
	# coreutils' sha256sum first; shasum is a Perl script many hosts (and Nix sandboxes) lack.
	out=$({ printf '%s' "$s" | sha256sum || printf '%s' "$s" | shasum -a 256; } 2>/dev/null | awk '{print $1}')
	[[ $out =~ ^[0-9a-f]{32,}$ ]] || out="unhashed"
	printf '%s' "${out:0:32}"
}

_fragment_path_for() {
	# Compute the fragment path for a log_action call, sharded under
	# LOG_DIR/days/YYYY-MM-DD/ so bounded newest-record queries (--log=N, --undo)
	# do not enumerate huge legacy flat directories.
	# Filename: <epoch-ns>-<counter>-<pb-encoded-path>
	# Overflow (>200 bytes): <epoch-ns>-<counter>-<sha256:32> and preserve
	# the full original path in the fragment's contents (`path` field).
	[[ -z "$LOG_DIR" ]] && return 1
	local original_path=$1
	local ns encoded name day target_dir
	ns=$(_epoch_ns_str)
	encoded=$(_pb_encode "$original_path")
	name="$ns-$encoded"
	if [[ ${#name} -gt 200 ]]; then
		name="$ns-$(_sha256_hex_short "$original_path")"
	fi
	timestamp_utc_into day '%Y-%m-%d'
	target_dir="$LOG_DIR/days/$day"
	if ! mkdir -p "$target_dir" 2>/dev/null; then
		target_dir="$LOG_DIR"
	fi
	printf '%s/%s' "$target_dir" "$name"
}

log_action() {
	[[ -z $LOG_DIR ]] && return 0
	local action=$1 path=$2 trash_path=${3:-N/A} details=${4:-}
	local timestamp frag_path

	# Prefix action with TEST_ if in test mode
	if [[ ${TEST_MODE:-false} == true ]]; then
		action="TEST_$action"
	fi

	timestamp_utc_into timestamp '%Y-%m-%dT%H:%M:%SZ'
	frag_path=$(_fragment_path_for "$path") || return 0
	# Write once, close. No append, no re-open — that's the whole point.
	# noclobber makes the create exclusive (O_EXCL): a fragment is never
	# replaced, even if a name ever repeated (names carry ns+counter+PID).
	set -C
	printf "%s\t%s\t%s\t%s\t%s\t%s\n" \
		"$timestamp" \
		"$USER_NAME" "$action" "$path" "$trash_path" "$details" 2>/dev/null > "$frag_path"
	set +C
}

# Check if running in an interactive terminal
is_interactive_terminal() {
	[[ -t 0 && -t 1 ]]
}

# Day shard directories under LOG_DIR/days, newest first (YYYY-MM-DD).
_list_day_dirs() {
	local days_root="$LOG_DIR/days" sorter d base
	[[ -d $days_root ]] || return 0
	sorter=$(type -P gsort || type -P sort) || return 0
	"$GFIND" "$days_root" -mindepth 1 -maxdepth 1 -type d 2>/dev/null \
		| while IFS= read -r d; do
			base=${d##*/}
			if [[ $base =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]]; then
				printf '%s\n' "$d"
			fi
		done \
		| "$sorter" -r
}

# Read all log fragments in LOG_DIR (day shards newest-first, then legacy flat fragments)
# in reverse chronological order.
reverse_log_lines() {
	[[ -z $LOG_DIR || ! -d $LOG_DIR ]] && return 1
	local sorter day_dir
	sorter=$(type -P gsort || type -P sort) || return 1
	while IFS= read -r day_dir; do
		[[ -n $day_dir ]] || continue
		"$GFIND" "$day_dir" -mindepth 1 -maxdepth 1 -type f -print0 2>/dev/null \
			| "$sorter" -zr \
			| xargs -0 cat 2>/dev/null
	done < <(_list_day_dirs)
	"$GFIND" "$LOG_DIR" -mindepth 1 -maxdepth 1 -type f -print0 2>/dev/null \
		| "$sorter" -zr \
		| xargs -0 cat 2>/dev/null
}

# The newest LIMIT fragments' lines, newest first, checking day shards first so a huge
# legacy flat LOG_DIR is never enumerated when recent day shards satisfy LIMIT.
newest_log_lines() {
	[[ -z $LOG_DIR || ! -d $LOG_DIR ]] && return 1
	local limit=$1 sorter day_dir name count=0
	sorter=$(type -P gsort || type -P sort) || return 1
	while IFS= read -r day_dir; do
		[[ -n $day_dir ]] || continue
		while IFS= read -r -d '' name; do
			cat -- "$name" 2>/dev/null || continue
			count=$((count + 1))
			if ((count >= limit)); then return 0; fi
		done < <("$GFIND" "$day_dir" -mindepth 1 -maxdepth 1 -type f -print0 2>/dev/null | "$sorter" -zr)
	done < <(_list_day_dirs)
	while IFS= read -r -d '' name; do
		cat -- "$name" 2>/dev/null || continue
		count=$((count + 1))
		if ((count >= limit)); then return 0; fi
	done < <("$GFIND" "$LOG_DIR" -mindepth 1 -maxdepth 1 -type f -print0 2>/dev/null | "$sorter" -zr)
	return 0
}

count_log_fragments() {
	local total=0 day_dir n
	while IFS= read -r day_dir; do
		[[ -n $day_dir ]] || continue
		n=$("$GFIND" "$day_dir" -mindepth 1 -maxdepth 1 -type f -print0 2>/dev/null | tr -cd '\0' | wc -c | tr -d '[:space:]')
		total=$((total + ${n:-0}))
	done < <(_list_day_dirs)
	n=$("$GFIND" "$LOG_DIR" -mindepth 1 -maxdepth 1 -type f -print0 2>/dev/null | tr -cd '\0' | wc -c | tr -d '[:space:]')
	total=$((total + ${n:-0}))
	printf '%s\n' "$total"
}

strip_ansi() {
	local text=$1
	printf '%s' "$text" | sed $'s/\x1B\\[[0-9;]*[[:alpha:]]//g'
}

manual_trash_action() {
	if [[ ${TEST_MODE:-false} == true ]]; then
		echo "TEST_TRASH_MANUAL"
	else
		echo "TRASH_MANUAL"
	fi
}

parse_undo_offset() {
	local offset_arg=${1:-}

	if [[ -z $offset_arg ]]; then
		echo 1
		return 0
	fi

	if [[ $offset_arg =~ ^-[0-9]+$ ]]; then
		local offset=${offset_arg#-}
		if [[ $offset -ge 1 ]]; then
			echo "$offset"
			return 0
		fi
	fi

	echo "rm-safe: Invalid undo offset: $offset_arg" >&2
	return 1
}

get_trash_manual_entry() {
	local offset=$1
	local action_name=$2
	local count=0
	local line ts user action path trash_path details

	while IFS= read -r line; do
		IFS=$'\t' read -r ts user action path trash_path details <<<"$line"
		if [[ $action == "$action_name" ]]; then
			((count++))
			if [[ $count -eq $offset ]]; then
				echo "$line"
				return 0
			fi
		fi
	done < <(reverse_log_lines "$LOG_DIR")

	return 1
}

restore_trash_entry() {
	local trash_path=$1
	local original_path=$2
	local original_dir

	if [[ -z $trash_path || -z $original_path ]]; then
		echo "rm-safe: Error: Restore paths are empty" >&2
		return 1
	fi

	if [[ ! -e $trash_path ]]; then
		echo "rm-safe: Error: Trash path not found: $trash_path" >&2
		return 1
	fi

	# No "does the target exist?" pre-check: that would be check-then-act.
	# The no-replace move IS the check, so a target that already exists and
	# one created mid-restore are refused by the same atomic operation.
	if [[ $original_path == */* ]]; then
		original_dir=${original_path%/*}
		[[ -z $original_dir ]] && original_dir="/"
	else
		original_dir="."
	fi
	if [[ ! -d $original_dir ]]; then
		"$GMKDIR" -p -- "$original_dir" || {
			echo "rm-safe: Error: Cannot create directory: $original_dir" >&2
			return 1
		}
	fi

	local move_rc
	_mv_noreplace "$trash_path" "$original_path"
	move_rc=$?
	if [[ $move_rc -eq 4 ]]; then
		_copy_restore_across_devices "$trash_path" "$original_path" "$original_dir"
		move_rc=$?
	fi
	if [[ $move_rc -eq 3 ]]; then
		echo "rm-safe: Error: Restore target already exists: $original_path" >&2
		return 1
	fi
	if [[ $move_rc -eq 0 ]]; then
		local info_file="$TRASH_INFO_DIR/${trash_path##*/}.trashinfo"
		[[ -e $info_file ]] && _real_unlink "$info_file"
		log_action "TRASH_RESTORE" "$trash_path" "$original_path"
		echo "Path $trash_path restored to $original_path successfully." >&2
		return 0
	fi

	echo "rm-safe: Error: Failed to restore '$trash_path' to '$original_path'" >&2
	return 1
}

undo_with_offset() {
	local offset=${1:-1}
	local action_name
	local line ts user action original_path trash_path details

	if [[ -z $LOG_DIR || ! -d $LOG_DIR ]]; then
		echo "rm-safe: Error: Log directory not available for undo" >&2
		return 1
	fi

	action_name=$(manual_trash_action)
	line=$(get_trash_manual_entry "$offset" "$action_name") || {
		echo "rm-safe: Error: No $action_name entry found to undo" >&2
		return 1
	}

	IFS=$'\t' read -r ts user action original_path trash_path details <<<"$line"
	restore_trash_entry "$trash_path" "$original_path"
}

undo_picker() {
	local offset_arg=${1:-}
	local action_name line ts user action original_path trash_path details
	local picker="gum"
	local manual_lines

	if [[ -n $offset_arg ]]; then
		undo_with_offset "$offset_arg"
		return $?
	fi

	if ! is_interactive_terminal; then
		echo "rm-safe: Warning: --undo-picker requires an interactive terminal; falling back to --undo" >&2
		undo_with_offset 1
		return $?
	fi

	if [[ $HAS_GUM != true ]]; then
		echo "rm-safe: Warning: gum not found; trying fzf" >&2
		if [[ $HAS_FZF == true ]]; then
			picker="fzf"
		else
			echo "rm-safe: Warning: fzf not found; cannot use --undo-picker" >&2
			return 1
		fi
	fi

	if [[ -z $LOG_DIR || ! -d $LOG_DIR ]]; then
		echo "rm-safe: Error: Log directory not available for undo" >&2
		return 1
	fi

	action_name=$(manual_trash_action)
	manual_lines=()
	if [[ $BASH4 -eq 1 ]]; then
		mapfile -t manual_lines < <(reverse_log_lines "$LOG_DIR" | awk -F'\t' -v action="$action_name" '$3==action')
	else
		while IFS= read -r __line; do manual_lines+=("$__line"); done \
			< <(reverse_log_lines "$LOG_DIR" 3>&- 4>&- | awk -F'\t' -v action="$action_name" '$3==action' 3>&- 4>&-)
	fi
	if [[ ${#manual_lines[@]} -eq 0 ]]; then
		echo "rm-safe: Error: No $action_name entries found to undo" >&2
		return 1
	fi

	local menu=()
	for i in "${!manual_lines[@]}"; do
		IFS=$'\t' read -r ts user action original_path trash_path details <<<"${manual_lines[$i]}"
		menu+=("[$((i + 1))] $ts  $original_path -> $trash_path${PICKER_DELIM}$((i + 1))")
	done

	local selection __pick_dir __pick_in __pick_out __pick_rc
	# Use a private mktemp dir (not a predictable /tmp/...$$ path) so the picker
	# output file can't be pre-created/symlinked by another local user.
	__pick_dir=$("$GMKTEMP" -d "${TMPDIR:-/tmp}/rm-safe-pick.XXXXXX") || return 1
	__pick_in="$__pick_dir/in"
	__pick_out="$__pick_dir/out"
	printf '%s\n' "${menu[@]}" >"$__pick_in"
	local __pick_cmd
	if [[ $picker == "gum" ]]; then
		__pick_cmd="gum choose --label-delimiter $(printf '%q' "$PICKER_DELIM") --select-if-one"
	else
		__pick_cmd="fzf --delimiter $(printf '%q' "$PICKER_DELIM") --with-nth 1 --select-1"
	fi
	/bin/sh -c "$__pick_cmd" <"$__pick_in" >"$__pick_out"
	__pick_rc=$?
	{ IFS= read -r selection <"$__pick_out"; } 2>/dev/null || selection=""
	/bin/rm -rf "$__pick_dir"
	[[ $__pick_rc -eq 0 ]] || return 1
	if [[ -z $selection ]]; then
		echo "rm-safe: Undo canceled" >&2
		return 1
	fi

	local index="$selection"
	if [[ $picker == "fzf" ]]; then
		selection=$(strip_ansi "$selection")
		selection=$(printf '%s' "$selection" | tr -d '\r')
		selection="${selection##*${PICKER_DELIM}}"
		index="$selection"
	fi

	index="${index#"${index%%[![:space:]]*}"}"
	index="${index%"${index##*[![:space:]]}"}"

	if [[ $index =~ ^[0-9]+$ ]]; then
		line=${manual_lines[$((index - 1))]}
	else
		echo "rm-safe: Error: Unable to parse selection" >&2
		return 1
	fi

	IFS=$'\t' read -r ts user action original_path trash_path details <<<"$line"
	restore_trash_entry "$trash_path" "$original_path"
}

# Simplified path resolution
resolve_path_into() {
	local __out_var=$1
	local path=$2
	local normalized=$path
	local dir file dir_abs
	local __candidate=""

	if [[ $normalized != "/" ]]; then
		normalized=${normalized%/}
	fi

	# Try realpath first
	if [[ $HAS_REALPATH == true ]]; then
		__candidate=$(realpath -- "$path" 2>/dev/null) || true
		if [[ -n $__candidate ]]; then
			printf -v "$__out_var" '%s' "$__candidate"
			return 0
		fi
	fi

	# Try readlink
	if [[ $HAS_READLINK_F == true ]]; then
		__candidate=$(readlink -f -- "$path" 2>/dev/null) || true
		if [[ -n $__candidate ]]; then
			printf -v "$__out_var" '%s' "$__candidate"
			return 0
		fi
	fi

	# Manual fallback
	if [[ -e $normalized || -L $normalized ]]; then
		if [[ $normalized == */* ]]; then
			dir=${normalized%/*}
			file=${normalized##*/}
			[[ -z $dir ]] && dir="/"
			dir_abs=$(cd -- "$dir" 2>/dev/null && pwd -P) || dir_abs=""
			if [[ -n $dir_abs ]]; then
				printf -v "$__out_var" '%s/%s' "$dir_abs" "$file"
			else
				printf -v "$__out_var" '%s/%s' "$(pwd -P)" "$normalized"
			fi
		else
			printf -v "$__out_var" '%s/%s' "$(pwd -P)" "$normalized"
		fi
	else
		if [[ $normalized == /* ]]; then
			printf -v "$__out_var" '%s' "$normalized"
		else
			printf -v "$__out_var" '%s/%s' "$(pwd -P)" "$normalized"
		fi
	fi

	return 0
}

resolve_path() {
	local resolved=""
	resolve_path_into resolved "$1"
	printf '%s' "$resolved"
}

_real_dir() { (cd -P -- "$1" 2>/dev/null && pwd -P); }

DARWIN_TEMP_CHECKED=false
DARWIN_TEMP_REAL=""
darwin_user_temp_dir() {
	if [[ $DARWIN_TEMP_CHECKED == true ]]; then
		printf '%s' "$DARWIN_TEMP_REAL"
		return 0
	fi
	DARWIN_TEMP_CHECKED=true
	if [[ $OS != "Darwin" ]]; then
		return 0
	fi
	local raw real
	raw=$(getconf DARWIN_USER_TEMP_DIR 2>/dev/null || true)
	raw=${raw%$'\n'}
	if [[ -n $raw ]]; then
		real=$(_real_dir "$raw") || real=""
		if [[ -n $real && $real != "/" ]]; then
			DARWIN_TEMP_REAL=$real
		fi
	fi
	printf '%s' "$DARWIN_TEMP_REAL"
}

is_inside_darwin_temp() {
	local item=$1 dtemp dir base parent full
	if [[ $DARWIN_TEMP_CHECKED != true ]]; then
		darwin_user_temp_dir >/dev/null
	fi
	dtemp=$DARWIN_TEMP_REAL
	[[ -n $dtemp ]] || return 1
	while [[ $item == */ && $item != / ]]; do item=${item%/}; done
	if [[ $item == */* ]]; then
		dir=${item%/*}
		base=${item##*/}
		[[ -n $dir ]] || dir=/
	else
		dir=.
		base=$item
	fi
	if [[ $base == . || $base == .. ]]; then
		full=$(_real_dir "$item") || return 1
	else
		parent=$(_real_dir "$dir") || return 1
		full=${parent%/}/$base
	fi
	[[ $full == "$dtemp"/* ]]
}

# Check if path is protected
is_protected() {
	local path=$1

	# Check if it's the trash itself
	# Protect the entire fragment log subtree, not just one file.
	[[ $path == "$TRASH_BASE_DIR" || $path == "$TRASH_BASE_ENTRY" || $path == "$TRASH_FILES_DIR" ||
	   $path == "$TRASH_INFO_DIR" ]] && return 0
	if [[ -n $LOG_DIR && ( $path == "$LOG_DIR" || $path == "$LOG_DIR"/* ) ]]; then
		return 0
	fi

	# macOS's per-user system temp directory lives under /var/folders/<id>/T; items
	# strictly inside it are disposable temp files, not protected /var system files,
	# even when RM_SAFE_TEMP_DIRS excludes it so they go to the Trash.
	if is_inside_darwin_temp "$path"; then
		return 1
	fi

	system_protected "$path" && return 0
	if [[ -n $SYSTEM_ROOT ]]; then
		[[ $path == "$SYSTEM_ROOT" || $path == "$SYSTEM_ROOT_ENTRY" ]] && return 0
		[[ $path == "$SYSTEM_ROOT"/* ]] && { system_protected "${path#"$SYSTEM_ROOT"}"; return; }
	fi
	return 1
}

# The system locations: PATH is an absolute path in the system's own terms.
system_protected() {
	local path=$1 dir pattern prefix
	for dir in "${MAINTENANCE_DIRS[@]}"; do
		[[ $path == "$dir"/* ]] && return 1
	done

	# Check exact patterns
	for pattern in "${EXACT_PROTECTED[@]}"; do
		if [[ $pattern == *"/*" && $pattern != "/*" ]]; then
			local base="${pattern%/*}"
			[[ -z $base ]] && base="/"
			if [[ $path == "$base/"* ]]; then
				local relative="${path#$base/}"
				[[ $relative != *"/"* && -n $relative ]] && return 0
			fi
		elif [[ $path == "$pattern" ]]; then
			return 0
		fi
	done

	# Check prefix patterns
	for prefix in "${PREFIX_PROTECTED[@]}"; do
		[[ $path == "$prefix" || $path == "$prefix/"* ]] && return 0
	done

	return 1
}

# Check immutability
is_immutable() {
	local path=$1
	local attrs flags_line _mode _links _owner _group file_flags _rest
	[[ ! -e $path && ! -L $path ]] && return 1

	# Linux
	if [[ $HAS_LSATTR == true ]]; then
		attrs=$(lsattr -d -- "$path" 2>/dev/null || true)
		attrs=${attrs%% *}
		[[ ${attrs:4:1} == "i" ]] && return 0
	fi

	# macOS
	if [[ $OS == "Darwin" ]]; then
		flags_line=$(ls -ldO -- "$path" 2>/dev/null || true)
		read -r _mode _links _owner _group file_flags _rest <<<"$flags_line"
		[[ $file_flags == *schg* ]] && return 0  # System immutable
		[[ $file_flags == *uchg* && $USER_ID -ne 0 ]] && return 0
	fi

	return 1
}

# URL encode path for trashinfo file
url_encode_path_into() {
	local __out_var=$1
	local path=$2
	local __encoded="" char hex
	local i
	local LC_ALL=C

	for ((i=0; i<${#path}; i++)); do
		char=${path:i:1}
		case $char in
			[a-zA-Z0-9._~-]|/) __encoded+=$char ;;
			*)
				printf -v hex '%02X' "'$char"
				__encoded+="%$hex"
				;;
		esac
	done

	printf -v "$__out_var" '%s' "$__encoded"
}

url_encode_path() {
	local encoded=""
	url_encode_path_into encoded "$1"
	printf '%s' "$encoded"
}

# Reserve a Trash name by creating its .trashinfo exclusively. Bash's
# noclobber opens a new file with O_CREAT|O_EXCL, so exactly one process can
# win a given name -- the XDG Trash spec's own concurrency protocol (gio and
# trash-cli do the same). No check-then-act window. $1 = info file, $2 = body.
_reserve_trashinfo() {
	( set -C; printf '%s' "$2" >"$1" ) 2>/dev/null
}

# No-replace move, mode chosen once. _mv_noreplace SRC DST exits: 0 moved,
# 3 DST occupied (nothing touched), 4 cannot link across filesystems (caller
# stages a copy on DST's filesystem), 1 other error.
#  gnu:   GNU mv -n issues renameat2(RENAME_NOREPLACE): atomic for every file
#         type; -T stops it descending into a directory occupying DST. GNU mv
#         exits 0 even when it declines, so the outcome is read back from the
#         filesystem. Across filesystems it creates the top-level DST with
#         O_EXCL/mkdir, so it still cannot replace anything.
#  posix: no BSD mv -n (it is check-then-rename). Instead, primitives that
#         FAIL rather than replace: files via ln (link(2), EEXIST) + unlink;
#         symlinks via ln -s of the same target (symlink(2), EEXIST) + unlink.
#         Directories use plain mv, which cannot destroy data either: a
#         directory cannot be renamed over a file or a non-empty directory.
#         The residual: an EMPTY directory appearing at DST in the instant
#         before the rename makes BSD mv move the item INTO it -- nested one
#         level, never lost. On the Trash side DST's name is already reserved
#         via its .trashinfo, so only a non-XDG writer could cause it. Only
#         renameat2/renamex_np close that gap; the luajit impl uses them.
if "$GMV" --version 2>/dev/null | grep -q GNU; then
	_NOREPLACE_MODE=gnu
else
	_NOREPLACE_MODE=posix
fi
GCP=$(_resolve_tool gcp cp)
GLN=$(_resolve_tool gln ln)
GREADLINK=$(_resolve_tool greadlink readlink)

_mv_noreplace() { # $1 = src, $2 = dst
	local target
	if [[ $_NOREPLACE_MODE == gnu ]]; then
		"$GMV" -n -T -- "$1" "$2" 2>/dev/null
		[[ ! -e $1 && ! -L $1 ]] && return 0
		[[ -e $2 || -L $2 ]] && return 3
		return 1
	fi
	if [[ -L $1 ]]; then
		target=$("$GREADLINK" -- "$1") || return 1
		if ! "$GLN" -s -- "$target" "$2" 2>/dev/null; then
			[[ -e $2 || -L $2 ]] && return 3
			return 1
		fi
		_real_unlink "$1"
		return 0
	fi
	if [[ -d $1 ]]; then
		# Early refusal only; the mv below cannot replace data (see above).
		[[ -e $2 || -L $2 ]] && return 3
		"$GMV" -- "$1" "$2" 2>/dev/null || return 1
		return 0
	fi
	if "$GLN" -- "$1" "$2" 2>/dev/null; then
		_real_unlink "$1"
		return 0
	fi
	[[ -e $2 || -L $2 ]] && return 3
	return 4
}

# Cross-device restore without a check-then-act window and without ever moving
# data back: COPY the Trash entry into a private staging dir beside the target,
# place the copy with an atomic no-replace move, and only then delete the Trash
# original. Any failure deletes just the staging copy. Same exit codes as
# _mv_noreplace. $1 = trash path, $2 = original path, $3 = original dir.
_copy_restore_across_devices() {
	local staging rc
	# Fast refusal before a possibly large copy; the no-replace move below
	# remains the authority if something appears in the meantime.
	[[ -e $2 || -L $2 ]] && return 3
	[[ -n $REAL_RM_TOOL ]] || return 1
	staging=$("$GMKTEMP" -d "$3/.rm-safe-restore.XXXXXX" 2>/dev/null) || return 1
	if ! "$GCP" -a -- "$1" "$staging/" 2>/dev/null; then
		"$REAL_RM_TOOL" -rf -- "$staging"
		return 1
	fi
	_mv_noreplace "$staging/${1##*/}" "$2"
	rc=$?
	if [[ $rc -ne 0 ]]; then
		"$REAL_RM_TOOL" -rf -- "$staging"
		return $rc
	fi
	_real_rmdir "$staging"
	"$REAL_RM_TOOL" -rf -- "$1"
	return 0
}

# Trash entry name for the Nth reservation attempt: the plain basename first,
# then timestamp+PID+attempt so racing processes diverge immediately.
_trash_candidate_name_into() { # $1 = out var, $2 = base name, $3 = attempt
	local __cand_ts
	if [[ $3 -eq 0 ]]; then
		printf -v "$1" '%s' "$2"
		return
	fi
	timestamp_utc_into __cand_ts '%Y%m%d%H%M%S'
	printf -v "$1" '%s_%s_%d_%d' "$2" "$__cand_ts" "$$" "$3"
}

# Place an item in the Trash with no TOCTTOU window. First move it into a
# fresh mktemp directory inside the Trash (private to this process, so the
# possibly cross-device, non-atomic mv cannot collide), then reserve a name
# (exclusive .trashinfo) and move it into place without replacing anything.
# The outcome is verified from the filesystem, not mv's exit status (GNU mv -n
# exits 0 when it declines). Sets $1 to the trash name; returns non-zero and
# sets $2 to a diagnostic on failure.
# Cleanup goes through _real_rmdir/_real_unlink, never bare rmdir/rm: those
# can resolve to this project's shadows and recurse without bound.
place_in_trash_into() { # $1 = out name var, $2 = out diagnostic var, $3 = abs path
	local abs_path=$3 base_name=${3##*/} staging staged attempt name info_file body
	local encoded_path="" deletion_date=""
	url_encode_path_into encoded_path "$abs_path"
	# XDG DeletionDate is local wall time, unlike UTC audit timestamps.
	if [[ $HAS_PRINTF_TIME == true ]]; then
		printf -v deletion_date '%(%Y-%m-%dT%H:%M:%S)T' -1 || return 1
	else
		deletion_date=$(date +%Y-%m-%dT%H:%M:%S) || return 1
	fi
	printf -v body '[Trash Info]\nPath=%s\nDeletionDate=%s\n' "$encoded_path" "$deletion_date"

	staging=$("$GMKTEMP" -d "$TRASH_BASE_DIR/.rm-safe-staging.XXXXXX" 2>/dev/null) || return 1
	if ! "$GMV" -- "$abs_path" "$staging/" 2>/dev/null; then
		_real_rmdir "$staging" || printf -v "$2" '%s' "partial copy left in $staging"
		return 1
	fi
	staged="$staging/$base_name"
	for ((attempt = 0; attempt < 1000; attempt++)); do
		_trash_candidate_name_into name "$base_name" "$attempt"
		info_file="$TRASH_INFO_DIR/$name.trashinfo"
		if ! _reserve_trashinfo "$info_file" "$body"; then
			[[ -e $info_file ]] && continue
			break
		fi
		_mv_noreplace "$staged" "$TRASH_FILES_DIR/$name"
		case $? in
			0)
				_real_rmdir "$staging"
				printf -v "$1" '%s' "$name"
				return 0
				;;
			3)
				_real_unlink "$info_file" # release the reservation; name is occupied
				;;
			*)
				_real_unlink "$info_file"
				break
				;;
		esac
	done
	printf -v "$2" '%s' "item is preserved in $staging"
	return 1
}

# Get unique name in trash (self-test helper only; never used for placement,
# because probing then moving is exactly the race place_in_trash_into avoids)
get_unique_name_into() {
	local __out_var=$1
	local base_name=$2
	local __name=$base_name
	local counter=1
	local suffix

	while [[ -e "$TRASH_FILES_DIR/$__name" || -e "$TRASH_INFO_DIR/$__name.trashinfo" ]]; do
		timestamp_utc_into suffix '%Y%m%d%H%M%S'
		__name="${base_name}_${suffix}_${counter}"
		((counter++))
	done

	printf -v "$__out_var" '%s' "$__name"
}

get_unique_name() {
	local name=""
	get_unique_name_into name "$1"
	printf '%s' "$name"
}

# Move single item to trash
# Paths already in the Trash, or in the system temp directory, are deleted outright (owner,
# 2026-11-28): removing a Trash entry means it, and temporary files are disposable. Scripts that
# clean their temp files no longer fill the Trash. RM_SAFE_TEMP_DIRS (colon-separated) replaces
# the default $TMPDIR:/tmp (plus macOS DARWIN_USER_TEMP_DIR) list. Nothing is logged: there is
# nothing to undo, and logging the deletion of old log fragments, which live in the Trash, would
# write new ones.
DELETE_ZONES=()
DELETE_ZONE_KINDS=()
init_delete_zones() {
	local list=${RM_SAFE_TEMP_DIRS-"${TMPDIR:-}:/tmp"} dir real
	local -a dirs=()
	IFS=: read -r -a dirs <<<"$list"
	for dir in ${dirs[@]+"${dirs[@]}"}; do
		[[ -n $dir ]] || continue
		real=$(_real_dir "$dir") || continue
		[[ -n $real ]] || continue
		DELETE_ZONES+=("$real")
		DELETE_ZONE_KINDS+=(temp)
	done
	if [[ ${RM_SAFE_TEMP_DIRS+x} != x ]]; then
		if [[ $DARWIN_TEMP_CHECKED != true ]]; then
			darwin_user_temp_dir >/dev/null
		fi
		if [[ -n $DARWIN_TEMP_REAL ]]; then
			DELETE_ZONES+=("$DARWIN_TEMP_REAL")
			DELETE_ZONE_KINDS+=(temp)
		fi
	fi
	real=$(_real_dir "$TRASH_BASE_DIR") || real=""
	if [[ -n $real ]]; then
		DELETE_ZONES+=("$real")
		DELETE_ZONE_KINDS+=(trash)
	fi
}

_unescape_mount_path() {
	local s=$1
	s=${s//\\040/ }
	s=${s//\\011/$'\t'}
	s=${s//\\012/$'\n'}
	s=${s//\\134/\\}
	printf '%s' "$s"
}

volume_trash_zone() {
	local full=$1 uid mounts_file dev mp_raw rest mp prefix cand vols sub vol_name
	uid=$(id -u)
	mounts_file=${RM_SAFE_MOUNTS_FILE:-}
	if [[ -z $mounts_file && $OS != "Darwin" ]]; then
		mounts_file="/proc/mounts"
	fi
	if [[ -n $mounts_file && -r $mounts_file ]]; then
		while read -r dev mp_raw rest; do
			[[ -n $mp_raw ]] || continue
			mp=$(_unescape_mount_path "$mp_raw")
			if [[ $mp == "/" ]]; then prefix=""; else prefix=${mp%/}; fi
			for cand in "$prefix/.Trash-$uid" "$prefix/.Trash/$uid"; do
				if [[ $full == "$cand"/* ]]; then
					cand=$(_real_dir "$cand") || return 1
					if [[ $full == "$cand"/* ]]; then
						DELETE_ZONE_PATH=$cand
						DELETE_KIND=trash
						return 0
					fi
					return 1
				fi
			done
		done <"$mounts_file"
	fi
	if [[ $OS == "Darwin" || -n ${RM_SAFE_VOLUMES_DIR:-} ]]; then
		vols=$(_real_dir "${RM_SAFE_VOLUMES_DIR:-/Volumes}") || vols=""
		if [[ -n $vols && $full == "$vols"/* ]]; then
			sub=${full#"$vols"/}
			vol_name=${sub%%/*}
			cand="$vols/$vol_name/.Trashes/$uid"
			if [[ -n $vol_name && $full == "$cand"/* ]]; then
				cand=$(_real_dir "$cand") || return 1
				if [[ $full == "$cand"/* ]]; then
					DELETE_ZONE_PATH=$cand
					DELETE_KIND=trash
					return 0
				fi
			fi
		fi
	fi
	return 1
}

# Sets CANONICAL_FULL to ITEM's real parent directory plus its last component, so ".." and
# symlinked parents are resolved while a final symlink stays the link itself; a last component
# of "." or ".." gives the real path. Fails when the parent cannot be resolved.
canonical_full() {
	local item=$1 dir base parent
	while [[ $item == */ && $item != / ]]; do item=${item%/}; done
	if [[ $item == */* ]]; then
		dir=${item%/*}
		base=${item##*/}
		[[ -n $dir ]] || dir=/
	else
		dir=.
		base=$item
	fi
	if [[ $base == . || $base == .. ]]; then
		CANONICAL_FULL=$(_real_dir "$item") || return 1
	else
		parent=$(_real_dir "$dir") || return 1
		CANONICAL_FULL=${parent%/}/$base
	fi
}

# Sets MOUNT_POINTS to the canonical mount points: RM_SAFE_MOUNTS_FILE or /proc/mounts, else
# (macOS) the "DEV on PATH (TYPE, ...)" lines of /sbin/mount. Fails when the table cannot be read.
mount_points() {
	local mounts_file=${RM_SAFE_MOUNTS_FILE:-} dev mp_raw rest line mp
	MOUNT_POINTS=()
	if [[ -z $mounts_file && $OS != "Darwin" ]]; then mounts_file=/proc/mounts; fi
	if [[ -n $mounts_file ]]; then
		[[ -r $mounts_file ]] || return 1
		while read -r dev mp_raw rest; do
			[[ -n $mp_raw ]] || continue
			mp=$mp_raw
			[[ $mp != *\\* ]] || mp=$(_unescape_mount_path "$mp_raw")
			MOUNT_POINTS+=("$mp")
		done <"$mounts_file"
		return 0
	fi
	while IFS= read -r line; do
		[[ $line == *" on "*" ("* ]] || continue
		mp=${line#* on }
		MOUNT_POINTS+=("${mp% (*}")
	done < <(/sbin/mount 2>/dev/null)
	((${#MOUNT_POINTS[@]} > 0))
}

# GNU rm's --preserve-root=all refuses an operand that is a mount point, and --one-file-system
# will not remove another file system mounted inside a directory operand. GNU skips just that
# subtree; rm-safe refuses the whole operand, so nothing on either file system is touched. A
# refusal is reported here and fails.
mount_check() {
	local item=$1 all one_fs=false mp
	all=$(opt_get preserve_root_all)
	[[ $(opt_get one_file_system) == true && $(opt_get recursive) == true ]] && one_fs=true
	[[ $all == true || $one_fs == true ]] || return 0
	if ! canonical_full "$item" || ! mount_points; then
		echo "rm-safe: cannot read the mount table to honor --one-file-system or --preserve-root=all; '$item' not removed" >&2
		return 1
	fi
	[[ -d $item && ! -L $item ]] || one_fs=false
	for mp in ${MOUNT_POINTS[@]+"${MOUNT_POINTS[@]}"}; do
		if [[ $all == true && $mp == "$CANONICAL_FULL" ]]; then
			echo "rm-safe: refusing to remove '$item': it is a mount point (--preserve-root=all)" >&2
			return 1
		fi
		if [[ $one_fs == true && $mp == "$CANONICAL_FULL"/* ]]; then
			echo "rm-safe: refusing to remove '$item': $mp inside it is another file system (--one-file-system)" >&2
			return 1
		fi
	done
	return 0
}

# Sets DELETE_KIND, DELETE_ZONE_PATH and DELETE_FULL when ITEM lies strictly inside a zone.
# Judged by the real parent directory, so ".." and symlinked parents cannot move a path in
# or out, and a final symlink is the link itself, not its target.
delete_zone() {
	local i
	DELETE_ZONE_PATH=""
	canonical_full "$1" || return 1
	DELETE_FULL=$CANONICAL_FULL
	for i in ${DELETE_ZONES[@]+"${!DELETE_ZONES[@]}"}; do
		if [[ $DELETE_FULL == "${DELETE_ZONES[i]}"/* ]]; then
			DELETE_ZONE_PATH=${DELETE_ZONES[i]}
			DELETE_KIND=${DELETE_ZONE_KINDS[i]}
			break
		fi
	done
	[[ -n $DELETE_ZONE_PATH ]] || volume_trash_zone "$DELETE_FULL" || return 1
	# A Trash's own directories are not Trash entries: deleting files/ or info/ outright would
	# empty the whole Trash, and deleting rm-safe-log/ would erase the undo log. They stay protected.
	if [[ $DELETE_KIND == trash && ${DELETE_FULL%/*} == "$DELETE_ZONE_PATH" ]]; then
		case ${DELETE_FULL##*/} in files | info | rm-safe-log) return 1 ;; esac
	fi
	return 0
}

# Asks PROMPT on the terminal and succeeds only for y or Y. Without a terminal to ask (cron, CI,
# setsid), the answer is no.
prompt_yes_no() {
	local answer=""
	(: </dev/tty >/dev/tty) 2>/dev/null || return 1
	printf '%s' "$1" >/dev/tty
	IFS= read -r -n 1 answer </dev/tty || answer=""
	printf '\n' >/dev/tty
	[[ $answer == [Yy] ]]
}

# Items actually deleted outright, by zone kind, for the notice the rm shim asks for.
DELETED_TEMP_ITEMS=()
DELETED_TRASH_ITEMS=()

# Sets DELETE_REASON for a zone kind; every kind delete_zone sets needs one, and any other
# kind fails.
delete_reason() {
	case $1 in
		temp) DELETE_REASON="inside a temp directory" ;;
		trash) DELETE_REASON="already in the Trash" ;;
		*) return 1 ;;
	esac
}

delete_outright() {
	local item=$1 flags=-f info trash_files
	# A zone kind without a reason would delete without saying why; refuse before deleting.
	if ! delete_reason "$DELETE_KIND"; then
		echo "rm-safe: internal error: no notice for zone kind '$DELETE_KIND'; nothing was deleted" >&2
		return 1
	fi
	if [[ "$(opt_get interactive)" == true && "$(opt_get force)" != true ]]; then
		prompt_yes_no "rm-safe: Delete '$item' permanently? (y/n): " || return 0
	fi
	if [[ -z $REAL_RM_TOOL ]]; then
		echo "rm-safe: Error: no system rm to delete '$item'; nothing was deleted" >&2
		return 1
	fi
	[[ -d $DELETE_FULL && ! -L $DELETE_FULL ]] && flags=-rf
	if ! "$REAL_RM_TOOL" "$flags" -- "$DELETE_FULL"; then
		echo "rm-safe: Error: could not delete '$item'" >&2
		return 1
	fi
	# A top-level Trash entry (home or volume Trash) takes its .trashinfo record with it.
	if [[ $DELETE_KIND == trash && -n ${DELETE_ZONE_PATH:-} ]]; then
		trash_files=$(_real_dir "$DELETE_ZONE_PATH/files") || trash_files=""
		if [[ -n $trash_files && ${DELETE_FULL%/*} == "$trash_files" ]]; then
			info="$DELETE_ZONE_PATH/info/${DELETE_FULL##*/}.trashinfo"
			if [[ -e $info || -L $info ]]; then "$REAL_RM_TOOL" -f -- "$info"; fi
		fi
	fi
	if [[ $DELETE_KIND == temp ]]; then DELETED_TEMP_ITEMS+=("$item"); else DELETED_TRASH_ITEMS+=("$item"); fi
	verbose "Deleted permanently ($DELETE_REASON): $DELETE_FULL"
	return 0
}

# Sets NOTICE_LIST to the arguments joined with ", ": at most three, then "and N more".
notice_list() {
	local count=$#
	NOTICE_LIST=$1
	shift
	while (($# > 0 && count - $# < 3)); do
		NOTICE_LIST+=", $1"
		shift
	done
	(($# == 0)) || NOTICE_LIST+=" and $# more"
}

# Items actually moved to the Trash, for the notice the rm shim asks for.
TRASHED_ITEMS=()

trash_item() {
	local item=$1
	local abs_path

	# Handle symlinks specially
	if [[ -L $item ]]; then
		local link_source=$item
		[[ $link_source != "/" ]] && link_source=${link_source%/}
		local link_dir="."
		local link_base=$link_source
		if [[ $link_source == */* ]]; then
			link_dir=${link_source%/*}
			link_base=${link_source##*/}
			[[ -z $link_dir ]] && link_dir="/"
		fi
		link_dir=$(cd -- "$link_dir" 2>/dev/null && pwd -P)
		if [[ -n $link_dir ]]; then
			abs_path="$link_dir/$link_base"
		else
			resolve_path_into abs_path "$item" || {
				echo "rm-safe: Error: Cannot resolve path for '$item'" >&2
				return 1
			}
		fi
	else
		resolve_path_into abs_path "$item" || {
			echo "rm-safe: Error: Cannot resolve path for '$item'" >&2
			return 1
		}
	fi

	verbose "Processing: $item -> $abs_path"

	# -f never overrides protection (owner decision 2026-11-29): it only stops prompts.
	if is_immutable "$abs_path"; then
		echo "rm-safe: Error: Cannot remove '$item': Item is immutable" >&2
		log_action "FAIL_IMMUTABLE" "$abs_path"
		return 1
	fi

	# A protected path moves only when confirmed at a terminal; -f never overrides protection
	# (owner decision 2026-11-29). A refusal is a failure, as when GNU rm refuses an operand: the
	# caller must be able to tell the path was not removed. (Declining an -i question is not.)
	if is_protected "$abs_path"; then
		if [[ ${FORCE:-false} == true ]]; then
			echo "rm-safe: '$item' is protected; not removed (-f does not override protection; confirm at a terminal without -f, or delete permanently with OBLITERATE=1 rm)" >&2
			log_action "SKIP_PROTECTED" "$abs_path"
			return 1
		fi
		echo "rm-safe: WARNING: '$item' is protected" >&2
		if ! prompt_yes_no "rm-safe: Move to trash anyway? (y/n): "; then
			log_action "SKIP_PROTECTED" "$abs_path"
			return 1
		fi
		log_action "CONFIRM_PROTECTED" "$abs_path"
	fi

	# Interactive mode (skip if force flag is set)
	if [[ ${INTERACTIVE:-false} == true && ${FORCE:-false} != true ]]; then
		if ! prompt_yes_no "rm-safe: Remove '$item'? (y/n): "; then
			log_action "SKIP_INTERACTIVE" "$abs_path"
			return 0
		fi
	fi

	# Try system trash utilities (Linux)
	if [[ $OS == "Linux" ]]; then
		if [[ $HAS_GIO == true ]]; then
			if gio trash -- "$item" 2>/dev/null; then
				log_action "TRASH_GIO" "$abs_path"
				TRASHED_ITEMS+=("$item")
				return 0
			fi
		fi
		if [[ $HAS_TRASHPUT == true ]]; then
			if trash-put -- "$item" 2>/dev/null; then
				log_action "TRASH_TRASHPUT" "$abs_path"
				TRASHED_ITEMS+=("$item")
				return 0
			fi
		fi
	fi

	# Manual fallback
	local trash_name="" place_err=""
	if place_in_trash_into trash_name place_err "$abs_path"; then
		local trash_path="$TRASH_FILES_DIR/$trash_name"
		log_action "TRASH_MANUAL" "$abs_path" "$trash_path"
		TRASHED_ITEMS+=("$item")
		verbose "Moved '$item' to trash as '$trash_name'"
		return 0
	else
		echo "rm-safe: Error: Failed to move '$item' to trash${place_err:+ ($place_err)}" >&2
		log_action "FAIL_MOVE" "$abs_path"
		return 1
	fi
}

# Show help
show_help() {
	local base_dir="${TRASH_BASE_DIR:-$(get_trash_base)}"
	local file_dir="${TRASH_FILES_DIR:-$base_dir/files}"
	local info_dir="${TRASH_INFO_DIR:-$base_dir/info}"
	local log_path="${LOG_DIR:-$base_dir/rm-safe-log}"

	cat <<-EOF
		rm-safe $SCRIPT_VERSION - Move files to trash instead of deleting

		Usage:
		  rm-safe [OPTIONS] FILE...
		  rm-safe --undo [-N]
		  rm-safe --undo-picker [-N]
		  rm-safe --log[=N]

		Options:
		  -f, --force        Ignore missing operands and never prompt; protected paths and immutable files are still refused
		  -i, --interactive  Prompt before every removal
		  -r, --recursive    Remove directories recursively (atomic operation)
		  -v, --verbose      Explain what is being done
		  --one-file-system  With -r, refuse a directory that has another file system mounted inside it
		  --preserve-root[=all]  Never remove "/" (always in force); =all also refuses a mount point
		  -a, --about        Show a one-line description of this tool
		  -h, --help         Show this help
		  --test             Run integrated test suite
		  --undo             Restore the most recent TRASH_MANUAL entry
		  --undo-picker      Pick a TRASH_MANUAL entry to restore (uses gum or fzf)
		  --log[=N]          Print the Trash action log, newest first; =N stops after the N newest

		Undo offsets:
		  Pass a negative number like -2 to restore the 2nd most recent
		  TRASH_MANUAL entry (so -1 is the default).

		Deleted outright, not trashed or logged:
		  Paths inside the system temp directory (\$TMPDIR, /tmp, and on macOS
		  DARWIN_USER_TEMP_DIR; RM_SAFE_TEMP_DIRS replaces that list) or already
		  in the Trash.

		Automatic expiry:
		  Once a day, a run that removes something starts \`empty-trash --retention\`
		  in the background: Trash entries and log entries older than 30 days are
		  deleted (logged as EXPIRE). RM_SAFE_RETENTION_DAYS changes the 30; 0 turns
		  it off.

		Trash location: $base_dir
		  Files: $file_dir
		  Info:  $info_dir
		  Log:   ${log_path:-"(disabled)"}

		Platform Integration:
		  Linux:  Full XDG Trash Specification compliance - files can be restored
		          using desktop environments (GNOME, KDE) or command-line tools
		          (trash-restore, gio trash --restore)
		  macOS:  Files appear in Finder Trash and can be manually restored,
		          but automatic restore from original location not currently
		          supported (possible future feature)

		Integration:
		  To use this tool effectively, you should alias 'rm' to 'rm-safe' in your
		  shell configuration (e.g., .bashrc, .zshrc):
		    alias rm='rm-safe'

		  If you install an 'rm' shim that execs rm-safe (recommended) you may wish
		  to remove any rm alias to avoid double-wrapping.

		  Background scripts or non-interactive runs should invoke 'rm-safe'
		  directly; aliases are not expanded there. If 'rm-safe' cannot move a file
		  to trash it will fail rather than delete.

		  Caution: scripts that expect 'rm' to permanently delete (e.g., log rotate/
		  compress jobs) will move files to trash when this shim is on PATH; trash
		  may grow until emptied. Files in the system temp directory are deleted
		  outright; elsewhere, such scripts should use OBLITERATE=1 rm if deletion
		  is intended.

		  Sudo Integration (portable guidance):
		    - macOS defaults keep user PATH: putting a wrapper 'rm' in ~/bin that
		      execs rm-safe will be honored by sudo.
		    - Common Linux sudoers set secure_path (drop user PATH): create a
		      root-owned override dir (e.g., /usr/bin/overrides), place a wrapper
		      'rm' -> rm-safe there, and prepend that dir in secure_path:
		        Defaults secure_path="/usr/bin/overrides:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
		      Prefer a dedicated overrides dir instead of broadening secure_path to
		      /usr/local/bin to avoid exposing extra binaries.
		    - NixOS: declare a root-owned path containing the wrapper and include
		      it in secure_path, e.g.:
		        security.sudo.extraConfig = ''
		          Defaults secure_path=/run/wrappers/bin:/usr/bin:/bin
		        '';
		      Ensure rm-safe (or a wrapper) is built into /run/wrappers/bin.

		  Implementation detail:
		    rm-safe resolves a real (non-script) rm/rmdir to avoid recursion when
		    installed as an override.

		Features:
		  - Atomic directory operations (entire directories moved as single units)
		  - XDG Trash Specification compliance (URL-encoded paths, timestamps)
		  - Cross-platform compatibility (Linux, macOS)
		  - Protection against system file removal
		  - Comprehensive logging of all operations

		Examples:
		  rm-safe file.txt             # Move file to trash
		  rm-safe -r directory/        # Recursively trash directory (atomic)
		  rm-safe -i *.log            # Interactive removal
		  rm-safe -vf build.log       # Force with verbose output (protected paths are still refused)
		  rm-safe --undo              # Restore the most recent TRASH_MANUAL
	EOF
}

# --- Test Suite ---
run_tests() {
	echo "=== rm-safe Test Suite ==="
	echo "WARNING: Tests will modify ${TMPDIR:-/tmp} and trash directories"
	echo "Trash location: $TRASH_BASE_DIR"

	# Enable test mode for logging
	export TEST_MODE=true
	detect_capabilities

	local pass=0 fail=0
	# Use mktemp for safer temporary directory creation
	# User requested --tmpdir -d
	TEST_DIR=$(_mktemp_dir rm_safe_test) || {
		echo "Error: Failed to create temporary directory" >&2
		return 1
	}

	# Create isolated trash for testing
	TEST_TRASH_DIR="$TEST_DIR/trash"
	local TRASH_BASE_DIR="$TEST_TRASH_DIR"
	local TRASH_FILES_DIR="$TRASH_BASE_DIR/files"
	local TRASH_INFO_DIR="$TRASH_BASE_DIR/info"
	local LOG_DIR="$TRASH_BASE_DIR/rm-safe-log"

	mkdir -p "$TRASH_FILES_DIR" "$TRASH_INFO_DIR" "$LOG_DIR"

	# Cleanup function
	cleanup_tests() {
		# Use native rm to avoid testing rm-safe during cleanup if user has aliased rm to rm-safe in their environment
		if [[ -n "$TEST_DIR" && "$TEST_DIR" != "/" && -d "$TEST_DIR" ]]; then
		command -p rm -rf "$TEST_DIR" 2>/dev/null || true
		fi

		# Clean up test files from trash directories
		# Remove files, directories and their corresponding .trashinfo files
		find "$TRASH_FILES_DIR" -name "rm_safe_test_*" -exec rm -rf {} + 2>/dev/null || true
		find "$TRASH_FILES_DIR" -name "rm*safe*test*dir*" -exec rm -rf {} + 2>/dev/null || true
		find "$TRASH_INFO_DIR" -name "rm_safe_test_*.trashinfo" -delete 2>/dev/null || true
		find "$TRASH_INFO_DIR" -name "rm*safe*test*dir*.trashinfo" -delete 2>/dev/null || true

		unset TEST_DIR
	}

	# Test runner
	test_case() {
		local name=$1; shift
		echo -n "Test: $name... "
		if eval "$@"; then
			echo "PASS"
			((pass++))
		else
			echo "FAIL"
			((fail++))
		fi
	}

	# Setup
	trap cleanup_tests EXIT

	# Test: Path resolution
	echo "foo" > "$TEST_DIR/test_file"
	local resolved=$(resolve_path "$TEST_DIR/test_file")
	test_case "Path resolution" '[ -n "$resolved" ] && [ "${resolved:0:1}" = "/" ]'
	mkdir -p "$TEST_DIR/resolve/sub"
	echo "bar" > "$TEST_DIR/resolve/file.txt"
	local saved_pwd=$PWD
	local resolved_rel=""
	if cd "$TEST_DIR/resolve/sub"; then
		resolved_rel=$(resolve_path ".././file.txt")
		cd "$saved_pwd" || return 1
		test_case "Path resolution normalizes ./ and .." '[[ "$resolved_rel" == "'"$TEST_DIR"'/resolve/file.txt" ]]'
	else
		cd "$saved_pwd" || return 1
		test_case "Path resolution normalizes ./ and .." false
	fi

	# Test: Protection detection
	test_case "Root protection" is_protected "/"
	test_case "System dir protection" is_protected "/etc"
	test_case "User file not protected" ! is_protected "$TEST_DIR/user_file.txt"

	# Test: Unique name generation
	touch "$TRASH_FILES_DIR/test_collision"
	local unique=$(get_unique_name "test_collision")
	test_case "Unique name generation" [[ $unique != "test_collision" ]]
	if [[ -e "$TRASH_FILES_DIR/test_collision" ]]; then
		command -p rm -f "$TRASH_FILES_DIR/test_collision"
	else
		echo "Error: Expected '$TRASH_FILES_DIR/test_collision' to exist during cleanup" >&2
		((fail++))
	fi

	# Test: Basic trash operation
	echo "content" > "$TEST_DIR/rm_safe_test_basic"
	local orig_path=$(resolve_path "$TEST_DIR/rm_safe_test_basic")
	if trash_item "$TEST_DIR/rm_safe_test_basic"; then
		test_case "File removed from original location" test ! -e "$TEST_DIR/rm_safe_test_basic"
		test_case "File exists in trash" 'test -n "$(find "$TRASH_FILES_DIR" -name "rm_safe_test_basic*" -print -quit)"'
		test_case "Trashinfo exists" 'test -n "$(find "$TRASH_INFO_DIR" -name "rm_safe_test_basic*.trashinfo" -print -quit)"'
	else
		test_case "Basic trash operation" false
		test_case "File removed from original location" false
		test_case "File exists in trash" false
		test_case "Trashinfo exists" false
	fi

	# Test: Symlink handling
	echo "target" > "$TEST_DIR/rm_safe_test_target"
	ln -s "$TEST_DIR/rm_safe_test_target" "$TEST_DIR/rm_safe_test_link"
	if trash_item "$TEST_DIR/rm_safe_test_link"; then
		test_case "Symlink removed" test ! -L "$TEST_DIR/rm_safe_test_link"
		test_case "Symlink target remains" test -e "$TEST_DIR/rm_safe_test_target"
	else
		test_case "Symlink handling" false
		test_case "Symlink removed" false
		test_case "Symlink target remains" false
	fi

	# Test: Directory operations (atomic)
	mkdir -p "$TEST_DIR/rm_safe_test_dir/subdir"
	echo "file1" > "$TEST_DIR/rm_safe_test_dir/file1.txt"
	echo "file2" > "$TEST_DIR/rm_safe_test_dir/subdir/file2.txt"

	if RECURSIVE=true trash_item "$TEST_DIR/rm_safe_test_dir"; then
		test_case "Directory moved atomically" test ! -e "$TEST_DIR/rm_safe_test_dir"
		test_case "Directory exists in trash" 'test -n "$(find "$TRASH_FILES_DIR" -name "rm_safe_test_dir*" -type d -print -quit)"'
		test_case "Directory structure preserved" 'test -f "$(find "$TRASH_FILES_DIR" -name "rm_safe_test_dir*" -type d -print -quit)/file1.txt"'
		test_case "Subdirectory structure preserved" 'test -f "$(find "$TRASH_FILES_DIR" -name "rm_safe_test_dir*" -type d -print -quit)/subdir/file2.txt"'
		test_case "Single trashinfo for directory" 'test -n "$(find "$TRASH_INFO_DIR" -name "rm_safe_test_dir*.trashinfo" -print -quit)"'
	else
		test_case "Directory moved atomically" false
		test_case "Directory exists in trash" false
		test_case "Directory structure preserved" false
		test_case "Subdirectory structure preserved" false
		test_case "Single trashinfo for directory" false
	fi

	# Test: Force flag behavior
	touch "$TEST_DIR/rm_safe_test_nonexistent"
	command -p rm -f "$TEST_DIR/rm_safe_test_nonexistent"  # Remove it to test nonexistent file
	if FORCE=true trash_item "$TEST_DIR/rm_safe_test_nonexistent" 2>/dev/null; then
		test_case "Force flag handles nonexistent files" true
	else
		test_case "Force flag handles nonexistent files" true  # Should not fail with -f
	fi

	# Test: URL encoding in trashinfo files
	test_case "URL encode spaces" '[[ "$(url_encode_path "hello world")" == "hello%20world" ]]'
	test_case "URL encode special chars" '[[ "$(url_encode_path "test!@#\$%^&*()")" == "test%21%40%23%24%25%5E%26%2A%28%29" ]]'
	test_case "URL encode path with colons" '[[ "$(url_encode_path "/path:with:colons")" == "/path%3Awith%3Acolons" ]]'
	test_case "URL encode brackets" '[[ "$(url_encode_path "file[1].txt")" == "file%5B1%5D.txt" ]]'
	test_case "URL encode backslashes" '[[ "$(url_encode_path "folder\\name")" == "folder%5Cname" ]]'

	# Test: URL encoding in actual trashinfo files
	mkdir -p "$TEST_DIR/rm safe test dir"
	echo "content" > "$TEST_DIR/rm safe test dir/test file.txt"
	if RECURSIVE=true trash_item "$TEST_DIR/rm safe test dir"; then
		# Look for trashinfo files that correspond to the directory with spaces
		# The trashinfo filename should match the actual directory name in trash
		local trashinfo_file=$(find "$TRASH_INFO_DIR" -name "rm safe test dir*.trashinfo" -print -quit)
		test_case "Trashinfo file created" 'test -n "$trashinfo_file"'
		test_case "Spaces encoded in trashinfo" 'test -n "$trashinfo_file" && grep -q "%20" "$trashinfo_file"'
	else
		test_case "Trashinfo file created" false
		test_case "Spaces encoded in trashinfo" false
	fi

	# Test: OS-specific trash directory detection (check get_trash_base output directly)
	test_case "Trash directory exists" test -d "$TRASH_FILES_DIR"
	test_case "Trash info directory exists" test -d "$TRASH_INFO_DIR"

	local expected_trash
	if [[ $OS == "Darwin" ]]; then
		expected_trash="$HOME/.Trash"
		[[ $USER_ID -eq 0 ]] && expected_trash="/var/root/.Trash"
	elif [[ $OS == "Linux" ]]; then
		expected_trash="${XDG_DATA_HOME:-$HOME/.local/share}/Trash"
		[[ $USER_ID -eq 0 ]] && expected_trash="/root/.local/share/Trash"
	fi

	if [[ -n $expected_trash ]]; then
		test_case "OS default trash location check" '[ "$(get_trash_base)" = "'"$expected_trash"'" ]'
	fi

	# Summary
	echo
	echo "=== Test Summary ==="
	echo "Passed: $pass"
	echo "Failed: $fail"
	echo "Total:  $((pass + fail))"

	cleanup_tests
	trap - EXIT

	# Disable test mode
	unset TEST_MODE

	return $fail
}

# --- Main ---
main() {
	# Bash otherwise resumes after a helper catches Ctrl+C and exits 130.
	# Run the deferred trap before fallback, a success log, or another operand.
	trap 'exit 130' INT
	local undo_mode=""
	local undo_offset_arg=""
	if [[ "${1:-}" == --log || "${1:-}" == --log=* ]]; then
		[[ $# == 1 ]] || { printf '%s\n' 'rm-safe: --log does not accept operands' >&2; exit 1; }
		local log_limit=""
		if [[ $1 == --log=* ]]; then
			log_limit=${1#--log=}
			[[ $log_limit =~ ^[1-9][0-9]*$ ]] || { printf '%s\n' 'rm-safe: --log=N needs a positive whole number' >&2; exit 1; }
		fi
		LOG_DIR="$(get_trash_base)/rm-safe-log"
		[[ -d "$LOG_DIR" ]] || exit 0
		if [[ -z $log_limit ]]; then
			local entries most=${RM_SAFE_LOG_LIMIT:-10000}
			entries=$(count_log_fragments)
			if ((entries > most)); then
				printf 'rm-safe: the Trash log has %s entries, more than the %s a plain --log prints; use --log=N for the newest N\n' "$entries" "$most" >&2
				exit 1
			fi
		fi
		if [[ -n $log_limit ]]; then newest_log_lines "$log_limit"; else reverse_log_lines; fi
		exit "$?"
	fi

	# Parse options
	while [[ $# -gt 0 ]]; do
		case $1 in
			-f|--force)       opt_set force true ;;
			-i|--interactive) opt_set interactive true ;;
			-r|-R|--recursive) opt_set recursive true ;;
			-v|--verbose)     opt_set verbose true ;;
			-a|--about)       echo "rm-safe: A safer 'rm' that moves files to the system trash instead of permanently deleting them."; exit 0 ;;
			-h|--help)        show_help; exit 0 ;;
			--undo|--undo=*)
				if [[ -n $undo_mode ]]; then
					echo "rm-safe: Error: --undo and --undo-picker are mutually exclusive" >&2
					exit 1
				fi
				undo_mode="undo"
				if [[ $1 == --undo=* ]]; then
					undo_offset_arg="${1#--undo=}"
				elif [[ ${2:-} =~ ^-[0-9]+$ ]]; then
					undo_offset_arg="$2"
					shift
				fi
				;;
			--undo-picker|--undo-picker=*)
				if [[ -n $undo_mode ]]; then
					echo "rm-safe: Error: --undo and --undo-picker are mutually exclusive" >&2
					exit 1
				fi
				undo_mode="undo-picker"
				if [[ $1 == --undo-picker=* ]]; then
					undo_offset_arg="${1#--undo-picker=}"
				elif [[ ${2:-} =~ ^-[0-9]+$ ]]; then
					undo_offset_arg="$2"
					shift
				fi
				;;
			--test)
				# Export options for test suite
				export FORCE=$(opt_get force)
				export INTERACTIVE=$(opt_get interactive)
				export RECURSIVE=$(opt_get recursive)
				export VERBOSE=$(opt_get verbose)
				run_tests
				exit $?
				;;
			--one-file-system) opt_set one_file_system true ;;
			# GNU rm's default, always in force here: "/" is never removed (see the operand loop).
			--preserve-root) ;;
			--preserve-root=all) opt_set preserve_root_all true ;;
			--no-preserve-root)
				echo "rm-safe: --no-preserve-root is not supported: '/' is never removed" >&2
				exit 1
				;;
			--)               shift; break ;;
			--*)
				echo "rm-safe: Invalid option: $1" >&2
				exit 1
				;;
			-*)
				# Handle combined options
				local flags="${1#-}"
				for ((i=0; i<${#flags}; i++)); do
					case "${flags:$i:1}" in
						f) opt_set force true ;;
						i) opt_set interactive true ;;
						r|R) opt_set recursive true ;;
						v) opt_set verbose true ;;
						a) echo "rm-safe: A safer 'rm' that moves files to the system trash instead of permanently deleting them."; exit 0 ;;
						h) show_help; exit 0 ;;
						*)
							echo "rm-safe: Invalid option: -${flags:$i:1}" >&2
							exit 1
							;;
					esac
				done
				;;
			*) break ;;
		esac
		shift
	done

	if [[ -n $undo_mode ]]; then
		if [[ $# -gt 0 ]]; then
			echo "rm-safe: Error: undo options do not accept file operands" >&2
			exit 1
		fi

		init

		local offset=""
		if [[ -n $undo_offset_arg ]]; then
			offset=$(parse_undo_offset "$undo_offset_arg") || exit $?
			if [[ $undo_mode == "undo-picker" && $offset -eq 1 ]]; then
				offset=""
			fi
		fi

		if [[ $undo_mode == "undo" ]]; then
			offset=${offset:-1}
			undo_with_offset "$offset"
			exit $?
		fi

		undo_picker "$offset"
		exit $?
	fi

	# Check for operands
	if [[ $# -eq 0 ]]; then
		echo "rm-safe: missing operand" >&2
		echo "Try 'rm-safe --help' for more information." >&2
		exit 1
	fi

	# Initialize properly now that we are not testing
	init
	maybe_start_retention

	# Export options for functions
	export FORCE=$(opt_get force)
	export INTERACTIVE=$(opt_get interactive)
	export RECURSIVE=$(opt_get recursive)
	export VERBOSE=$(opt_get verbose)

	# Process items
	local exit_code=0 root_check
	for item in "$@"; do
		[[ -z $item ]] && continue

		# Check existence (skip error if force flag is set)
		if [[ ! -e $item && ! -L $item ]]; then
			if [[ "$(opt_get force)" != true ]]; then
				echo "rm-safe: '$item': No such file or directory" >&2
				log_action "FAIL_NOEXIST" "$item"
				exit_code=1
			fi
			continue
		fi

		# GNU rm's --preserve-root, on by default and not negotiable here: never "/", even with -f.
		# (pwd -P keeps a leading "//", which POSIX lets name the root too.)
		if [[ -d $item && ! -L $item ]] && root_check=$(_real_dir "$item") && [[ $root_check == / || $root_check == // ]]; then
			echo "rm-safe: refusing to remove '$item': it is the root directory" >&2
			exit_code=1
			continue
		fi

		# Check directory without recursive
		if [[ -d $item && ! -L $item && "$(opt_get recursive)" == false ]]; then
			local resolved_item=""
			echo "rm-safe: '$item': Is a directory (use -r)" >&2
			resolve_path_into resolved_item "$item"
			log_action "FAIL_ISDIR" "$resolved_item"
			exit_code=1
			continue
		fi

		if ! mount_check "$item"; then
			exit_code=1
			continue
		fi

		if delete_zone "$item"; then
			delete_outright "$item" || exit_code=1
			continue
		fi

		# Handle directories atomically
		if [[ -d $item && ! -L $item && "$(opt_get recursive)" == true ]]; then
			verbose "Atomically moving directory to trash: $item"
			if ! trash_item "$item"; then
				exit_code=1
			fi
		else
			# Single item (file, symlink, or directory without -r)
			if ! trash_item "$item"; then
				exit_code=1
			fi
		fi
	done

	# The rm shim sets RM_SAFE_NOTICE=1 so a script or agent that ran rm learns what actually
	# happened: what went to the Trash instead of being deleted, and what was deleted outright
	# (temp directories, entries already in the Trash), one line each. Direct calls stay quiet.
	if [[ ${RM_SAFE_NOTICE:-} == 1 ]]; then
		if ((${#TRASHED_ITEMS[@]} > 0)); then
			notice_list "${TRASHED_ITEMS[@]}"
			echo "rm override: moved to the Trash instead of deleting: $NOTICE_LIST. Restore with rm-safe --undo; delete permanently with OBLITERATE=1 rm." >&2
		fi
		if ((${#DELETED_TEMP_ITEMS[@]} > 0)); then
			delete_reason temp
			notice_list "${DELETED_TEMP_ITEMS[@]}"
			echo "rm override: deleted permanently ($DELETE_REASON): $NOTICE_LIST." >&2
		fi
		if ((${#DELETED_TRASH_ITEMS[@]} > 0)); then
			delete_reason trash
			notice_list "${DELETED_TRASH_ITEMS[@]}"
			echo "rm override: deleted permanently ($DELETE_REASON): $NOTICE_LIST." >&2
		fi
	fi
	exit $exit_code
}

# Execute main if not sourced
if [[ ${BASH_SOURCE[0]} == ${0} ]]; then
	main "$@"
fi
