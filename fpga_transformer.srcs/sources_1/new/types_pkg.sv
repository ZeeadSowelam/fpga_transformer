`timescale 1ns / 1ps

package types_pkg;

    // LEGACY PROTOTYPE ONLY: these dimensions, 16-bit tokens, and fixed DDR
    // slots do not describe microsoft/bitnet-b1.58-2B-4T. New accelerator RTL
    // uses rtl/bitnet_model_pkg.sv, generated from tools/model_spec.py.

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
    localparam int CTRL_AXI_ADDR_W = 32;
    localparam int CTRL_AXI_DATA_W = 32;
    localparam int CTRL_AXI_STRB_W = CTRL_AXI_DATA_W / 8;

    localparam logic [CTRL_AXI_ADDR_W-1:0] CTRL_PL_BASE   = 32'hA400_0000;
    localparam logic [CTRL_AXI_ADDR_W-1:0] CTRL_PL_BYTES  = 32'h0001_0000; // 64 KiB total aperture
    localparam logic [CTRL_AXI_ADDR_W-1:0] CTRL_REG_BASE  = 32'hA400_0000;
    localparam logic [CTRL_AXI_ADDR_W-1:0] CTRL_REG_BYTES = 32'h0000_1000; // 4 KiB register page
    localparam int CTRL_PL_OFF_W  = $clog2(CTRL_PL_BYTES);
    localparam int CTRL_REG_OFF_W = $clog2(CTRL_REG_BYTES);

    // Token/context BRAM
    localparam int TOKEN_W       = 16;
    localparam int TOKEN_BYTES   = TOKEN_W / 8;
    localparam int TOKEN_DEPTH   = MAX_CONTEXT_LEN;
    localparam int TOKEN_ADDR_W  = $clog2(TOKEN_DEPTH);
    localparam int TOKEN_COUNT_W = $clog2(TOKEN_DEPTH + 1);
    localparam int TOKEN_SEQ_W   = 32;

    // AXI-Lite token-plane register offsets within CTRL_REG_BASE
    localparam int TOKEN_REG_OFF_W = CTRL_REG_OFF_W;
    localparam logic [TOKEN_REG_OFF_W-1:0] TOKEN_IN_OFF      = 12'h000; // W: append PS token
    localparam logic [TOKEN_REG_OFF_W-1:0] TOKEN_COMMAND_OFF = 12'h004; // W: command bits
    localparam logic [TOKEN_REG_OFF_W-1:0] TOKEN_STATUS_OFF  = 12'h008; // R: status bits
    localparam logic [TOKEN_REG_OFF_W-1:0] TOKEN_OUT_OFF     = 12'h00C; // R: read-and-pop generated token
    localparam logic [TOKEN_REG_OFF_W-1:0] TOKEN_WR_SEQ_OFF  = 12'h010; // R: next append sequence
    localparam logic [TOKEN_REG_OFF_W-1:0] TOKEN_PROC_SEQ_OFF= 12'h014; // R: next transformer sequence
    localparam logic [TOKEN_REG_OFF_W-1:0] TOKEN_EOI_SEQ_OFF = 12'h018; // R: one past latest input prompt
    localparam logic [TOKEN_REG_OFF_W-1:0] TOKEN_POLL_SEQ_OFF= 12'h01C; // R: next unread generated sequence
    localparam logic [TOKEN_REG_OFF_W-1:0] TOKEN_OUT_END_OFF = 12'h020; // R: one past newest generated sequence
    localparam logic [TOKEN_REG_OFF_W-1:0] TOKEN_COUNT_OFF   = 12'h024; // R: valid context token count

    // Software-visible absolute addresses
    localparam logic [CTRL_AXI_ADDR_W-1:0] TOKEN_IN_ADDR       = CTRL_REG_BASE + TOKEN_IN_OFF;
    localparam logic [CTRL_AXI_ADDR_W-1:0] TOKEN_COMMAND_ADDR  = CTRL_REG_BASE + TOKEN_COMMAND_OFF;
    localparam logic [CTRL_AXI_ADDR_W-1:0] TOKEN_STATUS_ADDR   = CTRL_REG_BASE + TOKEN_STATUS_OFF;
    localparam logic [CTRL_AXI_ADDR_W-1:0] TOKEN_OUT_ADDR      = CTRL_REG_BASE + TOKEN_OUT_OFF;
    localparam logic [CTRL_AXI_ADDR_W-1:0] TOKEN_WR_SEQ_ADDR   = CTRL_REG_BASE + TOKEN_WR_SEQ_OFF;
    localparam logic [CTRL_AXI_ADDR_W-1:0] TOKEN_PROC_SEQ_ADDR = CTRL_REG_BASE + TOKEN_PROC_SEQ_OFF;
    localparam logic [CTRL_AXI_ADDR_W-1:0] TOKEN_EOI_SEQ_ADDR  = CTRL_REG_BASE + TOKEN_EOI_SEQ_OFF;
    localparam logic [CTRL_AXI_ADDR_W-1:0] TOKEN_POLL_SEQ_ADDR = CTRL_REG_BASE + TOKEN_POLL_SEQ_OFF;
    localparam logic [CTRL_AXI_ADDR_W-1:0] TOKEN_OUT_END_ADDR  = CTRL_REG_BASE + TOKEN_OUT_END_OFF;
    localparam logic [CTRL_AXI_ADDR_W-1:0] TOKEN_COUNT_ADDR    = CTRL_REG_BASE + TOKEN_COUNT_OFF;

    // TOKEN_COMMAND bits
    localparam int TOKEN_CMD_PROMPT_COMMIT_BIT = 0;
    localparam int TOKEN_CMD_RESET_CONTEXT_BIT = 1;
    localparam int TOKEN_CMD_CLEAR_OVERFLOW_BIT= 2;

    // TOKEN_STATUS bits
    localparam int TOKEN_STATUS_OUTPUT_VALID_BIT = 0;
    localparam int TOKEN_STATUS_FULL_BIT         = 1;
    localparam int TOKEN_STATUS_OVERFLOW_BIT     = 2;
    localparam int TOKEN_STATUS_PROC_VALID_BIT   = 3;

    // AXI response encodings used by the control plane
    localparam logic [1:0] AXI_RESP_OKAY   = 2'b00;
    localparam logic [1:0] AXI_RESP_SLVERR = 2'b10;

    // DDR AXI weight streams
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
            MAT_Q, MAT_K, MAT_V, MAT_O: matrix_size = ATTN_MATRIX_BYTES;
            MAT_GATE, MAT_UP, MAT_DOWN: matrix_size = FFN_MATRIX_BYTES;
            default:                    matrix_size = '0;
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
