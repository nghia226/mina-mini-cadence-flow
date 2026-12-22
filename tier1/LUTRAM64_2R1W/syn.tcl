#=========================================================
# Tier-1 Leaf Macro Synthesis: LUTRAM64_2R1W (Cadence RC v12.10)
#=========================================================
set PROJ  /mnt/hgfs/exchange/mina_mini_cadence
set GPDK  /home/buet/cadence/EDI/share/FoundationFlows/EXAMPLES/PROTO/LIBS/GPDK/LIBS/GPDK045
set BLOCK LUTRAM64_2R1W

set_attribute lib_search_path $GPDK/timing
set_attribute lef_library     $GPDK/gsclib045.lef
set_attribute hdl_search_path $PROJ/rtl
set_attribute library         {slow.lib fast.lib}
set_attribute information_level 6
set_attribute hdl_error_on_blackbox true

read_hdl -v2001 LUTRAM64_2R1W.v
elaborate $BLOCK
read_sdc  $PROJ/tier1/LUTRAM64_2R1W/LUTRAM64_2R1W.sdc

check_design -unresolved
report timing -lint

synthesize -to_mapped -effort medium

report area   > $PROJ/tier1/LUTRAM64_2R1W/reports/syn_area.rpt
report gates  > $PROJ/tier1/LUTRAM64_2R1W/reports/syn_gates.rpt
report timing > $PROJ/tier1/LUTRAM64_2R1W/reports/syn_timing.rpt
report power  > $PROJ/tier1/LUTRAM64_2R1W/reports/syn_power.rpt

write_hdl -mapped > $PROJ/tier1/LUTRAM64_2R1W/output/LUTRAM64_2R1W_syn.v
write_sdc         > $PROJ/tier1/LUTRAM64_2R1W/output/LUTRAM64_2R1W_syn.sdc

puts "TIER1_LUTRAM_SYN_OK"
exit
