#=========================================================
# Tier-1 Leaf Macro PnR & Export: LUTRAM64_2R1W (Cadence EDI 13.10)
# Uses Metal1..Metal4 so Metal5..Metal8 stay free for Tier2/Top
#=========================================================
set PROJ  /mnt/hgfs/exchange/mina_mini_cadence
set GPDK  /home/buet/cadence/EDI/share/FoundationFlows/EXAMPLES/PROTO/LIBS/GPDK/LIBS/GPDK045
set BLOCK LUTRAM64_2R1W

setMultiCpuUsage -localCpu 1

set init_mmmc_file $PROJ/tier1/LUTRAM64_2R1W/mmmc.tcl
set init_top_cell  $BLOCK
set init_verilog   $PROJ/tier1/LUTRAM64_2R1W/output/LUTRAM64_2R1W_syn.v
set init_lef_file  [list $GPDK/gsclib045.lef]
set init_pwr_net   VDD
set init_gnd_net   VSS
init_design

setAnalysisMode -analysisType onChipVariation -cppr both
floorPlan -site CoreSite -r 1.0 0.60 6 6 6 6
puts "STEP_LUTRAM: 1_FLOORPLAN_OK"

# Power Plan (Metal3/Metal4 rings + vertical M4 stripes + M1 rails)
deleteAllPowerPreroutes
globalNetConnect VDD -type pgpin -pin VDD -all
globalNetConnect VSS -type pgpin -pin VSS -all
globalNetConnect VDD -type tiehi -all
globalNetConnect VSS -type tielo -all
applyGlobalNets

addRing -nets {VDD VSS} -type core_rings -follow core \
    -layer {top Metal3 bottom Metal3 left Metal4 right Metal4} \
    -width 1.2 -spacing 0.8 -offset 0.5 \
    -stacked_via_top_layer Metal4 -stacked_via_bottom_layer Metal1

addStripe -nets {VDD VSS} -layer Metal4 -direction vertical \
    -width 0.8 -spacing 0.8 -set_to_set_distance 30 -start_from left -start_x 10 \
    -stacked_via_top_layer Metal4 -stacked_via_bottom_layer Metal1

sroute -connect {corePin} -layerChangeRange {Metal1 Metal4} -nets {VDD VSS} \
    -allowJogging true -allowLayerChange true
puts "STEP_LUTRAM: 2_POWER_OK"

# Place
setPlaceMode -timingDriven true -congEffort auto
placeDesign
puts "STEP_LUTRAM: 3_PLACE_OK"

# CTS + Post-CTS Opt
createClockTreeSpec \
    -bufferList {CLKBUFX2 CLKBUFX4 CLKBUFX8 CLKBUFX12 CLKBUFX16 CLKBUFX20 CLKINVX1 CLKINVX2 CLKINVX4 CLKINVX8} \
    -file $PROJ/tier1/LUTRAM64_2R1W/clock.ctstch
clockDesign -specFile $PROJ/tier1/LUTRAM64_2R1W/clock.ctstch -outDir $PROJ/tier1/LUTRAM64_2R1W/reports/cts
optDesign -postCTS -drv
optDesign -postCTS -hold
puts "STEP_LUTRAM: 4_CTS_OK"

# Route (Metal1..Metal4 only) + Post-Route Opt
setNanoRouteMode -routeWithTimingDriven true
setNanoRouteMode -routeWithSiDriven true
setNanoRouteMode -drouteFixAntenna true
setNanoRouteMode -routeTopRoutingLayer 4
setNanoRouteMode -routeBottomRoutingLayer 1

routeDesign
optDesign -postRoute -drv
optDesign -postRoute -hold
ecoRoute
puts "STEP_LUTRAM: 5_ROUTE_OK"

# Filler
set fillerCells {FILL1 FILL2 FILL4 FILL8 FILL16 FILL32 FILL64}
setFillerMode -corePrefix LUTRAM_FILL -core $fillerCells
addFiller -cell $fillerCells -prefix LUTRAM_FILL -markFixed
puts "STEP_LUTRAM: 6_FILLER_OK"

# Signoff Verify & Reports
verify_drc           -report $PROJ/tier1/LUTRAM64_2R1W/reports/drc_final.rpt
verifyGeometry       -report $PROJ/tier1/LUTRAM64_2R1W/reports/geometry_final.rpt
verifyConnectivity   -type all -report $PROJ/tier1/LUTRAM64_2R1W/reports/connectivity_final.rpt
verifyProcessAntenna -report $PROJ/tier1/LUTRAM64_2R1W/reports/antenna_final.rpt
timeDesign -postRoute       -outDir $PROJ/tier1/LUTRAM64_2R1W/reports -prefix final_setup
timeDesign -postRoute -hold -outDir $PROJ/tier1/LUTRAM64_2R1W/reports -prefix final_hold
report_power         -outfile $PROJ/tier1/LUTRAM64_2R1W/reports/power_final.rpt
summaryReport -noHtml -outfile $PROJ/tier1/LUTRAM64_2R1W/reports/design_summary.rpt

# Export Tier-1 Hard Macro Deliverables into $PROJ/macros/
write_lef_abstract $PROJ/macros/LUTRAM64_2R1W.lef -stripePin -PGpinLayers {Metal3 Metal4} -5.7
do_extract_model -view slow_view $PROJ/macros/LUTRAM64_2R1W_slow.lib
do_extract_model -view fast_view $PROJ/macros/LUTRAM64_2R1W_fast.lib
streamOut $PROJ/macros/LUTRAM64_2R1W.gds -libName DesignLib -units 1000
saveDesign $PROJ/tier1/LUTRAM64_2R1W/output/LUTRAM64_2R1W_final.enc
puts "STEP_LUTRAM: 7_MACRO_EXPORT_OK"
exit
