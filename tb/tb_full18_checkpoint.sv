`timescale 1ns/1ps
`include "common.vh"

// End-to-end numerical test of all 18 contexts using the real Keras
// checkpoint.  The final 40x32 LDM1 tensor is compared word-for-word against
// the Python model that mirrors the RTL's Q6 rounding and saturation.
module tb_full18_checkpoint;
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

    reg [`CTX_BITS-1:0] contexts [0:17];
    reg [`WORD_BITS-1:0] checkpoint_weights [0:3035];
    reg [`WORD_BITS-1:0] checkpoint_biases [0:111];
    reg [`WORD_BITS-1:0] input_vector [0:319];
    reg [`WORD_BITS-1:0] expected_vector [0:1279];
    integer index;
    integer cycles;
    integer read_count;

    Datapath_v3 #(.LAST_CONTEXT_ADDR(5'd17)) dut (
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

    initial begin
        $readmemh("contexts/context_words.hex", contexts);
        $readmemh("model_image/fpga_weights_q6.hex", checkpoint_weights);
        $readmemh("model_image/fpga_biases_q6.hex", checkpoint_biases);
        $readmemh(
            "model_image/test_vectors/full18_input_q6.hex",
            input_vector
        );
        $readmemh(
            "model_image/test_vectors/full18_expected_ldm1_q6.hex",
            expected_vector
        );

        repeat (4) @(posedge CLK);
        RST = 1;

        for (index = 0; index < 18; index = index + 1) begin
            @(negedge CLK);
            context_load_addr = index;
            context_load_data = contexts[index];
            context_load_en = 1;
            context_load_we = 1;
            @(negedge CLK);
            context_load_en = 0;
            context_load_we = 0;
        end

        for (index = 0; index < 3036; index = index + 1) begin
            @(negedge CLK);
            weight_load_addr = index;
            weight_load_data = checkpoint_weights[index];
            weight_load_en = 1;
            weight_load_we = 1;
            @(negedge CLK);
            weight_load_en = 0;
            weight_load_we = 0;
        end

        for (index = 0; index < 112; index = index + 1) begin
            @(negedge CLK);
            bias_load_addr = index;
            bias_load_data = checkpoint_biases[index];
            bias_load_en = 1;
            bias_load_we = 1;
            @(negedge CLK);
            bias_load_en = 0;
            bias_load_we = 0;
        end

        @(negedge CLK);
        input_load_start = 1;
        @(negedge CLK);
        input_load_start = 0;
        for (index = 0; index < 320; index = index + 1) begin
            @(negedge CLK);
            if (!input_ready)
                $fatal(1, "Input loader stopped at %0d", index);
            input_valid = 1;
            input_data = input_vector[index];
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
        while (!done && cycles < 100000)
            begin @(posedge CLK); #1; cycles = cycles + 1; end
        if (!done)
            $fatal(1, "Full-18 run timed out after %0d cycles", cycles);
        if (cycles != 12686)
            $fatal(1, "Full-18 latency %0d != optimized latency 12686",
                   cycles);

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
                if (readback_data !== $signed(expected_vector[readback_index]))
                    $fatal(
                        1,
                        "Full-18 mismatch[%0d]: RTL=%0d expected=%0d",
                        readback_index,
                        readback_data,
                        $signed(expected_vector[readback_index])
                    );
                read_count = read_count + 1;
            end
            #1;
        end

        if (!readback_done || read_count != 1280)
            $fatal(1, "Full-18 readback count %0d", read_count);

        $display("PASS tb_full18_checkpoint: all 18 contexts, %0d cycles, 1280 LDM1 words match real-checkpoint golden", cycles);
        $finish;
    end
endmodule
