`timescale 1ns/1ps
`include "common.vh"

module tb_feature_pool;
    reg CLK = 0;
    reg RST = 0;
    always #5 CLK = ~CLK;

    reg req_valid;
    wire req_ready;
    reg [`ALU_CFG_BITS-2:0] alu_op;
    reg [`LDM_GROUP_BITS-1:0] source_group;
    reg [`N_BITS-1:0] n_index;
    reg [`Y_BITS-1:0] y_index;
    reg [`Y_BITS-1:0] y_max;
    reg [`K_BITS-1:0] k_index;
    reg [`K_BITS-1:0] k_max;
    reg [`J_BITS-1:0] j_index;
    reg [`J_BITS-1:0] j_max;
    reg [`PAD_BITS-1:0] pad_left;
    reg [`DILATION_BITS-1:0] dilation;
    reg fused_pool;
    reg [1:0] pool_phase;

    wire [`LDM_GROUP_BITS-1:0] primary_rd_group;
    wire [`LDM_ADDR_BITS-1:0] primary_rd_addr_0;
    wire [`LDM_ADDR_BITS-1:0] primary_rd_addr_1;
    reg signed [`WORD_BITS-1:0] primary_rd_data_0 [0:`LDM_COUNT-1];
    reg signed [`WORD_BITS-1:0] primary_rd_data_1 [0:`LDM_COUNT-1];
    wire [`LDM_GROUP_BITS-1:0] secondary_rd_group;
    wire [`LDM_ADDR_BITS-1:0] secondary_rd_addr;
    reg signed [`WORD_BITS-1:0] secondary_rd_data [0:`LDM_COUNT-1];
    wire signed [`WORD_BITS-1:0] feature_data_0 [0:`LDM_COUNT-1];
    wire signed [`WORD_BITS-1:0] feature_data_1 [0:`LDM_COUNT-1];
    wire signed [`WORD_BITS-1:0] feature_data_2 [0:`LDM_COUNT-1];
    wire feature_valid;

    reg signed [`WORD_BITS-1:0] pool_input_data [0:`LDM_COUNT-1];
    reg pool_input_valid;
    reg pool_input_tail_valid;
    reg [1:0] pool_input_phase;
    wire signed [`WORD_BITS-1:0] pool_output_data [0:`LDM_COUNT-1];
    wire pool_output_valid;
    wire pool_output_block_last;
    wire pool_output_context_last;
    wire [`LDM_GROUP_BITS-1:0] pool_output_dest_group;
    wire [`LDM_ADDR_BITS-1:0] pool_output_write_addr;

    integer lane;
    integer expected;

    always @(*) begin
        for (lane = 0; lane < `LDM_COUNT; lane = lane + 1) begin
            primary_rd_data_0[lane] =
                primary_rd_addr_0 * `LDM_COUNT + lane;
            primary_rd_data_1[lane] =
                primary_rd_addr_1 * `LDM_COUNT + lane;
            secondary_rd_data[lane] = 0;
        end
    end

    FeatureReadEngine_v3 feature_reader (
        .CLK(CLK), .RST(RST),
        .req_valid(req_valid), .req_ready(req_ready),
        .alu_op(alu_op), .source_group(source_group),
        .n_index(n_index), .y_index(y_index), .y_max(y_max),
        .k_index(k_index), .k_max(k_max),
        .j_index(j_index), .j_max(j_max),
        .pad_left(pad_left), .dilation(dilation),
        .fused_pool(fused_pool), .pool_phase(pool_phase),
        .primary_rd_group(primary_rd_group),
        .primary_rd_addr_0(primary_rd_addr_0),
        .primary_rd_addr_1(primary_rd_addr_1),
        .primary_rd_data_0(primary_rd_data_0),
        .primary_rd_data_1(primary_rd_data_1),
        .secondary_rd_group(secondary_rd_group),
        .secondary_rd_addr(secondary_rd_addr),
        .secondary_rd_data(secondary_rd_data),
        .feature_data_0(feature_data_0),
        .feature_data_1(feature_data_1),
        .feature_data_2(feature_data_2),
        .feature_valid(feature_valid)
    );

    FusedPool_v3 pool (
        .CLK(CLK), .RST(RST),
        .input_data(pool_input_data),
        .input_valid(pool_input_valid),
        .input_block_last(1'b1),
        .input_context_last(1'b0),
        .input_dest_group(2'd1),
        .input_write_addr(6'd7),
        .input_fused_pool(1'b1),
        .input_pool_phase(pool_input_phase),
        .input_pool_tail_valid(pool_input_tail_valid),
        .output_data(pool_output_data),
        .output_valid(pool_output_valid),
        .output_block_last(pool_output_block_last),
        .output_context_last(pool_output_context_last),
        .output_dest_group(pool_output_dest_group),
        .output_write_addr(pool_output_write_addr)
    );

    task issue_feature;
        begin
            @(negedge CLK);
            req_valid = 1;
            @(negedge CLK);
            req_valid = 0;
            #1;
            if (!feature_valid)
                $fatal(1,
                       "Feature request invalid: ready=%0b config=%0b op=%0b shift=%0d row=%0d last=%0d",
                       req_ready, feature_reader.config_supported,
                       feature_reader.operation_supported,
                       feature_reader.tap_shift_rg,
                       feature_reader.row_index_rg,
                       feature_reader.last_row_index_rg);
        end
    endtask

    task drive_pool_phase(input [1:0] phase, input integer base_value);
        begin
            @(negedge CLK);
            pool_input_phase = phase;
            for (lane = 0; lane < `LDM_COUNT; lane = lane + 1)
                pool_input_data[lane] = base_value + lane;
            pool_input_valid = 1;
            @(negedge CLK);
            pool_input_valid = 0;
        end
    endtask

    initial begin
        req_valid = 0;
        alu_op = `EXE_MAC;
        source_group = 0;
        n_index = 0;
        y_index = 0;
        y_max = 7;
        k_index = 0;
        k_max = 0;
        j_index = 0;
        j_max = 2;
        pad_left = 3;
        dilation = 3;
        fused_pool = 0;
        pool_phase = 0;
        pool_input_valid = 0;
        pool_input_phase = 0;
        pool_input_tail_valid = 1;
        for (lane = 0; lane < `LDM_COUNT; lane = lane + 1)
            pool_input_data[lane] = 0;

        repeat (3) @(posedge CLK);
        RST = 1;

        // Conv3 dilation 3, first tap: [-3,-2,-1,0..16].
        issue_feature();
        for (lane = 0; lane < `LDM_COUNT; lane = lane + 1) begin
            expected = (lane < 3) ? 0 : lane - 3;
            if (feature_data_0[lane] !== expected)
                $fatal(1, "Dilation prefix lane %0d: got %0d expected %0d",
                       lane, feature_data_0[lane], expected);
        end

        // Third tap is shifted by +3 and crosses into the following row.
        j_index = 2;
        issue_feature();
        for (lane = 0; lane < `LDM_COUNT; lane = lane + 1) begin
            expected = lane + 3;
            if (feature_data_0[lane] !== expected)
                $fatal(1, "Dilation suffix lane %0d: got %0d expected %0d",
                       lane, feature_data_0[lane], expected);
        end

        // Fused phase 1: channel 1, y=1 -> raw positions 60..79.
        fused_pool = 1;
        pool_phase = 1;
        y_index = 1;
        y_max = 3;
        k_index = 1;
        j_index = 1;
        pad_left = 2;
        dilation = 2;
        issue_feature();
        for (lane = 0; lane < `LDM_COUNT; lane = lane + 1) begin
            expected = 220 + lane; // channel base 160 + sample 60
            if (feature_data_0[lane] !== expected)
                $fatal(1, "Fused phase lane %0d: got %0d expected %0d",
                       lane, feature_data_0[lane], expected);
        end

        // COPY channel 2, block 1.
        alu_op = `EXE_COPY;
        fused_pool = 0;
        n_index = 2;
        y_index = 1;
        y_max = 3;
        pad_left = 0;
        dilation = 1;
        j_index = 0;
        j_max = 0;
        issue_feature();
        for (lane = 0; lane < `LDM_COUNT; lane = lane + 1) begin
            expected = 180 + lane; // channel base 160 + sample 20
            if (feature_data_0[lane] !== expected)
                $fatal(1, "COPY lane %0d: got %0d expected %0d",
                       lane, feature_data_0[lane], expected);
        end

        // Fused MaxPool with a valid look-ahead packet at raw position 40.
        // Phase 2 both emits this row and caches positions 40..59 as phase 0
        // of the following row.
        drive_pool_phase(0, 0);
        drive_pool_phase(1, 20);
        pool_input_tail_valid = 1;
        @(negedge CLK);
        pool_input_phase = 2;
        for (lane = 0; lane < `LDM_COUNT; lane = lane + 1)
            pool_input_data[lane] = 40 + lane;
        pool_input_valid = 1;
        #1;
        if (!pool_output_valid)
            $fatal(1, "Fused pool phase 2 did not assert valid");
        for (lane = 0; lane < `LDM_COUNT; lane = lane + 1) begin
            expected = 2 * lane + 2;
            if (pool_output_data[lane] !== expected)
                $fatal(1, "Pool lane %0d: got %0d expected %0d",
                       lane, pool_output_data[lane], expected);
        end
        @(negedge CLK);
        pool_input_valid = 0;

        // Do not drive another phase 0. The previous phase 2 must have been
        // retained as the next row's first packet.
        drive_pool_phase(1, 60);
        pool_input_tail_valid = 1;
        @(negedge CLK);
        pool_input_phase = 2;
        for (lane = 0; lane < `LDM_COUNT; lane = lane + 1)
            pool_input_data[lane] = 80 + lane;
        pool_input_valid = 1;
        #1;
        if (!pool_output_valid)
            $fatal(1, "Reused look-ahead row did not assert valid");
        for (lane = 0; lane < `LDM_COUNT; lane = lane + 1) begin
            expected = 2 * lane + 42;
            if (pool_output_data[lane] !== expected)
                $fatal(1,
                       "Reused pool lane %0d: got %0d expected %0d",
                       lane, pool_output_data[lane], expected);
        end
        @(negedge CLK);
        pool_input_valid = 0;

        // Final row stops after phase 1. SAME padding gives
        // lane 19 = max(38,39,0) = 39 without a phase-2 MAC.
        drive_pool_phase(0, 0);
        pool_input_tail_valid = 0;
        @(negedge CLK);
        pool_input_phase = 1;
        for (lane = 0; lane < `LDM_COUNT; lane = lane + 1)
            pool_input_data[lane] = 20 + lane;
        pool_input_valid = 1;
        #1;
        if (!pool_output_valid)
            $fatal(1, "Tail phase 1 did not assert valid");
        for (lane = 0; lane < `LDM_COUNT; lane = lane + 1) begin
            expected = (lane == (`LDM_COUNT - 1)) ?
                39 : 2 * lane + 2;
            if (pool_output_data[lane] !== expected)
                $fatal(1, "Tail pool lane %0d: got %0d expected %0d",
                       lane, pool_output_data[lane], expected);
        end
        if (pool_output_data[19] !== 39)
            $fatal(1, "Tail pool got %0d expected 39", pool_output_data[19]);

        $display("PASS tb_feature_pool: dilation, COPY, fused pooling");
        $finish;
    end
endmodule
