`timescale 1ns/1ps
`include "common.vh"

// Combinational operand routing between FeatureReadEngine/parameter RAMs and
// the preserved ALU interface. Verilog-2001 packed ports.
module OperandAlign_v3 (
    input  wire                                      feature_valid,
    input  wire                                      issue_valid,
    input  wire [`ALU_CFG_BITS-2:0]                  issue_alu_op,
    input  wire                                      issue_s2_valid,
    input  wire                                      issue_relu_en,

    input  wire [`LDM_COUNT*`WORD_BITS-1:0]          feature_data_0,
    input  wire [`LDM_COUNT*`WORD_BITS-1:0]          feature_data_1,
    input  wire [`LDM_COUNT*`WORD_BITS-1:0]          feature_data_2,
    input  wire signed [`WORD_BITS-1:0]              weight_data,
    input  wire signed [`WORD_BITS-1:0]              bias_data,

    output reg                                       operand_valid,
    output reg  [`ALU_CFG_BITS-2:0]                  operand_alu_op,
    output reg                                       operand_s2_valid,
    output reg                                       operand_relu_en,
    output wire [`LDM_COUNT*`WORD_BITS-1:0]          operand_s0,
    output wire [`LDM_COUNT*`WORD_BITS-1:0]          operand_s1,
    output wire [`LDM_COUNT*`WORD_BITS-1:0]          operand_s2
);

    wire signed [`WORD_BITS-1:0] feature_data_0_lane [0:`LDM_COUNT-1];
    wire signed [`WORD_BITS-1:0] feature_data_1_lane [0:`LDM_COUNT-1];
    wire signed [`WORD_BITS-1:0] feature_data_2_lane [0:`LDM_COUNT-1];
    reg  signed [`WORD_BITS-1:0] operand_s0_lane     [0:`LDM_COUNT-1];
    reg  signed [`WORD_BITS-1:0] operand_s1_lane     [0:`LDM_COUNT-1];
    reg  signed [`WORD_BITS-1:0] operand_s2_lane     [0:`LDM_COUNT-1];

    integer lane_index;
    genvar g;

    generate
        for (g = 0; g < `LDM_COUNT; g = g + 1) begin : gen_pack
            assign feature_data_0_lane[g] = feature_data_0[g*`WORD_BITS +: `WORD_BITS];
            assign feature_data_1_lane[g] = feature_data_1[g*`WORD_BITS +: `WORD_BITS];
            assign feature_data_2_lane[g] = feature_data_2[g*`WORD_BITS +: `WORD_BITS];
            assign operand_s0[g*`WORD_BITS +: `WORD_BITS] = operand_s0_lane[g];
            assign operand_s1[g*`WORD_BITS +: `WORD_BITS] = operand_s1_lane[g];
            assign operand_s2[g*`WORD_BITS +: `WORD_BITS] = operand_s2_lane[g];
        end
    endgenerate

    always @(*) begin
        operand_valid    = feature_valid && issue_valid;
        operand_alu_op   = issue_alu_op;
        operand_s2_valid = operand_valid && issue_s2_valid;
        operand_relu_en  = operand_valid && issue_relu_en;

        for (lane_index = 0; lane_index < `LDM_COUNT;
             lane_index = lane_index + 1) begin
            operand_s0_lane[lane_index] = {`WORD_BITS{1'b0}};
            operand_s1_lane[lane_index] = {`WORD_BITS{1'b0}};
            operand_s2_lane[lane_index] = {`WORD_BITS{1'b0}};
            case (issue_alu_op)
                `EXE_MAC: begin
                    operand_s0_lane[lane_index] = feature_data_0_lane[lane_index];
                    operand_s1_lane[lane_index] = weight_data;
                    operand_s2_lane[lane_index] = bias_data;
                end
                `EXE_MP: begin
                    operand_s0_lane[lane_index] = feature_data_0_lane[lane_index];
                    operand_s1_lane[lane_index] = feature_data_1_lane[lane_index];
                    operand_s2_lane[lane_index] = feature_data_2_lane[lane_index];
                end
                `EXE_COPY: begin
                    operand_s0_lane[lane_index] = feature_data_0_lane[lane_index];
                    // ALU.v forces S1 to fixed-point 1.0 for EXE_COPY.
                    operand_s1_lane[lane_index] = {`WORD_BITS{1'b0}};
                    operand_s2_lane[lane_index] = {`WORD_BITS{1'b0}};
                end
                default: begin
                    operand_s0_lane[lane_index] = {`WORD_BITS{1'b0}};
                    operand_s1_lane[lane_index] = {`WORD_BITS{1'b0}};
                    operand_s2_lane[lane_index] = {`WORD_BITS{1'b0}};
                end
            endcase
        end
    end

endmodule
