`timescale 1ns/1ps
`include "common.vh"

// Fast integrated smoke test for the first fused stage:
//   320x1 zero input
//   Conv3 dilation3, 8 filters, zero weights, Q6 bias=1.0
//   ReLU + MaxPool3/stride2
//   160x8 result fills all 64 rows of LDM1
//   readback must return 1280 copies of Q6 1.0 (16'd64)
module tb_core_smoke;
    reg CLK = 0;
    reg RST = 0;
    always #5 CLK = ~CLK;

    reg context_load_en = 0;
    reg context_load_we = 0;
    reg [`CRAM_ADDR_BITS-1:0] context_load_addr = 0;
    reg [`CTX_BITS-1:0] context_load_data = 0;
    reg weight_load_en = 0;
    reg weight_load_we = 0;
    reg [`WEIGHT_ADDR_BITS-1:0] weight_load_addr = 0;
    reg [`WORD_BITS-1:0] weight_load_data = 0;
    reg bias_load_en = 0;
    reg bias_load_we = 0;
    reg [`BIAS_ADDR_BITS-1:0] bias_load_addr = 0;
    reg [`WORD_BITS-1:0] bias_load_data = 0;

    reg input_load_start = 0;
    reg input_valid = 0;
    reg signed [`WORD_BITS-1:0] input_data = 0;
    wire input_ready;
    wire input_load_done;

    reg start = 0;
    wire start_ready;
    wire busy;
    wire done;

    reg readback_start = 0;
    wire readback_start_ready;
    wire readback_valid;
    reg readback_ready = 0;
    wire signed [`WORD_BITS-1:0] readback_data;
    wire [10:0] readback_index;
    wire readback_done;

    integer index;
    integer cycles;
    integer read_count;

    Datapath_v3 #(.LAST_CONTEXT_ADDR(5'd0)) dut (
        .CLK(CLK), .RST(RST),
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
        .bias_load_data(bias_load_data),
        .input_load_start(input_load_start),
        .input_valid(input_valid),
        .input_data(input_data),
        .input_ready(input_ready),
        .input_load_done(input_load_done),
        .start(start),
        .start_ready(start_ready),
        .busy(busy),
        .done(done),
        .readback_start(readback_start),
        .readback_start_ready(readback_start_ready),
        .readback_valid(readback_valid),
        .readback_ready(readback_ready),
        .readback_data(readback_data),
        .readback_index(readback_index),
        .readback_done(readback_done)
    );

    task load_context(input [31:0] value);
        begin
            @(negedge CLK);
            context_load_addr = 0;
            context_load_data = value;
            context_load_en = 1;
            context_load_we = 1;
            @(negedge CLK);
            context_load_en = 0;
            context_load_we = 0;
        end
    endtask

    task load_weight(input integer address, input [15:0] value);
        begin
            @(negedge CLK);
            weight_load_addr = address;
            weight_load_data = value;
            weight_load_en = 1;
            weight_load_we = 1;
            @(negedge CLK);
            weight_load_en = 0;
            weight_load_we = 0;
        end
    endtask

    task load_bias(input integer address, input [15:0] value);
        begin
            @(negedge CLK);
            bias_load_addr = address;
            bias_load_data = value;
            bias_load_en = 1;
            bias_load_we = 1;
            @(negedge CLK);
            bias_load_en = 0;
            bias_load_we = 0;
        end
    endtask

    initial begin
        repeat (4) @(posedge CLK);
        RST = 1;

        // Context 0 from contexts/context_words.hex.
        load_context(32'hCFC1AC40);
        for (index = 0; index < 24; index = index + 1)
            load_weight(index, 16'd0);
        for (index = 0; index < 8; index = index + 1)
            load_bias(index, 16'd64);

        @(negedge CLK);
        input_load_start = 1;
        @(negedge CLK);
        input_load_start = 0;
        for (index = 0; index < 320; index = index + 1) begin
            @(negedge CLK);
            if (!input_ready)
                $fatal(1, "Input loader deasserted ready at sample %0d", index);
            input_valid = 1;
            input_data = 0;
        end
        @(negedge CLK);
        input_valid = 0;

        while (!input_load_done)
            begin @(posedge CLK); #1; end
        while (!start_ready)
            @(negedge CLK);
        start = 1;
        @(negedge CLK);
        start = 0;

        cycles = 0;
        while (!done && cycles < 5000)
            begin @(posedge CLK); #1; cycles = cycles + 1; end
        if (!done)
            $fatal(1, "Fused stage timed out after %0d cycles", cycles);

        while (!readback_start_ready)
            @(negedge CLK);
        readback_start = 1;
        @(negedge CLK);
        readback_start = 0;
        readback_ready = 1;

        read_count = 0;
        while (!readback_done && read_count < 1300) begin
            @(posedge CLK);
            if (readback_valid && readback_ready) begin
                if (readback_data !== 16'sd64)
                    $fatal(1,
                           "LDM1 readback[%0d] = %0d, expected Q6 1.0",
                           readback_index, readback_data);
                read_count = read_count + 1;
            end
            #1;
        end

        if (!readback_done)
            $fatal(1, "Readback did not complete");
        if (read_count != 1280)
            $fatal(1, "Read %0d values, expected 1280", read_count);

        $display("PASS tb_core_smoke: fused stage and 1280-word LDM1 readback");
        $finish;
    end
endmodule

