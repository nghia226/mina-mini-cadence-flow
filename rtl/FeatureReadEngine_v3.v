`timescale 1ns/1ps
`include "common.vh"

// Two-row feature reader for Conv1D/COPY. Verilog-2001 packed ports.
module FeatureReadEngine_v3 (
    input  wire                                      CLK,
    input  wire                                      RST,

    input  wire                                      req_valid,
    output reg                                       req_ready,
    input  wire [`ALU_CFG_BITS-2:0]                  alu_op,
    input  wire [`LDM_GROUP_BITS-1:0]                source_group,
    input  wire [`N_BITS-1:0]                        n_index,
    input  wire [`Y_BITS-1:0]                        y_index,
    input  wire [`Y_BITS-1:0]                        y_max,
    input  wire [`K_BITS-1:0]                        k_index,
    input  wire [`K_BITS-1:0]                        k_max,
    input  wire [`J_BITS-1:0]                        j_index,
    input  wire [`J_BITS-1:0]                        j_max,
    input  wire [`PAD_BITS-1:0]                      pad_left,
    input  wire [`DILATION_BITS-1:0]                 dilation,
    input  wire                                      fused_pool,
    input  wire [1:0]                                pool_phase,

    output wire [`LDM_GROUP_BITS-1:0]                primary_rd_group,
    output reg  [`LDM_ADDR_BITS-1:0]                 primary_rd_addr_0,
    output reg  [`LDM_ADDR_BITS-1:0]                 primary_rd_addr_1,
    input  wire [`LDM_COUNT*`WORD_BITS-1:0]          primary_rd_data_0,
    input  wire [`LDM_COUNT*`WORD_BITS-1:0]          primary_rd_data_1,

    // Retained for interface compatibility; residual reads are no longer used.
    output wire [`LDM_GROUP_BITS-1:0]                secondary_rd_group,
    output wire [`LDM_ADDR_BITS-1:0]                 secondary_rd_addr,
    input  wire [`LDM_COUNT*`WORD_BITS-1:0]          secondary_rd_data,

    output wire [`LDM_COUNT*`WORD_BITS-1:0]          feature_data_0,
    output wire [`LDM_COUNT*`WORD_BITS-1:0]          feature_data_1,
    output wire [`LDM_COUNT*`WORD_BITS-1:0]          feature_data_2,
    output reg                                       feature_valid
);

    wire signed [`WORD_BITS-1:0] primary_rd_data_0_lane [0:`LDM_COUNT-1];
    wire signed [`WORD_BITS-1:0] primary_rd_data_1_lane [0:`LDM_COUNT-1];
    reg  signed [`WORD_BITS-1:0] feature_data_0_lane    [0:`LDM_COUNT-1];
    reg  signed [`WORD_BITS-1:0] feature_data_1_lane    [0:`LDM_COUNT-1];
    reg  signed [`WORD_BITS-1:0] feature_data_2_lane    [0:`LDM_COUNT-1];
    reg  signed [`WORD_BITS-1:0] selected_data          [0:`LDM_COUNT-1];

    reg [`K_BITS-1:0] active_channel_rg;
    reg [2:0] block_shift_rg;
    reg [4:0] row_index_rg;
    reg [4:0] last_row_index_rg;
    reg [`LDM_ADDR_BITS-1:0] channel_base_rg;
    reg [`LDM_ADDR_BITS-1:0] current_row_addr_rg;
    reg signed [3:0] tap_shift_rg;
    reg neighbor_valid_rg;
    integer lane_index;
    integer register_lane;

    reg operation_supported;
    reg config_supported;

    genvar g;
    generate
        for (g = 0; g < `LDM_COUNT; g = g + 1) begin : gen_pack
            assign primary_rd_data_0_lane[g] = primary_rd_data_0[g*`WORD_BITS +: `WORD_BITS];
            assign primary_rd_data_1_lane[g] = primary_rd_data_1[g*`WORD_BITS +: `WORD_BITS];
            assign feature_data_0[g*`WORD_BITS +: `WORD_BITS] = feature_data_0_lane[g];
            assign feature_data_1[g*`WORD_BITS +: `WORD_BITS] = feature_data_1_lane[g];
            assign feature_data_2[g*`WORD_BITS +: `WORD_BITS] = feature_data_2_lane[g];
        end
    endgenerate

    assign primary_rd_group   = source_group;
    assign secondary_rd_group = {`LDM_GROUP_BITS{1'b0}};
    assign secondary_rd_addr  = {`LDM_ADDR_BITS{1'b0}};

    wire unused_secondary = secondary_rd_data[0];
    wire unused_k_max     = k_max[0];

    always @(*) begin
        active_channel_rg     = 0;
        block_shift_rg        = 0;
        row_index_rg          = 0;
        last_row_index_rg     = 0;
        channel_base_rg       = 0;
        current_row_addr_rg   = 0;
        tap_shift_rg          = 0;
        neighbor_valid_rg     = 1'b0;
        operation_supported   = 1'b1;
        config_supported      = 1'b1;
        primary_rd_addr_0     = 0;
        primary_rd_addr_1     = 0;

        for (lane_index = 0; lane_index < `LDM_COUNT;
             lane_index = lane_index + 1)
            selected_data[lane_index] = {`WORD_BITS{1'b0}};

        case (alu_op)
            `EXE_MAC: begin
                active_channel_rg = k_index;
                if ((dilation < 1) || (dilation > 3) ||
                    (j_index > j_max))
                    config_supported = 1'b0;
                if (fused_pool && (pool_phase > 2))
                    config_supported = 1'b0;

                if (j_max == 0) begin
                    if ((j_index != 0) || (pad_left != 0))
                        config_supported = 1'b0;
                    tap_shift_rg = 0;
                end
                else if ((j_max == 2) && (pad_left == dilation)) begin
                    case (j_index)
                        0: tap_shift_rg = -$signed({2'b00, dilation});
                        1: tap_shift_rg = 0;
                        2: tap_shift_rg = $signed({2'b00, dilation});
                        default: begin
                            tap_shift_rg = 0;
                            config_supported = 1'b0;
                        end
                    endcase
                end
                else begin
                    tap_shift_rg = 0;
                    config_supported = 1'b0;
                end
            end

            `EXE_COPY: begin
                active_channel_rg = n_index;
                tap_shift_rg      = 0;
            end

            default: begin
                operation_supported = 1'b0;
            end
        endcase

        if (source_group >= `LDM_GROUP_COUNT)
            config_supported = 1'b0;

        case (y_max)
            0: begin
                block_shift_rg    = fused_pool ? 1 : 0;
                last_row_index_rg = fused_pool ? 1 : 0;
            end
            1: begin
                block_shift_rg    = fused_pool ? 2 : 1;
                last_row_index_rg = fused_pool ? 3 : 1;
            end
            3: begin
                block_shift_rg    = fused_pool ? 3 : 2;
                last_row_index_rg = fused_pool ? 7 : 3;
            end
            7: begin
                block_shift_rg    = fused_pool ? 4 : 3;
                last_row_index_rg = fused_pool ? 15 : 7;
            end
            default: begin
                block_shift_rg    = 0;
                last_row_index_rg = 0;
                config_supported  = 1'b0;
            end
        endcase

        case (block_shift_rg)
            0: channel_base_rg = active_channel_rg;
            1: channel_base_rg = {active_channel_rg[4:0], 1'b0};
            2: channel_base_rg = {active_channel_rg[3:0], 2'b00};
            3: channel_base_rg = {active_channel_rg[2:0], 3'b000};
            4: channel_base_rg = {active_channel_rg[1:0], 4'b0000};
            default: channel_base_rg = 0;
        endcase

        if (fused_pool)
            row_index_rg = {y_index, 1'b0} + pool_phase;
        else
            row_index_rg = y_index;

        if (row_index_rg > last_row_index_rg)
            config_supported = 1'b0;

        current_row_addr_rg = channel_base_rg + row_index_rg;
        primary_rd_addr_0   = current_row_addr_rg;
        primary_rd_addr_1   = current_row_addr_rg;

        if (tap_shift_rg < 0) begin
            neighbor_valid_rg = (row_index_rg != 0);
            if (neighbor_valid_rg)
                primary_rd_addr_1 = current_row_addr_rg - 1'b1;
        end
        else if (tap_shift_rg > 0) begin
            neighbor_valid_rg = (row_index_rg < last_row_index_rg);
            if (neighbor_valid_rg)
                primary_rd_addr_1 = current_row_addr_rg + 1'b1;
        end

        if (config_supported && operation_supported) begin
            case (tap_shift_rg)
                -4'sd3: begin
                    for (lane_index = 0; lane_index < `LDM_COUNT;
                         lane_index = lane_index + 1)
                        if (lane_index < 3)
                            selected_data[lane_index] =
                                neighbor_valid_rg ?
                                primary_rd_data_1_lane[17 + lane_index] : 0;
                        else
                            selected_data[lane_index] =
                                primary_rd_data_0_lane[lane_index - 3];
                end
                -4'sd2: begin
                    for (lane_index = 0; lane_index < `LDM_COUNT;
                         lane_index = lane_index + 1)
                        if (lane_index < 2)
                            selected_data[lane_index] =
                                neighbor_valid_rg ?
                                primary_rd_data_1_lane[18 + lane_index] : 0;
                        else
                            selected_data[lane_index] =
                                primary_rd_data_0_lane[lane_index - 2];
                end
                -4'sd1: begin
                    selected_data[0] = neighbor_valid_rg ?
                        primary_rd_data_1_lane[19] : 0;
                    for (lane_index = 1; lane_index < `LDM_COUNT;
                         lane_index = lane_index + 1)
                        selected_data[lane_index] =
                            primary_rd_data_0_lane[lane_index - 1];
                end
                4'sd0: begin
                    for (lane_index = 0; lane_index < `LDM_COUNT;
                         lane_index = lane_index + 1)
                        selected_data[lane_index] =
                            primary_rd_data_0_lane[lane_index];
                end
                4'sd1: begin
                    for (lane_index = 0; lane_index < (`LDM_COUNT - 1);
                         lane_index = lane_index + 1)
                        selected_data[lane_index] =
                            primary_rd_data_0_lane[lane_index + 1];
                    selected_data[`LDM_COUNT - 1] = neighbor_valid_rg ?
                        primary_rd_data_1_lane[0] : 0;
                end
                4'sd2: begin
                    for (lane_index = 0; lane_index < (`LDM_COUNT - 2);
                         lane_index = lane_index + 1)
                        selected_data[lane_index] =
                            primary_rd_data_0_lane[lane_index + 2];
                    for (lane_index = (`LDM_COUNT - 2);
                         lane_index < `LDM_COUNT;
                         lane_index = lane_index + 1)
                        selected_data[lane_index] = neighbor_valid_rg ?
                            primary_rd_data_1_lane[
                                lane_index - (`LDM_COUNT - 2)] : 0;
                end
                4'sd3: begin
                    for (lane_index = 0; lane_index < (`LDM_COUNT - 3);
                         lane_index = lane_index + 1)
                        selected_data[lane_index] =
                            primary_rd_data_0_lane[lane_index + 3];
                    for (lane_index = (`LDM_COUNT - 3);
                         lane_index < `LDM_COUNT;
                         lane_index = lane_index + 1)
                        selected_data[lane_index] = neighbor_valid_rg ?
                            primary_rd_data_1_lane[
                                lane_index - (`LDM_COUNT - 3)] : 0;
                end
                default: begin
                    for (lane_index = 0; lane_index < `LDM_COUNT;
                         lane_index = lane_index + 1)
                        selected_data[lane_index] = 0;
                end
            endcase
        end

        req_ready = config_supported && operation_supported;
    end

    always @(posedge CLK or negedge RST) begin
        if (~RST) begin
            feature_valid <= 1'b0;
            for (register_lane = 0; register_lane < `LDM_COUNT;
                 register_lane = register_lane + 1) begin
                feature_data_0_lane[register_lane] <= 0;
                feature_data_1_lane[register_lane] <= 0;
                feature_data_2_lane[register_lane] <= 0;
            end
        end
        else begin
            feature_valid <= req_valid && req_ready;
            if (req_valid && req_ready) begin
                for (register_lane = 0; register_lane < `LDM_COUNT;
                     register_lane = register_lane + 1) begin
                    feature_data_0_lane[register_lane] <= selected_data[register_lane];
                    feature_data_1_lane[register_lane] <= 0;
                    feature_data_2_lane[register_lane] <= 0;
                end
            end
        end
    end

endmodule
