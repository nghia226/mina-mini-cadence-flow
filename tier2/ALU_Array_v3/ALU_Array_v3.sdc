# 50 MHz (20 ns) clock constraint for Tier-2 Sub-system Macro: ALU_Array_v3
create_clock -name core_clock -period 20.0 [get_ports CLK]

set non_clk_inputs [remove_from_collection [all_inputs] [get_ports CLK]]
set_input_delay  2.0 -clock core_clock $non_clk_inputs
set_output_delay 2.0 -clock core_clock [all_outputs]

set_false_path -from [get_ports RST]
