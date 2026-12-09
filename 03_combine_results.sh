#!/usr/bin/env bash
# =============================================================================
# 03_combine_results.sh
# Concatenate all per-chunk BLAST TSV results into a single output file,
# retaining ONLY the top hit (highest bitscore) per query sequence.
# Run this AFTER the SLURM job array has completed successfully.
# =============================================================================

# ── CONFIG (edit these) ──────────────────────────────────────────────────────
RESULTS_DIR="/path"       # same as in 02_submit_blast_array.sh
FINAL_OUTPUT="/path/file.tsv"
# ─────────────────────────────────────────────────────────────────────────────

set -euo pipefail

echo "[$(date)] Checking for failed/missing result files..."
CHUNK_FILES=( "${RESULTS_DIR}"/blast_*.tsv )
N_FOUND=${#CHUNK_FILES[@]}

if [[ ${N_FOUND} -eq 0 ]]; then
    echo "ERROR: No result files found in ${RESULTS_DIR}"
    exit 1
fi

echo "  Found ${N_FOUND} result files."

# Optional: warn about any empty result files
N_EMPTY=0
for f in "${CHUNK_FILES[@]}"; do
    [[ ! -s "$f" ]] && echo "  WARNING: empty file: $f" && ((N_EMPTY++)) || true
done
[[ ${N_EMPTY} -gt 0 ]] && echo "  ${N_EMPTY} empty files detected — check corresponding SLURM error logs."

echo "[$(date)] Extracting top hits and concatenating into ${FINAL_OUTPUT} ..."

# 1. Write the header line 
echo -e "qseqid\tsseqid\tpident\tlength\tmismatch\tgapopen\tqstart\tqend\tsstart\tsend\tevalue\tbitscore" \
    > "${FINAL_OUTPUT}"

# 2. Stream all files, sort by qseqid (col 1) then bitscore (col 12, numeric descending), 
#    and pick the first occurrence of each qseqid.
cat "${CHUNK_FILES[@]}" | sort -k1,1 -k12,12nr | awk -F'\t' '!seen[$1]++' >> "${FINAL_OUTPUT}"

TOTAL_HITS=$(( $(wc -l < "${FINAL_OUTPUT}") - 1 )) # subtract header

echo "[$(date)] Done."
echo "  Total top hits retained : ${TOTAL_HITS}"
echo "  Output file             : ${FINAL_OUTPUT}"
