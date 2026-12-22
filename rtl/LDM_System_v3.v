`timescale 1ns/1ps
`include "common.vh"

// Two-group, 20-bank LDM used as an LDM0/LDM1 ping-pong store.
// Instantiates two LDM_Group_v3 blocks (clean Tier-2 hierarchical macros).
// Verilog-2001 packed ports.
module LDM_System_v3 (
    input  wire                                      CLK,

    input  wire [`LDM_GROUP_BITS-1:0]                primary_rd_group,
    input  wire [`LDM_ADDR_BITS-1:0]                 primary_rd_addr_0,
    input  wire [`LDM_ADDR_BITS-1:0]                 primary_rd_addr_1,
    output reg  [`LDM_COUNT*`WORD_BITS-1:0]          primary_rd_data_0,
    output reg  [`LDM_COUNT*`WORD_BITS-1:0]          primary_rd_data_1,

    input  wire [`LDM_GROUP_BITS-1:0]                secondary_rd_group,
    input  wire [`LDM_ADDR_BITS-1:0]                 secondary_rd_addr,
    output reg  [`LDM_COUNT*`WORD_BITS-1:0]          secondary_rd_data,

    input  wire [`LDM_GROUP_BITS-1:0]                wr_group,
    input  wire [`LDM_COUNT-1:0]                     wr_en,
    input  wire [`LDM_COUNT*`LDM_ADDR_BITS-1:0]      wr_addr,
    input  wire [`LDM_COUNT*`WORD_BITS-1:0]          wr_data
);

    wire [`LDM_ADDR_BITS-1:0] group0_rd_addr_0 =
        (primary_rd_group == 2'd0) ? primary_rd_addr_0 :
        (secondary_rd_group == 2'd0) ? secondary_rd_addr :
        {`LDM_ADDR_BITS{1'b0}};
    wire [`LDM_ADDR_BITS-1:0] group0_rd_addr_1 =
        (primary_rd_group == 2'd0) ? primary_rd_addr_1 :
        {`LDM_ADDR_BITS{1'b0}};

    wire [`LDM_ADDR_BITS-1:0] group1_rd_addr_0 =
        (primary_rd_group == 2'd1) ? primary_rd_addr_0 :
        (secondary_rd_group == 2'd1) ? secondary_rd_addr :
        {`LDM_ADDR_BITS{1'b0}};
    wire [`LDM_ADDR_BITS-1:0] group1_rd_addr_1 =
        (primary_rd_group == 2'd1) ? primary_rd_addr_1 :
        {`LDM_ADDR_BITS{1'b0}};

    wire [`LDM_COUNT*`WORD_BITS-1:0] group0_rd_data_0;
    wire [`LDM_COUNT*`WORD_BITS-1:0] group0_rd_data_1;
    wire [`LDM_COUNT*`WORD_BITS-1:0] group1_rd_data_0;
    wire [`LDM_COUNT*`WORD_BITS-1:0] group1_rd_data_1;

    wire [`LDM_COUNT-1:0] group0_wr_en = (wr_group == 2'd0) ? wr_en : {`LDM_COUNT{1'b0}};
    wire [`LDM_COUNT-1:0] group1_wr_en = (wr_group == 2'd1) ? wr_en : {`LDM_COUNT{1'b0}};

    LDM_Group_v3 ldm_group_0 (
        .CLK       (CLK),
        .rd_addr_0 (group0_rd_addr_0),
        .rd_addr_1 (group0_rd_addr_1),
        .rd_data_0 (group0_rd_data_0),
        .rd_data_1 (group0_rd_data_1),
        .wr_en     (group0_wr_en),
        .wr_addr   (wr_addr),
        .wr_data   (wr_data)
    );

    LDM_Group_v3 ldm_group_1 (
        .CLK       (CLK),
        .rd_addr_0 (group1_rd_addr_0),
        .rd_addr_1 (group1_rd_addr_1),
        .rd_data_0 (group1_rd_data_0),
        .rd_data_1 (group1_rd_data_1),
        .wr_en     (group1_wr_en),
        .wr_addr   (wr_addr),
        .wr_data   (wr_data)
    );

    always @(*) begin
        primary_rd_data_0 = {(`LDM_COUNT*`WORD_BITS){1'b0}};
        primary_rd_data_1 = {(`LDM_COUNT*`WORD_BITS){1'b0}};
        secondary_rd_data = {(`LDM_COUNT*`WORD_BITS){1'b0}};

        if (primary_rd_group == 2'd0) begin
            primary_rd_data_0 = group0_rd_data_0;
            primary_rd_data_1 = group0_rd_data_1;
        end
        else if (primary_rd_group == 2'd1) begin
            primary_rd_data_0 = group1_rd_data_0;
            primary_rd_data_1 = group1_rd_data_1;
        end

        if (secondary_rd_group == 2'd0)
            secondary_rd_data = group0_rd_data_0;
        else if (secondary_rd_group == 2'd1)
            secondary_rd_data = group1_rd_data_0;
    end

endmodule
