#!/bin/bash
# =============================================================================
# check_array_jobs.sh
# Loops seff over all tasks in a SLURM array job and summarises completion.
#
# Usage:
#   bash check_array_jobs.sh <ARRAY_JOB_ID> [--min-index N] [--max-index N]
#
# Examples:
#   bash check_array_jobs.sh 123456              # auto-detect task range
#   bash check_array_jobs.sh 123456 --min-index 1 --max-index 50
# =============================================================================

set -euo pipefail

# ── Argument parsing ──────────────────────────────────────────────────────────
if [[ $# -lt 1 ]]; then
    echo "Usage: $0 <ARRAY_JOB_ID> [--min-index N] [--max-index N]"
    exit 1
fi

ARRAY_JOB_ID="$1"
shift

MIN_INDEX=""
MAX_INDEX=""

while [[ $# -gt 0 ]]; do
    case "$1" in
        --min-index) MIN_INDEX="$2"; shift 2 ;;
        --max-index) MAX_INDEX="$2"; shift 2 ;;
        *) echo "Unknown option: $1"; exit 1 ;;
    esac
done

# ── Auto-detect task range from sacct if not provided ─────────────────────────
if [[ -z "$MIN_INDEX" || -z "$MAX_INDEX" ]]; then
    echo "Auto-detecting task indices for job array ${ARRAY_JOB_ID}..."
    TASK_IDS=$(sacct -j "${ARRAY_JOB_ID}" --format=JobID -n -P \
        | grep "^${ARRAY_JOB_ID}_" \
        | sed "s/^${ARRAY_JOB_ID}_//" \
        | grep -E '^[0-9]+$' \
        | sort -n)

    if [[ -z "$TASK_IDS" ]]; then
        echo "ERROR: No tasks found for job array ${ARRAY_JOB_ID}."
        echo "Check that the job ID is correct and that sacct has records for it."
        exit 1
    fi

    MIN_INDEX=$(echo "$TASK_IDS" | head -1)
    MAX_INDEX=$(echo "$TASK_IDS" | tail -1)
    echo "Detected task range: ${MIN_INDEX} – ${MAX_INDEX}"
fi

# ── Counters ──────────────────────────────────────────────────────────────────
total=0
completed=0
failed=0
oom=0        # out-of-memory
timeout=0
running=0
other=0

declare -a oom_jobs=()
declare -a failed_jobs=()
declare -a high_mem_jobs=()   # jobs that completed at 100% memory efficiency

# ── Main loop ─────────────────────────────────────────────────────────────────
echo ""
echo "Checking tasks ${MIN_INDEX} to ${MAX_INDEX} for job array ${ARRAY_JOB_ID}..."
echo "──────────────────────────────────────────────────────────────────"

for i in $(seq "$MIN_INDEX" "$MAX_INDEX"); do
    job_task="${ARRAY_JOB_ID}_${i}"
    total=$((total + 1))

    # Run seff; suppress errors for tasks that weren't submitted
    seff_out=$(seff "$job_task" 2>/dev/null) || { other=$((other + 1)); continue; }

    # Extract State line, e.g. "State: COMPLETED (exit code 0)"
    state_line=$(echo "$seff_out" | grep -i "^State:" || true)
    state=$(echo "$state_line" | awk '{print $2}')

    # Extract memory efficiency line, e.g. "Memory Efficiency: 100.00% of 4.00 GB"
    mem_util=$(echo "$seff_out" | grep -i "Memory Efficiency" || true)

    # Parse out the numeric percentage (e.g. "100.00")
    mem_pct=$(echo "$mem_util" | grep -oP '[\d.]+(?=%)' | head -1 || echo "0")

    case "${state^^}" in
        COMPLETED)
            completed=$((completed + 1))
            # Flag jobs that hit 100% memory efficiency
            if (( $(echo "$mem_pct >= 100.0" | bc -l) )); then
                high_mem_jobs+=("$job_task")
            fi
            ;;
        OUT_OF_ME* | OOM*)
            oom=$((oom + 1))
            oom_jobs+=("$job_task")
            ;;
        FAILED)
            # OOM can also appear as FAILED with exit code 137
            exit_code=$(echo "$state_line" | grep -oP 'exit code \K[0-9]+' || echo "")
            if [[ "$exit_code" == "137" ]]; then
                oom=$((oom + 1))
                oom_jobs+=("$job_task (exit 137 – likely OOM)")
            else
                failed=$((failed + 1))
                failed_jobs+=("$job_task")
            fi
            ;;
        TIMEOUT)
            timeout=$((timeout + 1))
            ;;
        RUNNING | PENDING)
            running=$((running + 1))
            ;;
        *)
            other=$((other + 1))
            ;;
    esac

    # Optional: print per-task summary
    printf "  [%s] %-18s %s\n" "$job_task" "${state:-UNKNOWN}" "$mem_util"

done

# ── Summary ───────────────────────────────────────────────────────────────────
incomplete=$((total - completed))
pct_complete=$(awk "BEGIN {printf \"%.1f\", ($completed/$total)*100}")
pct_incomplete=$(awk "BEGIN {printf \"%.1f\", ($incomplete/$total)*100}")

echo ""
echo "══════════════════════════════════════════════════════════════════"
echo "  SUMMARY for job array ${ARRAY_JOB_ID}"
echo "══════════════════════════════════════════════════════════════════"
printf "  %-25s %d\n"   "Total tasks checked:"   "$total"
printf "  %-25s %d (%.1f%%)\n" "Completed:" "$completed" \
    "$(awk "BEGIN {printf \"%.1f\", ($completed/$total)*100}")"
printf "  %-25s %d (%.1f%%)\n" "Incomplete (total):" "$incomplete" \
    "$(awk "BEGIN {printf \"%.1f\", ($incomplete/$total)*100}")"
echo "  ── Breakdown of incomplete ──────────────────────────────────"
printf "  %-25s %d\n"   "  Out-of-memory (OOM):"  "$oom"
printf "  %-25s %d\n"   "  Failed (other):"        "$failed"
printf "  %-25s %d\n"   "  Timed out:"             "$timeout"
printf "  %-25s %d\n"   "  Still running/pending:" "$running"
printf "  %-25s %d\n"   "  Unknown/no record:"     "$other"
echo "══════════════════════════════════════════════════════════════════"

if [[ ${#high_mem_jobs[@]} -gt 0 ]]; then
    echo ""
    echo "  Tasks that completed at 100% memory efficiency (${#high_mem_jobs[@]} total):"
    echo "  (These sequences may be worth investigating — see note below)"
    for j in "${high_mem_jobs[@]}"; do echo "    • $j"; done
fi

if [[ ${#oom_jobs[@]} -gt 0 ]]; then
    echo ""
    echo "  Out-of-memory tasks:"
    for j in "${oom_jobs[@]}"; do echo "    • $j"; done
fi

if [[ ${#failed_jobs[@]} -gt 0 ]]; then
    echo ""
    echo "  Failed tasks (non-OOM):"
    for j in "${failed_jobs[@]}"; do echo "    • $j"; done
fi

echo ""
echo "Tip: Re-run OOM tasks with a higher --mem value, e.g.:"
echo "  sbatch --mem=16G --array=<failed_indices> your_blast_script.sh"
echo ""
echo "Note: Tasks at 100% memory efficiency completed successfully but were"
echo "  close to their limit. These likely processed longer sequences, which"
echo "  in aDNA workflows may skew toward exogenous/contaminant DNA — worth"
echo "  checking whether their BLAST results differ systematically from the rest."
