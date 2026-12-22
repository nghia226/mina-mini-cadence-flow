# 50 MHz (20 ns) clock constraint for Top-Level Chip: myip_v1_0
create_clock -name s00_axi_aclk -period 20.0 [get_ports s00_axi_aclk]

set_false_path -from [get_ports s00_axi_aresetn]

set non_clk_inputs [remove_from_collection [all_inputs] [get_ports {s00_axi_aclk s00_axi_aresetn}]]
set_input_delay  4.0 -clock s00_axi_aclk $non_clk_inputs
set_output_delay 4.0 -clock s00_axi_aclk [all_outputs]
