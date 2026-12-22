`timescale 1ns/1ps
`include "common.vh"

module tb_parameter_loader;
    reg CLK = 0;
    reg RST = 0;
    always #5 CLK = ~CLK;

    reg load_start = 0;
    wire load_start_ready;
    reg load_valid = 0;
    reg [`CTX_BITS-1:0] load_data = 0;
    wire load_ready;
    wire load_done;

    wire context_load_en;
    wire context_load_we;
    wire [`CRAM_ADDR_BITS-1:0] context_load_addr;
    wire [`CTX_BITS-1:0] context_load_data;
    wire weight_load_en;
    wire weight_load_we;
    wire [`WEIGHT_ADDR_BITS-1:0] weight_load_addr;
    wire [`WORD_BITS-1:0] weight_load_data;
    wire bias_load_en;
    wire bias_load_we;
    wire [`BIAS_ADDR_BITS-1:0] bias_load_addr;
    wire [`WORD_BITS-1:0] bias_load_data;

    integer context_count = 0;
    integer weight_count = 0;
    integer bias_count = 0;
    integer word_index;

    ParameterLoader_v3 dut (
        .CLK(CLK), .RST(RST),
        .load_start(load_start),
        .load_start_ready(load_start_ready),
        .load_valid(load_valid),
        .load_data(load_data),
        .load_ready(load_ready),
        .load_done(load_done),
        .context_load_en(context_load_en),
        .context_load_we(context_load_we),
        .context_load_addr(context_load_addr),
        .context_load_data(context_load_data),
        .weight_load_en(weight_load_en),
        .weight_load_we(weight_load_we),
        .weight_load_addr(weight_load_addr),
        .weight_load_data(weight_load_data),
        .bias_load_en(bias_load_en),
        .bias_load_we(bias_load_we),
        .bias_load_addr(bias_load_addr),
        .bias_load_data(bias_load_data)
    );

    always @(posedge CLK) begin
        if (context_load_en)
            context_count <= context_count + 1;
        if (weight_load_en)
            weight_count <= weight_count + 1;
        if (bias_load_en)
            bias_count <= bias_count + 1;
    end

    initial begin
        repeat (3) @(posedge CLK);
        RST = 1;

        @(negedge CLK);
        load_start = 1;
        @(negedge CLK);
        load_start = 0;

        for (word_index = 0; word_index < (18 + 3036 + 112);
             word_index = word_index + 1) begin
            @(negedge CLK);
            if (!load_ready)
                $fatal(1, "Loader not ready at word %0d", word_index);
            load_valid = 1;
            load_data = word_index;
        end
        @(negedge CLK);
        load_valid = 0;
        #1;

        if (!load_done)
            $fatal(1, "Loader did not assert done");
        if (context_count != 18)
            $fatal(1, "Context count %0d != 18", context_count);
        if (weight_count != 3036)
            $fatal(1, "Weight count %0d != 3036", weight_count);
        if (bias_count != 112)
            $fatal(1, "Bias count %0d != 112", bias_count);
        if (context_load_addr != 5'd17)
            $fatal(1, "Last context address is %0d", context_load_addr);
        if (weight_load_addr != 12'd3035)
            $fatal(1, "Last weight address is %0d", weight_load_addr);
        if (bias_load_addr != 7'd111)
            $fatal(1, "Last bias address is %0d", bias_load_addr);

        $display("PASS tb_parameter_loader: 18 + 3036 + 112 words");
        $finish;
    end
endmodule
