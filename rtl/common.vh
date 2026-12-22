`ifndef COMMON_VH
`define COMMON_VH


// ---- General ----
`define WORD_BITS		   16
// All feature-map, Weight and Bias words are already encoded as signed Q6
// before entering the PL core.  RTL stores and processes these 16-bit words;
// it does not perform floating-point conversion or input quantization.
`define FRAC_BITS          6
//`define WEIGHT_BITS      16   // độ rộng trọng số (bits)
//`define BIAS_BITS        16   // độ rộng bias (bits)
//`define LDM_BITS         16   // độ rộng dữ liệu LDM (bits)

`define CRAM_ADDR_BITS    5   // 2^5 = 32 entries >= 18 contexts
`define WEIGHT_ADDR_BITS 12   // 2^12 = 4096 entries >= 3036 FPGA weights
`define BIAS_ADDR_BITS     7   // 2^7 = 128 entries >= 112 FPGA biases
`define LDM_ADDR_BITS     6   // địa chỉ mỗi LDM → 2^6 = 64 entries
//Nạp CRAM, Weight RAM, Bias RAM qua AXI, đọc bởi Controller

`define LDM_COUNT        20   // Twenty 64-word banks per LDM group.
`define LDM_GROUP_COUNT   2   // LDM0/LDM1 ping-pong groups.
`define LDM_GROUP_BITS    2   // Context fields remain two bits; only 0/1 are legal.

// ---- CRAM : Context Instruction RAM ----
// Lưu tập mã lệnh ngữ cảnh; nạp qua AXI, đọc bởi Controller
`define CTX_BITS        32   // độ rộng mã lệnh ngữ cảnh (bits)
`define PAD_BITS      		2	// padding bits
`define N_BITS      		5	// number of output channels bits
`define Y_BITS      		3	// iterations per output channel bits, 
`define K_BITS      		5	// number of input channels bits
`define J_BITS              2   // Runtime kernel-tap index: 0..2.
`define KERNEL_SEL_BITS     1   // 0: kernel 1, 1: kernel 3.
`define DILATION_CFG_BITS   2   // 00/01/10: dilation 1/2/3.
`define DILATION_BITS       2   // Decoded dilation value: 1..3.
//`define ALU_CFG_BITS   	3	// ALU operation config bits
`define STRIDE_BITS         1   // For MAC, 1 enables fused ReLU+MaxPool3/stride2.
`define S_LDM_BITS     		2	// source LDM bits. always start at 0
`define D_LDM_BITS     		2	// destination LDM bits
`define SA_LDM_BITS         6   // Starting destination row; used for concatenate.

// Context instruction bit fields, packed from MSB to LSB.
`define PAD_MSB             31
`define PAD_LSB             30
`define N_MSB               29
`define N_LSB               25
`define Y_MSB               24
`define Y_LSB               22
`define K_MSB               21
`define K_LSB               17
`define KERNEL_SEL_BIT       16
`define DILATION_CFG_MSB     15
`define DILATION_CFG_LSB     14
`define ALU_CFG_MSB         13
`define ALU_CFG_LSB         11
`define STRIDE_BIT          10
`define S_LDM_MSB            9
`define S_LDM_LSB            8
`define D_LDM_MSB            7
`define D_LDM_LSB            6
`define SA_LDM_MSB           5
`define SA_LDM_LSB           0


///------ Arithmetic Logic Unit (ALU)------///
	`define ALU_CFG_BITS   	   	3	// ALU operation config bits
	`define EXE_NOP            2'd0
	`define EXE_MAC	           2'd1
	`define EXE_COPY           2'd2
	`define EXE_MP	           2'd3
	//`define EXE_MAC+RELU	   2'd5 ; bit thứ 2.


`endif
