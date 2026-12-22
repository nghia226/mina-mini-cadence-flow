#!/bin/bash
set -u
PROJ="/mnt/hgfs/exchange/mina_mini_cadence"
DIR="$PROJ/tier1/LUTRAM64_2R1W"
SUM="$DIR/run_lutram_summary.txt"

mkdir -p "$DIR/reports" "$DIR/output" "$PROJ/macros" "$PROJ/tmp"
export TMPDIR="$PROJ/tmp"
export TEMP="$PROJ/tmp"
export TMP="$PROJ/tmp"
export PATH="$HOME/cadence/EDI/bin:$HOME/cadence/IC615/tools/bin:$PATH"
export CDS_LIC_FILE="$HOME/cadence/IC615/ic6151license.dat"

echo "=== Tier-1 Leaf Macro Build: LUTRAM64_2R1W ===" | tee "$SUM"
date | tee -a "$SUM"

echo "[1/2] Synthesis (rc)..." | tee -a "$SUM"
cd "$DIR"
rc -bg -nogui -files "$DIR/syn.tcl" -logfile "$DIR/rc.log" -overwrite < /dev/null > "$DIR/rc.out" 2>&1
echo "rc_exit=$?" | tee -a "$SUM"
if [ ! -s "$DIR/output/LUTRAM64_2R1W_syn.v" ]; then
    echo "ERROR: LUTRAM64_2R1W synthesis failed! Check $DIR/rc.out" | tee -a "$SUM"
    tail -n 25 "$DIR/rc.out" >> "$SUM"
    exit 1
fi

echo "[2/2] PnR + Macro Export (encounter)..." | tee -a "$SUM"
encounter -nowin -init "$DIR/pnr.tcl" -log "$DIR/enc.log" -overwrite < /dev/null > "$DIR/enc.out" 2>&1
echo "enc_exit=$?" | tee -a "$SUM"

echo "" >> "$SUM"
echo "=== MILESTONES ===" >> "$SUM"
grep -E "TIER1_LUTRAM_SYN_OK|STEP_LUTRAM:" "$DIR/rc.out" "$DIR/enc.out" >> "$SUM" 2>&1
echo "" >> "$SUM"
echo "=== SYNTHESIS AREA ===" >> "$SUM"
tail -n 8 "$DIR/reports/syn_area.rpt" >> "$SUM" 2>&1
echo "" >> "$SUM"
echo "=== EXPORTED MACRO FILES ===" >> "$SUM"
ls -lh "$PROJ/macros"/LUTRAM64_2R1W* >> "$SUM" 2>&1
echo "" >> "$SUM"
echo "=== DRC & CONNECTIVITY ===" >> "$SUM"
cat "$DIR/reports/drc_final.rpt" >> "$SUM" 2>&1
grep -A 4 "Begin Summary" "$DIR/reports/connectivity_final.rpt" >> "$SUM" 2>&1
echo "=== DONE ===" | tee -a "$SUM"
date | tee -a "$SUM"
