/*
 *-----------------------------------------------------------------------------
 * Title         : ALU
 * Project       : CGRA_ECG
 *-----------------------------------------------------------------------------
 * File          : ALU.v
 * Author        : Pham Hoai Luan
 *                <pham.luan@is.naist.jp>
 * Created       : 2024.10.15
 *-----------------------------------------------------------------------------
 * Last modified : 2024.10.15
 * Copyright (c) 2024 by NAIST This model is the confidential and
 * proprietary property of NAIST and the possession or use of this
 * file requires a written license from NAIST.
 *-----------------------------------------------------------------------------
 * Modification history :
 * 2024.10.15 : created
 *-----------------------------------------------------------------------------
 */
 
`timescale 1ns/1ns
`include "common.vh"

module ALU
(
	input  wire                                 CLK,
	input  wire                                 RST,
	
	//-----------------------------------------------------//
	//          			Input Signals                  // 
	//-----------------------------------------------------//
	input  wire 					            En_in,
	input  wire signed [`ALU_CFG_BITS-2:0]      CFG_in,
	input  wire 					            ReLU_en_in,
	input  wire 					            S0_valid_in,
	input  wire signed [`WORD_BITS-1:0]         S0_in,
	input  wire 					            S1_valid_in,
	input  wire signed [`WORD_BITS-1:0]         S1_in,
	input  wire 					            S2_valid_in,
	input  wire signed [`WORD_BITS-1:0]         S2_in,
	//-----------------------------------------------------//
	//          			Output Signals                 // 
	//-----------------------------------------------------//
	output wire signed [`WORD_BITS-1:0]         D0_out,
	output wire  					           	Valid_out
);

	// *************** Wire signals *************** //
	wire signed [`WORD_BITS-1:0]      			MAC_wr;
	wire 				      					MAC_valid_wr;
	wire signed [`WORD_BITS-1:0]      			Max_wr;
	wire 				      					Max_valid_wr;
	
	wire signed [`WORD_BITS-1:0]				S1_wr;
	
	// *************** Register signals *************** //
	reg signed [`WORD_BITS-1:0]      			D0_rg;
	reg 				      					D0_valid_rg;
	reg [`ALU_CFG_BITS-2:0]             		CFG_1_rg, CFG_2_rg;
	reg											En_1_rg, En_2_rg; 

	// COPY reuses the Q6 MAC path with a fixed multiplier of 1.0.
	assign S1_wr			= (CFG_in[`ALU_CFG_BITS-2:0] == `EXE_COPY) ? 16'h0040 : S1_in;
	
	MAC mac
	(
    .CLK(CLK),                      
    .RST(RST),
	.ReLU_en_in(ReLU_en_in),
    .S0_valid_in(S0_valid_in),        
    .S0_in(S0_in),  
    .S1_valid_in(S1_valid_in),        
    .S1_in(S1_wr),  
    .S2_valid_in(S2_valid_in),        
    .S2_in(S2_in), 
    .D0_valid(MAC_valid_wr),  
    .D0_out(MAC_wr)  
	);

	MaxValue max (
		.CLK(CLK),                    
		.RST(RST),   
		.S0_valid_in(S0_valid_in),	
		.S0_in(S0_in),
		.S1_valid_in(S1_valid_in),	
		.S1_in(S1_in),    
		.S2_valid_in(S2_valid_in),	
		.S2_in(S2_in), 
		.Max_valid_out(Max_valid_wr),
		.Max_out(Max_wr)
	);
 
    always @(posedge CLK or negedge RST) begin
        if (~RST) begin
            CFG_1_rg 		<= 0;
			CFG_2_rg		<= 0;
			En_1_rg			<= 0;
			En_2_rg			<= 0;
        end
        else begin
			CFG_1_rg 		<= CFG_in; 
			CFG_2_rg		<= CFG_1_rg;
			
			En_1_rg 		<= En_in; 
			En_2_rg			<= En_1_rg;
        end
    end
	
	always @(*) begin
		case (CFG_2_rg)
			`EXE_NOP: begin   ///*** No Operation ***///
				D0_rg 		= 0;
				D0_valid_rg	= 0;
			end
			`EXE_MAC: begin   ///*** Mutiply-Adder Operation ***///
				D0_rg 		= MAC_wr; 
				D0_valid_rg	= MAC_valid_wr;
			end
			`EXE_COPY: begin  ///*** Copy through Q6 MAC-by-one path ***///
				D0_rg 		= MAC_wr; 
				D0_valid_rg	= MAC_valid_wr;
			end
			`EXE_MP: begin   ///*** Max Pooling Operation ***///
				D0_rg 		= Max_wr; 
				D0_valid_rg	= Max_valid_wr;
			end
			default: begin
				D0_rg 		= 0;
				D0_valid_rg	= 0;
			end
		endcase
	end

	assign D0_out 			= (En_2_rg == 1) ? D0_rg : 0;
	assign Valid_out		= (En_2_rg == 1) ? D0_valid_rg : 0;
	
endmodule

module MaxValue (
    input wire 								CLK,                    
    input wire 								RST,   
	input wire 								S0_valid_in,	
    input wire signed [`WORD_BITS-1:0]  	S0_in,    // Fixed-point input: 1 sign bit, 9 integer bits, 6 fractional bits
	input wire 								S1_valid_in,	
    input wire signed [`WORD_BITS-1:0]  	S1_in,    // Fixed-point input: 1 sign bit, 9 integer bits, 6 fractional bits
	input wire 								S2_valid_in,	
    input wire signed [`WORD_BITS-1:0]  	S2_in,    // Fixed-point input: 1 sign bit, 9 integer bits, 6 fractional bits
	output reg  					        Max_valid_out,
    output reg signed [`WORD_BITS-1:0]  	Max_out   // Fixed-point output: 1 sign bit, 9 integer bits, 6 fractional bits
);

    // Define the fixed-point representation of -10 (16-bit fixed-point: 1 sign, 9 integer, 6 fractional)
    localparam signed [`WORD_BITS-1:0]		NEG_TEN = -10 << 6; // Shift by 6 to represent -10 in 6 fractional bits

    // *************** Wire signals *************** //    
    wire signed [`WORD_BITS-1:0] 			max_S0_S1_S2_wr;
	wire signed [`WORD_BITS-1:0] 			max_final_wr;
	
	// *************** Register signals *************** //
	reg signed [`WORD_BITS-1:0] 			max_S0_S1_rg;
	reg signed [`WORD_BITS-1:0] 			S2_rg;
	reg										S0_valid_rg, S1_valid_rg, S2_valid_rg;
	
    // Find the maximum value between max_S0_S1 and S2
    assign max_S0_S1_S2_wr = (max_S0_S1_rg > S2_rg) ? max_S0_S1_rg : S2_rg;
	assign max_final_wr = (max_S0_S1_S2_wr < NEG_TEN) ? NEG_TEN : max_S0_S1_S2_wr;
	
    always @(posedge CLK or negedge RST) begin
        if (~RST) begin
            max_S0_S1_rg		<= 16'sd0;
			S2_rg				<= 16'sd0;
			S0_valid_rg			<= 0;
			S1_valid_rg			<= 0;
			S2_valid_rg			<= 0;
			Max_valid_out		<= 0;
			Max_out				<= 0;
        end
        else begin
			S2_rg 				<= S2_in;
			
			S0_valid_rg			<= S0_valid_in;
			S1_valid_rg			<= S1_valid_in;
			S2_valid_rg			<= S2_valid_in;
			
			if(S0_in > S1_in)
				max_S0_S1_rg 	<= S0_in;
			else 
				max_S0_S1_rg 	<= S1_in;
				
			Max_valid_out 		<= S0_valid_rg & S1_valid_rg & S2_valid_rg;
			Max_out 			<= max_final_wr;
        end
    end 

endmodule

module MAC (
    input wire                          CLK,                      
    input wire                          RST,
	input wire							ReLU_en_in,
    input wire                          S0_valid_in,        
    input wire signed [`WORD_BITS-1:0]  S0_in,   // Fixed-point input: 1 sign bit, 9 integer bits, 6 fractional bits
    input wire                          S1_valid_in,        
    input wire signed [`WORD_BITS-1:0]  S1_in,   // Fixed-point input: 1 sign bit, 9 integer bits, 6 fractional bits
    input wire                          S2_valid_in,        
    input wire signed [`WORD_BITS-1:0]  S2_in,   // Fixed-point input: 1 sign bit, 9 integer bits, 6 fractional bits
    output reg                          D0_valid,  
    output reg signed [`WORD_BITS-1:0]  D0_out  // Fixed-point output: 1 sign bit, 9 integer bits, 6 fractional bits
);

    // *************** Wire signals *************** //
	wire [`WORD_BITS-1:0]                abs_S0_in, abs_S1_in;
	(* use_dsp = "no" *) wire [21:0]     product_low_wr;
	wire [`WORD_BITS-1:0]                rounded_product_wr;
	wire signed [`WORD_BITS-1:0]		sum_final_wr;
	wire signed [`WORD_BITS-1:0]      	bias_wr;
	wire 								both_negative_wr;
	wire signed [`WORD_BITS-1:0]  		D0_wr, D0_ReLU_wr;
	wire [`WORD_BITS-1:0]                mac_add_wr;
	wire                                  mac_positive_overflow_wr;
	wire                                  mac_negative_overflow_wr;
	wire signed [`WORD_BITS-1:0]         mac_add_saturated_wr;
	wire [`WORD_BITS-1:0]                bias_add_wr;
	wire                                  bias_positive_overflow_wr;
	wire                                  bias_negative_overflow_wr;

    // *************** Register signals *************** //
	reg signed [`WORD_BITS-1:0]      	accumulation_rg;
	reg signed [`WORD_BITS-1:0]      	bias_rg;
	reg [`WORD_BITS-1:0]                rounded_product_rg;
    reg                                 S0_valid_rg, S1_valid_rg, S2_valid_rg;
	reg 								both_negative_rg;
	reg 								ReLU_en_rg;

	// Unsigned magnitudes keep -32768 representable as 16'h8000.
	assign abs_S0_in                    = S0_in[`WORD_BITS-1]
										 ? (~S0_in + 1'b1) : S0_in;
	assign abs_S1_in                    = S1_in[`WORD_BITS-1]
										 ? (~S1_in + 1'b1) : S1_in;
	assign both_negative_wr             = ((S0_in < 0) && (S1_in < 0)) |
										 ((S0_in > 0) && (S1_in > 0));

	// Keep only the low 22 magnitude-product bits needed for Q6 rounding.
	// USE_DSP=no forces LUT logic, and only the rounded 16-bit Q6 word is
	// registered.  No 32-bit product or partial-product register is retained.
	assign product_low_wr               = {6'b0, abs_S0_in} *
										 {6'b0, abs_S1_in};
	assign rounded_product_wr           = product_low_wr[21:6] +
										 product_low_wr[5];
	assign sum_final_wr                 = both_negative_rg
										 ? $signed(rounded_product_rg)
										 : -$signed(rounded_product_rg);
		
	assign bias_wr						= (S2_valid_rg) ? bias_rg : 0;

	// A two's-complement addition overflows only when equal-sign operands
	// produce the opposite sign.  This implements saturation with one
	// 16-bit adder, two small sign checks and a result mux.
	assign mac_add_wr                    = sum_final_wr + accumulation_rg;
	assign mac_positive_overflow_wr      = ~sum_final_wr[`WORD_BITS-1] &
											 ~accumulation_rg[`WORD_BITS-1] &
											  mac_add_wr[`WORD_BITS-1];
	assign mac_negative_overflow_wr      =  sum_final_wr[`WORD_BITS-1] &
											  accumulation_rg[`WORD_BITS-1] &
											 ~mac_add_wr[`WORD_BITS-1];
	assign mac_add_saturated_wr          = mac_positive_overflow_wr ? 16'sh7fff :
											 mac_negative_overflow_wr ? 16'sh8000 :
											 mac_add_wr;

	assign bias_add_wr                   = mac_add_saturated_wr + bias_wr;
	assign bias_positive_overflow_wr     = ~mac_add_saturated_wr[`WORD_BITS-1] &
											 ~bias_wr[`WORD_BITS-1] &
											  bias_add_wr[`WORD_BITS-1];
	assign bias_negative_overflow_wr     =  mac_add_saturated_wr[`WORD_BITS-1] &
											  bias_wr[`WORD_BITS-1] &
											 ~bias_add_wr[`WORD_BITS-1];
	assign D0_wr                         = bias_positive_overflow_wr ? 16'sh7fff :
											 bias_negative_overflow_wr ? 16'sh8000 :
											 bias_add_wr;
	
	assign D0_ReLU_wr					= (ReLU_en_rg & D0_wr[`WORD_BITS-1:`WORD_BITS-1]) ? 0 : D0_wr;
    // Clocked process
    always @(posedge CLK or negedge RST) begin
        if (~RST) begin
			rounded_product_rg          <= 0;
            S0_valid_rg         		<= 0;
            S1_valid_rg         		<= 0;
            S2_valid_rg         		<= 0;
            D0_out              		<= 0;
			both_negative_rg			<= 0;
			accumulation_rg				<= 0;
			bias_rg						<= 0;
			D0_valid            		<= 0;
			ReLU_en_rg					<= 0;
        end 		
        else begin		
			rounded_product_rg          <= rounded_product_wr;
            S0_valid_rg         		<= S0_valid_in;
            S1_valid_rg         		<= S1_valid_in;
            S2_valid_rg         		<= S2_valid_in;
			bias_rg						<= S2_in;
			both_negative_rg			<= both_negative_wr;
			if(S2_valid_rg) begin
				accumulation_rg			<= 0;  
			end                         
			else if(S0_valid_rg|S1_valid_rg)  begin                  
				accumulation_rg			<= D0_wr;  
			end
			else begin
				accumulation_rg			<= 0;
			end
			ReLU_en_rg					<= ReLU_en_in;

            // Adjust the output scaling to maintain the fixed-point format: 1 sign, 9 integer, 6 fractional bits
			D0_out              		<= D0_ReLU_wr;
            D0_valid            		<= S2_valid_rg;
        end
    end
    
endmodule
