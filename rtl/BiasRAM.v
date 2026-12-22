`timescale 1ns/1ps
`include "common.vh"

// Bias RAM: 128 entries x 16 bits; 112 entries are loaded.
//   - Define USE_GPDK_SRAM for Cadence GPDK045 synthesis/PnR: maps directly
//     to one native GPDK045 MEM2_128X16 dual-port hard SRAM macro.
//   - Default uses behavioral synchronous array for simulation.
module BiasRAM (
    input  wire                          clk,

    input  wire                          load_en,
    input  wire                          load_we,
    input  wire [`BIAS_ADDR_BITS-1:0]    load_addr,
    input  wire [`WORD_BITS-1:0]         load_data,

    input  wire                          read_en,
    input  wire [`BIAS_ADDR_BITS-1:0]    read_addr,
    output wire signed [`WORD_BITS-1:0]  read_data
);

`ifdef USE_GPDK_SRAM
    wire        load_fire = load_en && load_we;
    wire [15:0] unused_q1;
    wire [15:0] macro_q2;

    MEM2_128X16 u_bias_sram (
        .CK1 (clk),
        .CE1 (load_fire),
        .WE1 (load_fire),
        .A1  (load_addr),
        .D1  (load_data),
        .Q1  (unused_q1),
        .CK2 (clk),
        .CE2 (read_en),
        .WE2 (1'b0),
        .A2  (read_addr),
        .D2  (16'd0),
        .Q2  (macro_q2)
    );

    assign read_data = $signed(macro_q2);
`else
    (* ram_style = "distributed" *)
    reg [`WORD_BITS-1:0] memory [0:(1 << `BIAS_ADDR_BITS)-1];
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
