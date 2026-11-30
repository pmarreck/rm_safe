# Tracking support for empty-trash; sourced beside the resolved executable.

write_fragment() {
	local dir ns name
	dir="$log_root/days/$(fmt_epoch "$now" %Y-%m-%d -u)"
	[[ ! -L $log_root && ! -L $log_root/days && ! -L $dir ]] || return 1
	ns=""
	[[ -n ${RM_SAFE_NOW:-} ]] || ns=$(date +%s%N 2>/dev/null)
	[[ $ns =~ ^[0-9]+$ ]] || ns="${now}000000000"
	log_seq=$((log_seq + 1))
	name="$dir/$ns-$(printf '%04d' "$log_seq")-$$-$1"
	mkdir -p "$dir" 2>/dev/null && (set -C && printf '%s\n' "$2" >"$name") 2>/dev/null && FRAGMENT=$name
}

prune_log() {
	local cutoff_day shard name frag ns n
	local batch=()
	cutoff_day=$(fmt_epoch "$cutoff_epoch" %Y-%m-%d -u) || return 0
	is_real_dir "$log_root" || return 0
	if is_real_dir "$log_root/days"; then
		for shard in "$log_root/days"/*; do
			name=${shard##*/}
			[[ $name =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] && is_real_dir "$shard" && [[ $name < $cutoff_day ]] || continue
			n=0
			for frag in "$shard"/*; do n=$((n + 1)); done
			"$real_rm" -rf -- "$shard" && pruned=$((pruned + n))
		done
	fi
	for frag in "$log_root"/*; do
		name=${frag##*/}
		[[ -f $frag && ! -L $frag && $name =~ ^([0-9]{10,})- ]] || continue
		ns=${BASH_REMATCH[1]}
		((10#${ns:0:$((${#ns} - 9))} < cutoff_epoch)) || continue
		batch+=("$frag")
		if ((${#batch[@]} >= 500)); then
			"$real_rm" -f -- "${batch[@]}" && pruned=$((pruned + ${#batch[@]}))
			batch=()
		fi
	done
	if ((${#batch[@]} > 0)); then
		"$real_rm" -f -- "${batch[@]}" && pruned=$((pruned + ${#batch[@]}))
	fi
}

# Inventory every observed origin before selection. Source-only (gio/trash-cli)
# records are retired only when no observed sibling with that origin remains.
TRACK_RAW=() TRACK_REAL=() TRACK_ORIG=() T_TRACK=()
track_candidate() {
  CANDIDATE_TRACK=""
  [[ $retention == false && $dry_run == false ]] || return 0
  local path=$1 orig=$2 root=${ROOTS[current_root]}
  if [[ $3 == true ]]; then path="$root/files/${path##*/}"; path=${path%.trashinfo}; fi
  CANDIDATE_TRACK=${#TRACK_RAW[@]}
  TRACK_RAW+=("$path")
  TRACK_REAL+=("${ROOT_REALS[current_root]}${path#"$root"}")
  TRACK_ORIG+=("$orig")
}

# Never reinterpret an unframed tab/newline path as another log identity.
tracking_fields_safe() {
  local value
  for value in "$@"; do
    [[ $value != *$'\t'* && $value != *$'\n'* && $value != *$'\r'* ]] || return 1
  done
}

# Per-action fragments are immutable. Delete a fragment only when EVERY record
# belongs to confirmed deletions; mixed, malformed and ambiguous legacy history
# stays byte-for-byte intact. No shared fragment is rewritten or locked.
prune_deleted_tracking() (
  trap - EXIT
  local workdir i index root shard name path lines cutoff_utc n=0
  local batch=() scan_dirs=()
  is_real_dir "$log_root" || return 0
  tracking_fields_safe "$log_root" || return 0
  for ((i = 0; i < count; i++)); do [[ ${T_DONE[i]:-false} != true ]] || n=$((n + 1)); done
  ((n > 0)) || return 0
  if ! workdir=$(mktemp -d "${TMPDIR:-/tmp}/empty-trash-history.XXXXXX") ||
    [[ -z $workdir || ! -d $workdir || -L $workdir ]]; then
    echo "$PROG: cannot prepare tracking cleanup; old history retained" >&2; return 1
  fi
  trap '"$real_rm" -rf -- "$workdir"' EXIT
  # The entry's age selected the deletion. Its matching history may be newer;
  # exclude only records created during this run, when a Trash name can be reused.
  cutoff_utc=$(fmt_epoch "$now" %Y-%m-%dT%H:%M:%SZ -u) || return 1
  {
    printf 'C\t%s\n' "$cutoff_utc"
    for ((i = 0; i < ${#TRACK_RAW[@]}; i++)); do
      if tracking_fields_safe "${TRACK_RAW[i]}" "${TRACK_REAL[i]}" "${TRACK_ORIG[i]}"; then
        printf 'I\t%s\t%s\t%s\n' "${TRACK_RAW[i]}" "${TRACK_REAL[i]}" "${TRACK_ORIG[i]}"
      else printf 'U\n'; fi
    done
    for ((i = 0; i < count; i++)); do
      [[ ${T_DONE[i]:-false} == true ]] || continue
      index=${T_TRACK[i]}
      tracking_fields_safe "${TRACK_RAW[index]}" "${TRACK_REAL[index]}" "${TRACK_ORIG[index]}" || continue
      printf 'D\t%s\t%s\t%s\n' "${TRACK_RAW[index]}" "${TRACK_REAL[index]}" "${TRACK_ORIG[index]}"
    done
  } > "$workdir/identities" || return 1
  cat > "$workdir/select.awk" <<'AWK'
BEGIN { FS = "\t" }
FILENAME == ARGV[1] {
  if ($1 == "C") cutoff = $2
  if ($1 == "S") allowed[$2] = 1
  if ($1 == "U") unknown++
  if ($1 == "I") { remaining[$4]++; if ($4 == "N/A") unknown++ }
  if ($1 == "D") { deleted[$2] = $4; deleted[$3] = $4; remaining[$4]--; retired[$4] = 1; if ($4 == "N/A") unknown-- }
  next
}
function removable(line, fields, action, source, target) {
  if (split(line, fields, FS) != 6 || fields[1] !~ /^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$/ || fields[1] >= cutoff) return 0
  action = fields[3]; sub(/^TEST_/, "", action)
  source = fields[4]; target = fields[5]
  if (action == "TRASH_RESTORE") { source = fields[5]; target = fields[4] }
  else if (action !~ /^TRASH_(MANUAL|GIO|TRASHPUT)$/) return 0
  if (target in deleted) return deleted[target] == "N/A" || deleted[target] == source
  return target == "N/A" && source != "N/A" && retired[source] && remaining[source] == 0 && unknown == 0
}
{
  path = $0
  if (path ~ /[\t\r\n]/) next
  parent = path; sub(/[^\/]*$/, "", parent)
  if (!allowed[parent] || seen[path]++) next
  rows = 0; eligible = 1
  while ((status = (getline line < path)) > 0) {
    rows++
    if (!removable(line)) { eligible = 0; break }
  }
  close(path)
  if (status < 0) eligible = 0
  if (rows > 0 && eligible) printf "%s%c", path, 0
}
AWK
  scan_dirs=("$log_root/.")
  if is_real_dir "$log_root/days"; then
    for shard in "$log_root/days"/*; do
      name=${shard##*/}
      [[ $name =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] && is_real_dir "$shard" || continue
      scan_dirs+=("$shard/.")
    done
  fi
  # Starting points end in /. so POSIX find can prune every child directory.
  # Only the flat fragments and recognized day shards belong to rm-safe's log.
  for path in "${scan_dirs[@]}"; do printf 'S\t%s/\n' "$path"; done >> "$workdir/identities"
  if ! find "${scan_dirs[@]}" ! -name . -prune -type f -print > "$workdir/fragments" ||
    ! awk -f "$workdir/select.awk" "$workdir/identities" "$workdir/fragments" > "$workdir/selected"; then
    echo "$PROG: cannot inspect tracking history; old history retained" >&2; return 1
  fi
  [[ -s $workdir/selected ]] || return 0
  lines=$(while IFS= read -r -d '' path; do
    printf '%s\t%s\tEMPTY_TRASH_LOG\t%s\tN/A\tretired tracking fragment\n' "$log_stamp" "$user_name" "$path"
  done < "$workdir/selected")
  write_fragment empty-trash-log "$lines" || {
    echo "$PROG: cannot audit tracking cleanup; old history retained" >&2; return 1;
  }
  while IFS= read -r -d '' path; do
    batch+=("$path")
    if ((${#batch[@]} >= 500)); then
      "$real_rm" -f -- "${batch[@]}" || return 1
      batch=()
    fi
  done < "$workdir/selected"
  if ((${#batch[@]} > 0)); then "$real_rm" -f -- "${batch[@]}" || return 1; fi
)
