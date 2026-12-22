`timescale 1ns/1ps
`include "common.vh"

// Converts raw Conv+ReLU packets into MaxPool3/stride2 rows while reusing the
// look-ahead packet between adjacent rows. Verilog-2001 packed ports.
module FusedPool_v3 (
    input  wire                                      CLK,
    input  wire                                      RST,

    input  wire [`LDM_COUNT*`WORD_BITS-1:0]          input_data,
    input  wire                                      input_valid,
    input  wire                                      input_block_last,
    input  wire                                      input_context_last,
    input  wire [`LDM_GROUP_BITS-1:0]                input_dest_group,
    input  wire [`LDM_ADDR_BITS-1:0]                 input_write_addr,
    input  wire                                      input_fused_pool,
    input  wire [1:0]                                input_pool_phase,
    input  wire                                      input_pool_tail_valid,

    output wire [`LDM_COUNT*`WORD_BITS-1:0]          output_data,
    output reg                                       output_valid,
    output reg                                       output_block_last,
    output reg                                       output_context_last,
    output reg  [`LDM_GROUP_BITS-1:0]                output_dest_group,
    output reg  [`LDM_ADDR_BITS-1:0]                 output_write_addr
);

    wire signed [`WORD_BITS-1:0] input_data_lane  [0:`LDM_COUNT-1];
    reg  signed [`WORD_BITS-1:0] output_data_lane [0:`LDM_COUNT-1];

    reg signed [`WORD_BITS-1:0] raw_buffer [0:39];
    integer capture_index;
    integer output_index;
    reg signed [`WORD_BITS-1:0] value_a;
    reg signed [`WORD_BITS-1:0] value_b;
    reg signed [`WORD_BITS-1:0] value_c;
    reg signed [`WORD_BITS-1:0] value_ab;

    genvar g;
    generate
        for (g = 0; g < `LDM_COUNT; g = g + 1) begin : gen_pack
            assign input_data_lane[g] = input_data[g*`WORD_BITS +: `WORD_BITS];
            assign output_data[g*`WORD_BITS +: `WORD_BITS] = output_data_lane[g];
        end
    endgenerate

    always @(posedge CLK or negedge RST) begin
        if (~RST) begin
            for (capture_index = 0; capture_index < 40;
                 capture_index = capture_index + 1)
                raw_buffer[capture_index] <= 0;
        end
        else if (input_valid && input_fused_pool) begin
            if (input_pool_phase == 2'd0) begin
                for (capture_index = 0; capture_index < `LDM_COUNT;
                     capture_index = capture_index + 1)
                    raw_buffer[capture_index] <= input_data_lane[capture_index];
            end
            else if (input_pool_phase == 2'd1) begin
                for (capture_index = 0; capture_index < `LDM_COUNT;
                     capture_index = capture_index + 1)
                    raw_buffer[`LDM_COUNT + capture_index] <=
                        input_data_lane[capture_index];
            end
            else if (input_pool_phase == 2'd2) begin
                for (capture_index = 0; capture_index < `LDM_COUNT;
                     capture_index = capture_index + 1)
                    raw_buffer[capture_index] <= input_data_lane[capture_index];
            end
        end
    end

    always @(*) begin
        output_valid        = input_valid;
        output_block_last   = input_block_last;
        output_context_last = input_context_last;
        output_dest_group   = input_dest_group;
        output_write_addr   = input_write_addr;

        for (output_index = 0; output_index < `LDM_COUNT;
             output_index = output_index + 1)
            output_data_lane[output_index] = input_data_lane[output_index];

        if (input_fused_pool) begin
            output_valid =
                input_valid &&
                ((input_pool_phase == 2'd2) ||
                 ((input_pool_phase == 2'd1) &&
                  !input_pool_tail_valid));

            if (input_pool_phase == 2'd2) begin
                for (output_index = 0; output_index < `LDM_COUNT;
                     output_index = output_index + 1) begin
                    value_a = raw_buffer[2 * output_index];
                    value_b = raw_buffer[2 * output_index + 1];
                    if (output_index == (`LDM_COUNT - 1))
                        value_c = input_data_lane[0];
                    else
                        value_c = raw_buffer[2 * output_index + 2];

                    value_ab = (value_a > value_b) ? value_a : value_b;
                    output_data_lane[output_index] =
                        (value_ab > value_c) ? value_ab : value_c;
                end
            end
            else if ((input_pool_phase == 2'd1) &&
                     !input_pool_tail_valid) begin
                for (output_index = 0; output_index < `LDM_COUNT;
                     output_index = output_index + 1) begin
                    if ((2 * output_index) < `LDM_COUNT)
                        value_a = raw_buffer[2 * output_index];
                    else
                        value_a =
                            input_data_lane[2 * output_index - `LDM_COUNT];

                    if ((2 * output_index + 1) < `LDM_COUNT)
                        value_b = raw_buffer[2 * output_index + 1];
                    else
                        value_b =
                            input_data_lane[2 * output_index + 1 - `LDM_COUNT];

                    if ((2 * output_index + 2) < `LDM_COUNT)
                        value_c = raw_buffer[2 * output_index + 2];
                    else if ((2 * output_index + 2) <
                             (2 * `LDM_COUNT))
                        value_c =
                            input_data_lane[2 * output_index + 2 - `LDM_COUNT];
                    else
                        value_c = {`WORD_BITS{1'b0}};

                    value_ab = (value_a > value_b) ? value_a : value_b;
                    output_data_lane[output_index] =
                        (value_ab > value_c) ? value_ab : value_c;
                end
            end
        end
    end

endmodule
