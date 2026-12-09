# =============================================================================
# 01_split_fasta.sh
# Split a large FASTA file into chunks of READS_PER_CHUNK reads each.
# Run this BEFORE submitting the BLAST array.
# Recommended: run as a short SLURM job or in a screen/tmux session.
# =============================================================================

# ── CONFIG (edit these) ──────────────────────────────────────────────────────
INPUT_FASTA="/path/file.fasta"   # Full path to your input FASTA
CHUNK_DIR="/path"               # Directory to write chunk files
READS_PER_CHUNK=50000                   # 50,000 reads per chunk
# ─────────────────────────────────────────────────────────────────────────────

set -euo pipefail

mkdir -p "${CHUNK_DIR}"

echo "[$(date)] Starting FASTA split: ${INPUT_FASTA}"
echo "  Reads per chunk : ${READS_PER_CHUNK}"
echo "  Output dir      : ${CHUNK_DIR}"

# Each FASTA record is 2 lines (header + sequence).
# awk splits on every READS_PER_CHUNK records.
awk -v chunk_dir="${CHUNK_DIR}" \
    -v rpc="${READS_PER_CHUNK}" '
BEGIN {
    chunk = 0
    rec   = 0
    lines_per_chunk = rpc * 2        # 2 lines per FASTA record
    outfile = sprintf("%s/chunk_%06d.fasta", chunk_dir, chunk)
}
/^>/ {
    # New record starts
    if (rec == rpc) {
        close(outfile)
        chunk++
        rec = 0
        outfile = sprintf("%s/chunk_%06d.fasta", chunk_dir, chunk)
    }
    rec++
}
{
    print > outfile
}
END {
    close(outfile)
    printf "Wrote %d chunks to %s\n", chunk+1, chunk_dir
}
' "${INPUT_FASTA}"

# Count chunks produced
N_CHUNKS=$(ls -1 "${CHUNK_DIR}"/chunk_*.fasta 2>/dev/null | wc -l)
echo "[$(date)] Done. ${N_CHUNKS} chunk files written to ${CHUNK_DIR}."
echo ""
echo "Next step: edit 02_submit_blast_array.sh, set N_CHUNKS=${N_CHUNKS}, then:"
echo "  sbatch 02_submit_blast_array.sh"
