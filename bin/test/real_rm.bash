# Sourced by the test suites: find the system rm for fixture setup and cleanup.
#
# A bare `rm` on PATH can be this repository's shim or an installed copy of it,
# which moves fixtures into the developer's real Trash instead of deleting them.
# NixOS has no /bin/rm, so a "/bin/rm, else whatever rm is on PATH" lookup lands
# on the shim there. The default order matches the shim's OBLITERATE=1 lookup;
# the Nix build sandbox has neither path, only coreutils on PATH.
#
# Usage: real_rm [CANDIDATE...]   prints the first executable candidate that is
# not an rm-safe shim, then tries `command -v rm`; fails if none qualifies.
real_rm() {
	local candidate
	(($# > 0)) || set -- /run/current-system/sw/bin/rm /bin/rm
	for candidate in "$@" "$(command -v rm 2>/dev/null)"; do
		[[ -n $candidate && -x $candidate && ! -d $candidate ]] || continue
		# The shim, its Nix wrapper and both implementations all name rm-safe;
		# coreutils and BSD rm do not.
		grep -qs -- rm-safe "$candidate" && continue
		printf '%s\n' "$candidate"
		return 0
	done
	echo "real_rm: no system rm found (only rm-safe shims); refusing to run tests that would fill the Trash" >&2
	return 1
}
