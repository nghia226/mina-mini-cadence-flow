`timescale 1ns/1ps
`include "common.vh"

// Weight RAM: 4096 entries x 16 bits; 3036 entries are loaded.
//   - Define USE_GPDK_SRAM for Cadence GPDK045 synthesis/PnR: maps directly
//     to one native GPDK045 MEM1_4096X32 hard SRAM macro (low 16 bits used).
//   - Default (without USE_GPDK_SRAM) uses behavioral synchronous array for
//     simulation. Read latency is 1 clock cycle in both modes.
module WeightRAM (
    input  wire                            clk,

    input  wire                            load_en,
    input  wire                            load_we,
    input  wire [`WEIGHT_ADDR_BITS-1:0]    load_addr,
    input  wire [`WORD_BITS-1:0]           load_data,

    input  wire                            read_en,
    input  wire [`WEIGHT_ADDR_BITS-1:0]    read_addr,
    output wire signed [`WORD_BITS-1:0]    read_data
);

`ifdef USE_GPDK_SRAM
    wire        load_fire = load_en && load_we;
    wire        macro_ce  = load_fire || read_en;
    wire [11:0] macro_a   = load_fire ? load_addr : read_addr;
    wire [31:0] macro_d   = {16'd0, load_data};
    wire [31:0] macro_q;

    MEM1_4096X32 u_weight_sram (
        .CK (clk),
        .CE (macro_ce),
        .WE (load_fire),
        .A  (macro_a),
        .D  (macro_d),
        .Q  (macro_q)
    );

    assign read_data = $signed(macro_q[15:0]);
`else
    (* ram_style = "distributed" *)
    reg [`WORD_BITS-1:0] memory [0:(1 << `WEIGHT_ADDR_BITS)-1];
    reg signed [`WORD_BITS-1:0] read_data_rg;

    always @(posedge clk) begin
        if (load_en && load_we)
            memory[load_addr] <= load_data;
    end

    always @(posedge clk) begin
        if (read_en)
            read_data_rg <= memory[read_addr];
    end

    assign read_data = read_data_rg;
`endif

endmodule
