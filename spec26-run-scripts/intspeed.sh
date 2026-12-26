#!/bin/bash

# Defaults
num_threads=1
counters=0

function usage
{
    echo "usage: intspeed.sh <benchmark-name> [-H | -h | --help] [--threads <int>] [--workload <int>]"
    echo "   benchmark-name: the spec run directory with binary and inputs"
    echo "   threads: number of OpenMP threads to use. Default: ${num_threads}"
    echo "   workload: which workload number to run. Leaving this unset runs all."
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
        --workload)
            shift;
            workload_num=$1
            ;;
        --threads)
            shift;
            num_threads=$1
            ;;
        --counters)
            counters=1;
            ;;
        -h | -H | -help)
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
export OMP_NUM_THREADS=$num_threads
output_dir=${SPEC_OUTPUT_DIR:-$HOME/output}
mkdir -p "$output_dir" || exit 1
. "$work_dir/collect-results.sh" || exit 1

if [ -z "$workload_num" ]; then
    runscript="run.sh"
    echo "Starting speed $bmark_name run with $OMP_NUM_THREADS threads"
else
    runscript="run_workload${workload_num}.sh"
    echo "Starting speed $bmark_name (workload ${workload_num}) run with $OMP_NUM_THREADS threads"
fi

# In some systems we might not support for our counter program; so optionally disable it 
if [ -z "$DISABLE_COUNTERS" -a "$counters" -ne 0 ]; then
    start_counters
fi

# Actually start the workload
cd "$work_dir/${bmark_name}" || exit 1

if [ -z "$workload_num" ]; then
    full_name=${bmark_name}
else
    full_name=${bmark_name}_${workload_num}
fi

state_dir=$(mktemp -d /tmp/spec-capture.XXXXXX) || exit 1
spec_capture_begin "$PWD" "$state_dir" || exit 1

# busybox has a bug in time where escape characters (e.g. \n) are not
# interpreted correctly, we have to put the CSV header in manually
echo "name,RealTime,UserTime,KernelTime" > "$output_dir/${full_name}.csv"
/usr/bin/time -a -o "$output_dir/${full_name}.csv" -f "${full_name},%e,%U,%S" \
    "./${runscript}" > "$output_dir/${full_name}.out" 2> "$output_dir/${full_name}.err"
benchmark_status=$?
printf '%s\n' "$benchmark_status" > "$output_dir/${full_name}.exitcode"

if [ -z "$DISABLE_COUNTERS" -a "$counters" -ne 0 ]; then
    stop_counters
fi

# Keep collection outside the timed benchmark interval, including failed runs.
spec_capture_collect "$PWD" "$state_dir" "$output_dir/${full_name}.files"
collection_status=$?
printf '%s\n' "$collection_status" > "$output_dir/${full_name}.collection-status"
if [ "$benchmark_status" -ne 0 ]; then
    exit "$benchmark_status"
fi
exit "$collection_status"
