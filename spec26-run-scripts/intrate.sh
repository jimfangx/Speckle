#!/bin/bash

#defaults TODO: Make = number of harts?
copies=1
counters=0

function usage
{
    echo "usage: intrate.sh <benchmark-name> [-H | -h | --help] [--copies <int>] [--workload <int>] [--counters]"
    echo "   benchmark-name: the spec run directory with binary and inputs"
    echo "   copies: number of rate instances to run (2GiB each) Default: ${copies}"
    echo "   counters: if set, runs an hpm_counters instance on each hart"
}

if [ $# -eq 0 -o "$1" == "--help" -o "$1" == "-h" -o "$1" == "-H" ]; then
    usage
    exit 3
fi

bmark_name=$1
shift

while test $# -gt 0
do
   case "$1" in
        --copies)
            shift;
            copies=$1
            ;;
        --counters)
            counters=1;
            ;;
        -h | -H | --help)
            usage
            exit
            ;;
        --*) echo "ERROR: bad option $1"
            usage
            exit 1
            ;;
        *) echo "ERROR: bad argument $1"
            usage
            exit 2
            ;;
    esac
    shift
done

work_dir=$PWD
output_dir=${SPEC_OUTPUT_DIR:-$HOME/output}
mkdir -p "$output_dir" || exit 1
. "$work_dir/collect-results.sh" || exit 1
pids=()
states=()
statuses=()

runscript="run.sh"
echo "Starting rate $bmark_name run with $copies copies"

echo "Creating run directories"
for ((i=0; i<copies; i++)); do
    cp -al "$work_dir/$bmark_name" "$work_dir/copy-$i" || exit 1
    states[$i]=$(mktemp -d /tmp/spec-capture.XXXXXX) || exit 1
    spec_capture_begin "$work_dir/copy-$i" "${states[$i]}" || exit 1
done

# In some systems we might not support for our counter program; so optionally disable it 
if [ -z "$DISABLE_COUNTERS" -a "$counters" -ne 0 ]; then
    start_counters
fi

for ((i=0; i<copies; i++)); do
    cd "$work_dir/copy-$i" || exit 1
    echo "name,RealTime,UserTime,KernelTime,copy" > "$output_dir/${bmark_name}_${i}.csv"
    /usr/bin/time -a -o "$output_dir/${bmark_name}_${i}.csv" -f "${bmark_name},%e,%U,%S,${i}" \
       ./run.sh > "$output_dir/${bmark_name}_${i}.out" 2> "$output_dir/${bmark_name}_${i}.err" &
    pids[$i]=$!
done
sleep 10
while :; do
    running=0
    for pid in "${pids[@]}"; do
        if kill -0 "$pid" 2>/dev/null; then running=1; fi
    done
    if [ "$running" -eq 0 ]; then break; fi
    sleep 10
done
overall_status=0
for ((i=0; i<copies; i++)); do
    wait "${pids[$i]}"
    statuses[$i]=$?
    printf '%s\n' "${statuses[$i]}" > "$output_dir/${bmark_name}_${i}.exitcode"
    if [ "${statuses[$i]}" -ne 0 ] && [ "$overall_status" -eq 0 ]; then
        overall_status=${statuses[$i]}
    fi
done

if [ -z "$DISABLE_COUNTERS" -a "$counters" -ne 0 ]; then
    stop_counters
fi

# Save all copies only after timing/counters stop, including failed commands.
for ((i=0; i<copies; i++)); do
    spec_capture_collect "$work_dir/copy-$i" "${states[$i]}" "$output_dir/${bmark_name}_${i}.files"
    collection_status=$?
    printf '%s\n' "$collection_status" > "$output_dir/${bmark_name}_${i}.collection-status"
    if [ "$collection_status" -ne 0 ] && [ "$overall_status" -eq 0 ]; then
        overall_status=$collection_status
    fi
done
exit "$overall_status"
