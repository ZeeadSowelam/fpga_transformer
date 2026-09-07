`timescale 1ns / 1ps

package types_pkg;

    // Model
    localparam int N_LAYERS        = 24;
    localparam int HIDDEN_DIM      = 1536;
    localparam int FFN_DIM         = 4096;
    localparam int MAX_CONTEXT_LEN = 2048;
    localparam int N_HEADS         = 16;
    localparam int HEAD_DIM        = HIDDEN_DIM / N_HEADS;

    // Weight partitioning
    localparam int N_WEIGHT_PORTS     = 4;
    localparam int ATTN_ROWS_PER_PORT = HIDDEN_DIM / N_WEIGHT_PORTS;
    localparam int FFN_ROWS_PER_PORT  = FFN_DIM / N_WEIGHT_PORTS;

    // 5 ternary weights packed per byte: 3^5 = 243
    localparam int WEIGHTS_PER_BYTE = 5;
    
    
    
    // PS <-> PL control/token plane (M_AXI_HPM0_FPD)
    localparam logic [31:0] CTRL_PL_BASE   = 32'hA400_0000;
    localparam logic [31:0] CTRL_PL_BYTES  = 32'h0001_0000; // 64 KiB total window
    
    localparam logic [31:0] CTRL_REG_BASE  = 32'hA400_0000;
    localparam logic [31:0] CTRL_REG_BYTES = 32'h0000_1000; // 4 KiB
    
    localparam logic [31:0] TOKEN_IN_BASE  = 32'hA400_1000;
    localparam logic [31:0] TOKEN_IN_BYTES = 32'h0000_1000; // 2048 x 16-bit
    
    localparam logic [31:0] TOKEN_OUT_BASE  = 32'hA400_2000;
    localparam logic [31:0] TOKEN_OUT_BYTES = 32'h0000_1000; // 2048 x 16-bit

    // AXI
    localparam int AXI_ADDR_W      = 40;
    localparam int AXI_DATA_W      = 128;
    localparam int AXI_BEAT_BYTES  = AXI_DATA_W / 8;
    localparam int AXI_BURST_BEATS = 16;
    localparam int AXI_BURST_BYTES = AXI_BEAT_BYTES * AXI_BURST_BEATS;

    localparam logic [7:0] AXI_WEIGHT_ARLEN   = 8'd15;
    localparam logic [2:0] AXI_WEIGHT_ARSIZE  = 3'd4;
    localparam logic [1:0] AXI_WEIGHT_ARBURST = 2'b01;

    // Weight matrices
    typedef enum logic [2:0] {
        MAT_Q,      // 1536 x 1536, ternary {-1, 0, +1}
        MAT_K,      // 1536 x 1536, ternary {-1, 0, +1}
        MAT_V,      // 1536 x 1536, ternary {-1, 0, +1}
        MAT_O,      // 1536 x 1536, ternary {-1, 0, +1}
        MAT_GATE,   // 4096 x 1536, ternary {-1, 0, +1}
        MAT_UP,     // 4096 x 1536, ternary {-1, 0, +1}
        MAT_DOWN    // 1536 x 4096, ternary {-1, 0, +1}
    } matrix_t;

    // DDR High; port bases may be tuned later for DDR bank mapping
    localparam logic [AXI_ADDR_W-1:0] DDR_HIGH_BASE   = 40'h8_0000_0000;
    localparam logic [AXI_ADDR_W-1:0] HP0_WEIGHT_BASE = 40'h8_0000_0000;
    localparam logic [AXI_ADDR_W-1:0] HP1_WEIGHT_BASE = 40'h8_2000_0000;
    localparam logic [AXI_ADDR_W-1:0] HP2_WEIGHT_BASE = 40'h8_4000_0000;
    localparam logic [AXI_ADDR_W-1:0] HP3_WEIGHT_BASE = 40'h8_6000_0000;

    localparam logic [AXI_ADDR_W-1:0] HP_WEIGHT_REGION_BYTES = 40'h0_2000_0000;

    // Per-port packed payload sizes
    localparam int ATTN_PAYLOAD_BYTES = 117_965;
    localparam int FFN_PAYLOAD_BYTES  = 314_573;

    // Transfer sizes, rounded to 256-byte AXI bursts
    localparam int ATTN_MATRIX_BYTES = 118_016; // 0x1CD00
    localparam int FFN_MATRIX_BYTES  = 314_624; // 0x4CD00

    // Storage slots, rounded to 4 KiB
    localparam int ATTN_SLOT_BYTES = 118_784; // 0x1D000
    localparam int FFN_SLOT_BYTES  = 315_392; // 0x4D000

    // Matrix offsets within each layer
    localparam logic [AXI_ADDR_W-1:0] MAT_Q_OFFSET    = 40'h0_0000_0000;
    localparam logic [AXI_ADDR_W-1:0] MAT_K_OFFSET    = 40'h0_0001_D000;
    localparam logic [AXI_ADDR_W-1:0] MAT_V_OFFSET    = 40'h0_0003_A000;
    localparam logic [AXI_ADDR_W-1:0] MAT_O_OFFSET    = 40'h0_0005_7000;
    localparam logic [AXI_ADDR_W-1:0] MAT_GATE_OFFSET = 40'h0_0007_4000;
    localparam logic [AXI_ADDR_W-1:0] MAT_UP_OFFSET   = 40'h0_000C_1000;
    localparam logic [AXI_ADDR_W-1:0] MAT_DOWN_OFFSET = 40'h0_0010_E000;

    localparam logic [AXI_ADDR_W-1:0] LAYER_USED_BYTES   = 40'h0_0015_B000;
    localparam logic [AXI_ADDR_W-1:0] LAYER_STRIDE_BYTES = 40'h0_0020_0000;

    function automatic logic [AXI_ADDR_W-1:0] matrix_offset(input matrix_t matrix);
        case (matrix)
            MAT_Q:    matrix_offset = MAT_Q_OFFSET;
            MAT_K:    matrix_offset = MAT_K_OFFSET;
            MAT_V:    matrix_offset = MAT_V_OFFSET;
            MAT_O:    matrix_offset = MAT_O_OFFSET;
            MAT_GATE: matrix_offset = MAT_GATE_OFFSET;
            MAT_UP:   matrix_offset = MAT_UP_OFFSET;
            MAT_DOWN: matrix_offset = MAT_DOWN_OFFSET;
            default:  matrix_offset = '0;
        endcase
    endfunction

    function automatic logic [AXI_ADDR_W-1:0] matrix_size(input matrix_t matrix);
        case (matrix)
            MAT_Q, MAT_K, MAT_V, MAT_O:       matrix_size = ATTN_MATRIX_BYTES;
            MAT_GATE, MAT_UP, MAT_DOWN:       matrix_size = FFN_MATRIX_BYTES;
            default:                          matrix_size = '0;
        endcase
    endfunction

    function automatic logic [AXI_ADDR_W-1:0] weight_port_base(input int port);
        case (port)
            0:       weight_port_base = HP0_WEIGHT_BASE;
            1:       weight_port_base = HP1_WEIGHT_BASE;
            2:       weight_port_base = HP2_WEIGHT_BASE;
            3:       weight_port_base = HP3_WEIGHT_BASE;
            default: weight_port_base = '0;
        endcase
    endfunction

endpackage