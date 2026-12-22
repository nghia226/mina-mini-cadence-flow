set PROJ /mnt/hgfs/exchange/mina_mini_cadence
set GPDK /home/buet/cadence/EDI/share/FoundationFlows/EXAMPLES/PROTO/LIBS/GPDK/LIBS/GPDK045
set TECH /home/buet/cadence/EDI/share/FoundationFlows/EXAMPLES/EDI/DESIGN/GPDK/TECH

create_library_set -name slow_set -timing [list \
    $GPDK/timing/slow.lib \
    $PROJ/macros/MEM1_4096X32_slow.lib \
    $PROJ/macros/MEM2_128X16_slow.lib \
    $PROJ/macros/ALU_Array_v3_slow.lib \
    $PROJ/macros/LDM_Group_v3_slow.lib \
]

create_library_set -name fast_set -timing [list \
    $GPDK/timing/fast.lib \
    $PROJ/macros/MEM1_4096X32_slow.lib \
    $PROJ/macros/MEM2_128X16_slow.lib \
    $PROJ/macros/ALU_Array_v3_fast.lib \
    $PROJ/macros/LDM_Group_v3_fast.lib \
]

create_constraint_mode -name func -sdc_files [list $PROJ/tier3/top/output/myip_v1_0_syn.sdc]

create_rc_corner -name rc_worst -cap_table $TECH/capTable -T 125
create_rc_corner -name rc_best  -cap_table $TECH/capTable -T 0

create_delay_corner -name slow_corner -library_set slow_set -rc_corner rc_worst
create_delay_corner -name fast_corner -library_set fast_set -rc_corner rc_best

create_analysis_view -name slow_view -constraint_mode func -delay_corner slow_corner
create_analysis_view -name fast_view -constraint_mode func -delay_corner fast_corner

set_analysis_view -setup {slow_view} -hold {fast_view}
