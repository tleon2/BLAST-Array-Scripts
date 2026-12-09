#!/usr/bin/env bash
# =============================================================================
# 02_submit_blast_array.sh
# SLURM job array — runs one blastn job per FASTA chunk in parallel.
# Submit with:  sbatch 02_submit_blast_array.sh
# =============================================================================

###CONFIG (edit these) 
CHUNK_DIR="/path"             # same as in 01_split_fasta.sh
RESULTS_DIR="/path"   # where per-chunk results are written
DB="/path"  # path to BLAST DB (without file extension)
THREADS=${SLURM_CPUS_PER_TASK}         # inherits from #SBATCH --cpus-per-task

# blastn output format — tabular with common fields (change if needed)
OUTFMT="6 qseqid sseqid pident length mismatch gapopen qstart qend sstart send evalue bitscore staxid stitle qlen qcovhsp qcovus"

# blastn thresholds (adjust as appropriate)
EVALUE="1e-5"
PERC_IDENTITY=80                        # minimum % identity (0 to disable: remove flag below)
MAX_TARGET_SEQS=10                       # max hits per query
#

set -euo pipefail

mkdir -p "${RESULTS_DIR}" logs

# Zero-pad the array index to match chunk filenames (chunk_000000.fasta …)
CHUNK_ID=$(printf "%06d" "${SLURM_ARRAY_TASK_ID}")
CHUNK_FILE="${CHUNK_DIR}/chunk_${CHUNK_ID}.fasta"
OUT_FILE="${RESULTS_DIR}/blast_${CHUNK_ID}.tsv"

if [[ ! -f "${CHUNK_FILE}" ]]; then
    echo "ERROR: chunk file not found: ${CHUNK_FILE}"
    exit 1
fi

echo "[$(date)] Job array index : ${SLURM_ARRAY_TASK_ID}"
echo "  Chunk file  : ${CHUNK_FILE}"
echo "  Output file : ${OUT_FILE}"
echo "  Threads     : ${THREADS}"

blastn \
    -query        "${CHUNK_FILE}" \
    -db           "${DB}" \
    -out          "${OUT_FILE}" \
    -outfmt       "${OUTFMT}" \
    -evalue       "${EVALUE}" \
    -perc_identity "${PERC_IDENTITY}" \
    -max_target_seqs "${MAX_TARGET_SEQS}" \
    -max_hsps 1 \
    -num_threads  "${THREADS}"

echo "[$(date)] Finished chunk ${CHUNK_ID}."
