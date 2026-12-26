#!/bin/bash
# Sourced by the wrappers. Snapshot names before timing; collect afterwards.

spec_capture_begin() {
    local run_dir=$1 state_dir=$2
    mkdir -p "$state_dir" || return 1
    (cd "$run_dir" && find . \( -type f -o -type l \) -print0) \
        > "$state_dir/inputs" || return 1
    touch "$state_dir/started"
}

spec_capture_collect() {
    local run_dir=$1 state_dir=$2 destination=$3 file relative parent
    local status=0
    local -A inputs=()
    if [[ -e "$destination" ]]; then
        echo "Refusing to mix results with existing artifacts: $destination" >&2
        rm -rf "$state_dir"
        return 1
    fi
    while IFS= read -r -d '' file; do
        inputs["$file"]=1
    done < "$state_dir/inputs"
    mkdir -p "$destination" || return 1
    (cd "$run_dir" && find . \( -type f -o -type l \) -print0) \
        > "$state_dir/finished" || return 1
    : > "$destination/collected-files.list0"
    while IFS= read -r -d '' file; do
        relative=${file#./}
        # Include new files even if they preserve an old timestamp. Include
        # existing inputs rewritten by the benchmark, and script provenance.
        if [[ ! ${inputs["$file"]+present} || "$run_dir/$relative" -nt "$state_dir/started" \
              || "$relative" == run.sh || "$relative" == commands.cmd ]]; then
            parent=${relative%/*}
            if [[ "$parent" != "$relative" ]]; then
                mkdir -p "$destination/$parent" || { status=1; continue; }
            fi
            # Outputs remain in the run directory; hard links avoid requiring
            # a second copy of large generated files on the guest disk.
            if [[ -f "$run_dir/$relative" && ! -L "$run_dir/$relative" ]]; then
                ln "$run_dir/$relative" "$destination/$relative" 2>/dev/null \
                    || cp -p "$run_dir/$relative" "$destination/$relative" \
                    || { status=1; continue; }
            else
                cp -a "$run_dir/$relative" "$destination/$relative" \
                    || { status=1; continue; }
            fi
            printf '%s\0' "$relative" >> "$destination/collected-files.list0"
        fi
    done < "$state_dir/finished"
    rm -rf "$state_dir"
    return "$status"
}
