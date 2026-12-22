`timescale 1ns/1ps
`include "common.vh"

// Single LDM group: twenty 64x16-bit LUTRAM64_2R1W banks.
// Designed as a clean Tier-2 hierarchical macro boundary for Cadence EDI
// (instantiated twice inside LDM_System_v3 for LDM0 and LDM1).
module LDM_Group_v3 (
    input  wire                                      CLK,

    input  wire [`LDM_ADDR_BITS-1:0]                 rd_addr_0,
    input  wire [`LDM_ADDR_BITS-1:0]                 rd_addr_1,
    output wire [`LDM_COUNT*`WORD_BITS-1:0]          rd_data_0,
    output wire [`LDM_COUNT*`WORD_BITS-1:0]          rd_data_1,

    input  wire [`LDM_COUNT-1:0]                     wr_en,
    input  wire [`LDM_COUNT*`LDM_ADDR_BITS-1:0]      wr_addr,
    input  wire [`LDM_COUNT*`WORD_BITS-1:0]          wr_data
);

    genvar bank_index;
    generate
        for (bank_index = 0; bank_index < `LDM_COUNT;
             bank_index = bank_index + 1) begin : gen_bank
            wire signed [`WORD_BITS-1:0] bank_rd_0;
            wire signed [`WORD_BITS-1:0] bank_rd_1;

            LUTRAM64_2R1W bank (
                .CLK       (CLK),
                .rd_addr_0 (rd_addr_0),
                .rd_addr_1 (rd_addr_1),
                .rd_data_0 (bank_rd_0),
                .rd_data_1 (bank_rd_1),
                .wr_en     (wr_en[bank_index]),
                .wr_addr   (wr_addr[bank_index*`LDM_ADDR_BITS +: `LDM_ADDR_BITS]),
                .wr_data   (wr_data[bank_index*`WORD_BITS +: `WORD_BITS])
            );

            assign rd_data_0[bank_index*`WORD_BITS +: `WORD_BITS] = bank_rd_0;
            assign rd_data_1[bank_index*`WORD_BITS +: `WORD_BITS] = bank_rd_1;
        end
    endgenerate

endmodule
