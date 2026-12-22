`timescale 1ns/1ps
`include "common.vh"

// Context and loop controller for the 18-context Mini-InceptionTime schedule.
//
// Normal MAC/COPY loop order:
//   n -> y -> k -> j
//
// A MAC context with STRIDE=1 is a fused Conv+ReLU+MaxPool3/stride2 context.
// Pool look-ahead reuse removes the duplicate packet between adjacent rows:
//   phase 0: first row only, raw positions 0..19
//   phase 1: raw positions 20..39
//   phase 2: raw positions 40..59; emits the current pooled row and is cached
//            as phase 0 of the following row
// The final row emits on phase 1 with a zero SAME-padding tail, so no final
// phase-2 MAC is issued.
//
// Weight addresses are replayed for every y and pool phase. They advance to
// the next layer only after the final output channel completes.
module Controller_v3 #(
    parameter [`CRAM_ADDR_BITS-1:0] LAST_CONTEXT_ADDR = 5'd17
) (
    input  wire                                      CLK,
    input  wire                                      RST,
    input  wire                                      start,
    output wire                                      busy,
    output reg                                       done,

    output wire                                      context_read_en,
    output wire [`CRAM_ADDR_BITS-1:0]                context_read_addr,
    input  wire [`CTX_BITS-1:0]                      context_read_data,

    output wire                                      feature_req_valid,
    input  wire                                      feature_req_ready,
    output wire [`ALU_CFG_BITS-2:0]                  feature_alu_op,
    output wire [`LDM_GROUP_BITS-1:0]                feature_source_group,
    output wire [`N_BITS-1:0]                        feature_n_index,
    output wire [`Y_BITS-1:0]                        feature_y_index,
    output wire [`Y_BITS-1:0]                        feature_y_max,
    output wire [`K_BITS-1:0]                        feature_k_index,
    output wire [`K_BITS-1:0]                        feature_k_max,
    output wire [`J_BITS-1:0]                        feature_j_index,
    output wire [`J_BITS-1:0]                        feature_j_max,
    output wire [`PAD_BITS-1:0]                      feature_pad_left,
    output wire [`DILATION_BITS-1:0]                 feature_dilation,
    output wire                                      feature_fused_pool,
    output wire [1:0]                                feature_pool_phase,

    output wire                                      weight_read_en,
    output wire [`WEIGHT_ADDR_BITS-1:0]              weight_read_addr,
    output wire                                      bias_read_en,
    output wire [`BIAS_ADDR_BITS-1:0]                bias_read_addr,

    output reg                                       issue_valid,
    output reg [`ALU_CFG_BITS-2:0]                   issue_alu_op,
    output reg                                       issue_s2_valid,
    output reg                                       issue_relu_en,
    output reg                                       issue_block_last,
    output reg                                       issue_context_last,
    output reg [`LDM_GROUP_BITS-1:0]                 issue_dest_group,
    output reg [`LDM_ADDR_BITS-1:0]                  issue_write_addr,
    output reg                                       issue_fused_pool,
    output reg [1:0]                                 issue_pool_phase,
    output reg                                       issue_pool_tail_valid,

    input  wire                                      context_commit_done
);

    localparam [2:0] ST_IDLE  = 3'd0;
    localparam [2:0] ST_FETCH = 3'd1;
    localparam [2:0] ST_LATCH = 3'd2;
    localparam [2:0] ST_PREP  = 3'd3;
    localparam [2:0] ST_EXEC  = 3'd4;
    localparam [2:0] ST_DRAIN = 3'd5;

    reg [2:0] state;
    reg [`CRAM_ADDR_BITS-1:0] context_addr_rg;
    reg [`CTX_BITS-1:0] context_rg;

    wire [`PAD_BITS-1:0] ctx_pad;
    wire [`N_BITS-1:0] ctx_n_max;
    wire [`Y_BITS-1:0] ctx_y_max;
    wire [`K_BITS-1:0] ctx_k_max;
    wire ctx_kernel_sel;
    wire [`DILATION_CFG_BITS-1:0] ctx_dilation_cfg;
    wire [`DILATION_BITS-1:0] ctx_dilation;
    wire [`ALU_CFG_BITS-1:0] ctx_alu_cfg;
    wire [`ALU_CFG_BITS-2:0] ctx_alu_op;
    wire ctx_relu_en;
    wire ctx_stride;
    wire [`S_LDM_BITS-1:0] ctx_source_group;
    wire [`D_LDM_BITS-1:0] ctx_dest_group;
    wire [`SA_LDM_BITS-1:0] ctx_start_addr;

    wire [`J_BITS-1:0] ctx_j_max =
        ctx_kernel_sel ? 2'd2 : 2'd0;
    wire ctx_fused_pool =
        (ctx_alu_op == `EXE_MAC) && ctx_stride;

    reg [`N_BITS-1:0] n_rg;
    reg [`Y_BITS-1:0] y_rg;
    reg [`K_BITS-1:0] k_rg;
    reg [`J_BITS-1:0] j_rg;
    reg [1:0] pool_phase_rg;

    reg [`WEIGHT_ADDR_BITS-1:0] weight_context_base_rg;
    reg [`WEIGHT_ADDR_BITS-1:0] weight_n_base_rg;
    reg [`WEIGHT_ADDR_BITS-1:0] weight_addr_rg;
    reg [`BIAS_ADDR_BITS-1:0] bias_context_base_rg;
    reg [`BIAS_ADDR_BITS-1:0] bias_addr_rg;
    reg [`LDM_ADDR_BITS-1:0] dest_addr_rg;

    wire request_accepted;
    wire mac_final_tap;
    wire pool_phase_last;
    wire operation_block_last;
    wire operation_context_last;

    ContextDecoder decoder (
        .context_in(context_rg),
        .pad_out(ctx_pad),
        .n_out(ctx_n_max),
        .y_out(ctx_y_max),
        .k_out(ctx_k_max),
        .kernel_sel_out(ctx_kernel_sel),
        .dilation_cfg_out(ctx_dilation_cfg),
        .dilation_out(ctx_dilation),
        .alu_cfg_out(ctx_alu_cfg),
        .alu_op_out(ctx_alu_op),
        .relu_en_out(ctx_relu_en),
        .stride_out(ctx_stride),
        .s_ldm_out(ctx_source_group),
        .d_ldm_out(ctx_dest_group),
        .sa_ldm_out(ctx_start_addr)
    );

    assign busy = (state != ST_IDLE);
    assign context_read_en = (state == ST_FETCH);
    assign context_read_addr = context_addr_rg;

    assign feature_req_valid    = (state == ST_EXEC);
    assign feature_alu_op       = ctx_alu_op;
    assign feature_source_group = ctx_source_group;
    assign feature_n_index      = n_rg;
    assign feature_y_index      = y_rg;
    assign feature_y_max        = ctx_y_max;
    assign feature_k_index      = k_rg;
    assign feature_k_max        = ctx_k_max;
    assign feature_j_index      = j_rg;
    assign feature_j_max        = ctx_j_max;
    assign feature_pad_left     = ctx_pad;
    assign feature_dilation     = ctx_dilation;
    assign feature_fused_pool   = ctx_fused_pool;
    assign feature_pool_phase   = pool_phase_rg;

    assign request_accepted = feature_req_valid && feature_req_ready;
    assign mac_final_tap =
        (k_rg == ctx_k_max) && (j_rg == ctx_j_max);
    assign pool_phase_last =
        !ctx_fused_pool ||
        ((y_rg == ctx_y_max) ?
            (pool_phase_rg == 2'd1) :
            (pool_phase_rg == 2'd2));
    assign operation_block_last =
        (ctx_alu_op == `EXE_MAC) ? mac_final_tap : 1'b1;
    assign operation_context_last =
        operation_block_last && pool_phase_last &&
        (n_rg == ctx_n_max) && (y_rg == ctx_y_max);

    assign weight_read_en =
        request_accepted && (ctx_alu_op == `EXE_MAC);
    assign weight_read_addr = weight_addr_rg;
    assign bias_read_en =
        request_accepted && (ctx_alu_op == `EXE_MAC) && mac_final_tap;
    assign bias_read_addr = bias_addr_rg;

    always @(posedge CLK or negedge RST) begin
        if (~RST) begin
            state                  <= ST_IDLE;
            context_addr_rg        <= 0;
            context_rg             <= 0;
            n_rg                   <= 0;
            y_rg                   <= 0;
            k_rg                   <= 0;
            j_rg                   <= 0;
            pool_phase_rg          <= 0;
            weight_context_base_rg <= 0;
            weight_n_base_rg       <= 0;
            weight_addr_rg         <= 0;
            bias_context_base_rg   <= 0;
            bias_addr_rg           <= 0;
            dest_addr_rg           <= 0;
            issue_valid            <= 0;
            issue_alu_op           <= `EXE_NOP;
            issue_s2_valid         <= 0;
            issue_relu_en          <= 0;
            issue_block_last       <= 0;
            issue_context_last     <= 0;
            issue_dest_group       <= 0;
            issue_write_addr       <= 0;
            issue_fused_pool       <= 0;
            issue_pool_phase       <= 0;
            issue_pool_tail_valid  <= 0;
            done                   <= 0;
        end
        else begin
            done        <= 1'b0;
            issue_valid <= request_accepted;

            if (request_accepted) begin
                issue_alu_op       <= ctx_alu_op;
                issue_s2_valid     <=
                    (ctx_alu_op == `EXE_MAC) ? mac_final_tap : 1'b1;
                issue_relu_en      <=
                    ((ctx_alu_op == `EXE_MAC) && mac_final_tap &&
                     ctx_relu_en) ||
                    ((ctx_alu_op == `EXE_COPY) && ctx_relu_en);
                issue_block_last   <= operation_block_last;
                issue_context_last <= operation_context_last;
                issue_dest_group   <= ctx_dest_group;
                issue_write_addr   <= dest_addr_rg;
                issue_fused_pool   <= ctx_fused_pool;
                issue_pool_phase   <= pool_phase_rg;
                issue_pool_tail_valid <= (y_rg < ctx_y_max);
            end
            else begin
                issue_s2_valid     <= 1'b0;
                issue_relu_en      <= 1'b0;
                issue_block_last   <= 1'b0;
                issue_context_last <= 1'b0;
                issue_fused_pool   <= 1'b0;
                issue_pool_phase   <= 0;
                issue_pool_tail_valid <= 1'b0;
            end

            case (state)
                ST_IDLE: begin
                    if (start) begin
                        context_addr_rg        <= 0;
                        weight_context_base_rg <= 0;
                        bias_context_base_rg   <= 0;
                        state                  <= ST_FETCH;
                    end
                end

                ST_FETCH: begin
                    state <= ST_LATCH;
                end

                ST_LATCH: begin
                    context_rg <= context_read_data;
                    state      <= ST_PREP;
                end

                ST_PREP: begin
                    n_rg          <= 0;
                    y_rg          <= 0;
                    k_rg          <= 0;
                    j_rg          <= 0;
                    pool_phase_rg <= 0;
                    dest_addr_rg  <= ctx_start_addr;
                    if (ctx_alu_op == `EXE_MAC) begin
                        weight_n_base_rg <= weight_context_base_rg;
                        weight_addr_rg   <= weight_context_base_rg;
                        bias_addr_rg     <= bias_context_base_rg;
                    end
                    state <= ST_EXEC;
                end

                ST_EXEC: begin
                    if (request_accepted) begin
                        if (ctx_alu_op == `EXE_MAC) begin
                            if (j_rg < ctx_j_max) begin
                                j_rg           <= j_rg + 1'b1;
                                weight_addr_rg <= weight_addr_rg + 1'b1;
                            end
                            else begin
                                j_rg <= 0;
                                if (k_rg < ctx_k_max) begin
                                    k_rg           <= k_rg + 1'b1;
                                    weight_addr_rg <= weight_addr_rg + 1'b1;
                                end
                                else begin
                                    k_rg <= 0;
                                    if (ctx_fused_pool &&
                                        (pool_phase_rg == 2'd0)) begin
                                        // Only the first pooled row needs an
                                        // explicit phase 0.
                                        pool_phase_rg  <= 2'd1;
                                        weight_addr_rg <= weight_n_base_rg;
                                    end
                                    else if (ctx_fused_pool &&
                                             (pool_phase_rg == 2'd1) &&
                                             (y_rg < ctx_y_max)) begin
                                        // This look-ahead packet completes the
                                        // current row and becomes phase 0 of
                                        // the next row inside FusedPool_v3.
                                        pool_phase_rg  <= 2'd2;
                                        weight_addr_rg <= weight_n_base_rg;
                                    end
                                    else if (ctx_fused_pool &&
                                             (pool_phase_rg == 2'd2)) begin
                                        pool_phase_rg <= 2'd1;
                                        dest_addr_rg  <= dest_addr_rg + 1'b1;
                                        y_rg          <= y_rg + 1'b1;
                                        weight_addr_rg <= weight_n_base_rg;
                                    end
                                    else begin
                                        // Normal MAC, or final fused row:
                                        // phase 1 supplies raw positions
                                        // 20..39 and FusedPool adds zero tail.
                                        pool_phase_rg <= 0;
                                        dest_addr_rg  <= dest_addr_rg + 1'b1;
                                        if (y_rg < ctx_y_max) begin
                                            y_rg           <= y_rg + 1'b1;
                                            weight_addr_rg <= weight_n_base_rg;
                                        end
                                        else begin
                                            y_rg <= 0;
                                            if (n_rg < ctx_n_max) begin
                                                n_rg <= n_rg + 1'b1;
                                                weight_n_base_rg <=
                                                    weight_addr_rg + 1'b1;
                                                weight_addr_rg <=
                                                    weight_addr_rg + 1'b1;
                                                bias_addr_rg <=
                                                    bias_addr_rg + 1'b1;
                                            end
                                            else begin
                                                weight_context_base_rg <=
                                                    weight_addr_rg + 1'b1;
                                                bias_context_base_rg <=
                                                    bias_addr_rg + 1'b1;
                                                state <= ST_DRAIN;
                                            end
                                        end
                                    end
                                end
                            end
                        end
                        else begin
                            // COPY (and retained standalone MP) execute once
                            // for each output row.
                            k_rg         <= 0;
                            j_rg         <= 0;
                            dest_addr_rg <= dest_addr_rg + 1'b1;
                            if (y_rg < ctx_y_max)
                                y_rg <= y_rg + 1'b1;
                            else begin
                                y_rg <= 0;
                                if (n_rg < ctx_n_max)
                                    n_rg <= n_rg + 1'b1;
                                else
                                    state <= ST_DRAIN;
                            end
                        end
                    end
                end

                ST_DRAIN: begin
                    if (context_commit_done) begin
                        if (context_addr_rg == LAST_CONTEXT_ADDR) begin
                            done  <= 1'b1;
                            state <= ST_IDLE;
                        end
                        else begin
                            context_addr_rg <= context_addr_rg + 1'b1;
                            state           <= ST_FETCH;
                        end
                    end
                end

                default: state <= ST_IDLE;
            endcase
        end
    end

endmodule
