`timescale 1ns/1ps
`include "common.vh"

module tb_context_controller;
    reg CLK = 0;
    reg RST = 0;
    always #5 CLK = ~CLK;

    reg start = 0;
    wire busy;
    wire done;
    wire context_read_en;
    wire [`CRAM_ADDR_BITS-1:0] context_read_addr;
    reg [`CTX_BITS-1:0] context_read_data;
    reg [`CTX_BITS-1:0] context_memory [0:17];

    wire feature_req_valid;
    wire feature_req_ready = 1'b1;
    wire [`ALU_CFG_BITS-2:0] feature_alu_op;
    wire [`LDM_GROUP_BITS-1:0] feature_source_group;
    wire [`N_BITS-1:0] feature_n_index;
    wire [`Y_BITS-1:0] feature_y_index;
    wire [`Y_BITS-1:0] feature_y_max;
    wire [`K_BITS-1:0] feature_k_index;
    wire [`K_BITS-1:0] feature_k_max;
    wire [`J_BITS-1:0] feature_j_index;
    wire [`J_BITS-1:0] feature_j_max;
    wire [`PAD_BITS-1:0] feature_pad_left;
    wire [`DILATION_BITS-1:0] feature_dilation;
    wire feature_fused_pool;
    wire [1:0] feature_pool_phase;

    wire weight_read_en;
    wire [`WEIGHT_ADDR_BITS-1:0] weight_read_addr;
    wire bias_read_en;
    wire [`BIAS_ADDR_BITS-1:0] bias_read_addr;
    wire issue_valid;
    wire [`ALU_CFG_BITS-2:0] issue_alu_op;
    wire issue_s2_valid;
    wire issue_relu_en;
    wire issue_block_last;
    wire issue_context_last;
    wire [`LDM_GROUP_BITS-1:0] issue_dest_group;
    wire [`LDM_ADDR_BITS-1:0] issue_write_addr;
    wire issue_fused_pool;
    wire [1:0] issue_pool_phase;
    wire issue_pool_tail_valid;
    wire context_commit_done = issue_context_last;

    integer commit_count = 0;
    integer cycle_count = 0;
    integer request_count = 0;
    integer fused_request_count = 0;

    Controller_v3 dut (
        .CLK(CLK),
        .RST(RST),
        .start(start),
        .busy(busy),
        .done(done),
        .context_read_en(context_read_en),
        .context_read_addr(context_read_addr),
        .context_read_data(context_read_data),
        .feature_req_valid(feature_req_valid),
        .feature_req_ready(feature_req_ready),
        .feature_alu_op(feature_alu_op),
        .feature_source_group(feature_source_group),
        .feature_n_index(feature_n_index),
        .feature_y_index(feature_y_index),
        .feature_y_max(feature_y_max),
        .feature_k_index(feature_k_index),
        .feature_k_max(feature_k_max),
        .feature_j_index(feature_j_index),
        .feature_j_max(feature_j_max),
        .feature_pad_left(feature_pad_left),
        .feature_dilation(feature_dilation),
        .feature_fused_pool(feature_fused_pool),
        .feature_pool_phase(feature_pool_phase),
        .weight_read_en(weight_read_en),
        .weight_read_addr(weight_read_addr),
        .bias_read_en(bias_read_en),
        .bias_read_addr(bias_read_addr),
        .issue_valid(issue_valid),
        .issue_alu_op(issue_alu_op),
        .issue_s2_valid(issue_s2_valid),
        .issue_relu_en(issue_relu_en),
        .issue_block_last(issue_block_last),
        .issue_context_last(issue_context_last),
        .issue_dest_group(issue_dest_group),
        .issue_write_addr(issue_write_addr),
        .issue_fused_pool(issue_fused_pool),
        .issue_pool_phase(issue_pool_phase),
        .issue_pool_tail_valid(issue_pool_tail_valid),
        .context_commit_done(context_commit_done)
    );

    always @(posedge CLK) begin
        if (context_read_en)
            context_read_data <= context_memory[context_read_addr];
        if (issue_context_last)
            commit_count <= commit_count + 1;
        if (feature_req_valid && feature_req_ready) begin
            request_count <= request_count + 1;
            if (feature_fused_pool)
                fused_request_count <= fused_request_count + 1;
        end
        cycle_count <= cycle_count + 1;
    end

    initial begin
        $readmemh("contexts/context_words.hex", context_memory);
        context_read_data = 0;

        repeat (3) @(posedge CLK);
        RST = 1;
        @(negedge CLK);
        start = 1;
        @(negedge CLK);
        start = 0;

        while (!done && cycle_count < 100000) begin
            @(posedge CLK);
            #1;
        end

        if (!done)
            $fatal(1, "Controller timed out");
        if (commit_count != 18)
            $fatal(1, "Expected 18 committed contexts, got %0d", commit_count);
        if (dut.weight_context_base_rg != 12'd3036)
            $fatal(1, "Weight base %0d != 3036",
                   dut.weight_context_base_rg);
        if (dut.bias_context_base_rg != 7'd112)
            $fatal(1, "Bias base %0d != 112", dut.bias_context_base_rg);
        if (context_read_addr != 5'd17)
            $fatal(1, "Final context address %0d != 17", context_read_addr);
        if (request_count != 12560)
            $fatal(1, "Request count %0d != optimized count 12560",
                   request_count);
        if (fused_request_count != 9600)
            $fatal(1, "Fused request count %0d != optimized count 9600",
                   fused_request_count);

        $display("PASS tb_context_controller: 18 contexts, 12560 requests, 3036 weights, 112 biases");
        $finish;
    end
endmodule
