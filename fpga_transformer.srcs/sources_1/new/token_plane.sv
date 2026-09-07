`timescale 1ns / 1ps

import types_pkg::*;
module token_plane (
    input  logic                                  clk,
    input  logic                                  resetn,

    // AXI4-Lite slave
    input  logic [types_pkg::CTRL_AXI_ADDR_W-1:0] s_axi_awaddr,
    input  logic [2:0]                            s_axi_awprot,
    input  logic                                  s_axi_awvalid,
    output logic                                  s_axi_awready,

    input  logic [types_pkg::CTRL_AXI_DATA_W-1:0] s_axi_wdata,
    input  logic [types_pkg::CTRL_AXI_STRB_W-1:0] s_axi_wstrb,
    input  logic                                  s_axi_wvalid,
    output logic                                  s_axi_wready,

    output logic [1:0]                            s_axi_bresp,
    output logic                                  s_axi_bvalid,
    input  logic                                  s_axi_bready,

    input  logic [types_pkg::CTRL_AXI_ADDR_W-1:0] s_axi_araddr,
    input  logic [2:0]                            s_axi_arprot,
    input  logic                                  s_axi_arvalid,
    output logic                                  s_axi_arready,

    output logic [types_pkg::CTRL_AXI_DATA_W-1:0] s_axi_rdata,
    output logic [1:0]                            s_axi_rresp,
    output logic                                  s_axi_rvalid,
    input  logic                                  s_axi_rready,

    // Generated token append stream
    input  logic                                  gen_valid,
    output logic                                  gen_ready,
    input  logic [types_pkg::TOKEN_W-1:0]         gen_token,

    // Next token to process through the transformer
    output logic                                  proc_valid,
    input  logic                                  proc_ready,
    output logic [types_pkg::TOKEN_W-1:0]         proc_token,
    output logic [types_pkg::TOKEN_ADDR_W-1:0]    proc_pos,

    // Debug/status
    output logic                                  full,
    output logic                                  overflow,
    output logic [types_pkg::TOKEN_ADDR_W-1:0]    wr_ptr,
    output logic [types_pkg::TOKEN_ADDR_W-1:0]    process_ptr,
    output logic [types_pkg::TOKEN_ADDR_W-1:0]    end_of_input_ptr,
    output logic [types_pkg::TOKEN_ADDR_W-1:0]    poll_ptr
);

    logic [TOKEN_SEQ_W-1:0]   wr_seq;
    logic [TOKEN_SEQ_W-1:0]   process_seq;
    logic [TOKEN_SEQ_W-1:0]   end_of_input_seq;
    logic [TOKEN_SEQ_W-1:0]   poll_seq;
    logic [TOKEN_SEQ_W-1:0]   out_end_seq;
    logic [TOKEN_COUNT_W-1:0] context_count;

    logic output_valid;
    logic proc_buf_valid;
    logic [TOKEN_W-1:0]      proc_buf_data;
    logic [TOKEN_ADDR_W-1:0] proc_buf_pos;
    logic proc_rd_pending;

    logic a_en, a_we;
    logic [TOKEN_ADDR_W-1:0] a_addr;
    logic [TOKEN_W-1:0]      a_din, a_dout;
    logic b_en, b_we;
    logic [TOKEN_ADDR_W-1:0] b_addr;
    logic [TOKEN_W-1:0]      b_din, b_dout;

    logic aw_hold, w_hold;
    logic [CTRL_AXI_ADDR_W-1:0] awaddr_q;
    logic [CTRL_AXI_DATA_W-1:0] wdata_q;
    logic [CTRL_AXI_STRB_W-1:0] wstrb_q;
    logic bvalid_q;
    logic [1:0] bresp_q;

    logic wr_exec;
    logic wr_in_reg_page;
    logic [TOKEN_REG_OFF_W-1:0] wr_off;
    logic ps_push;
    logic cmd_prompt_commit;
    logic cmd_reset_context;
    logic cmd_clear_overflow;
    logic gen_push;
    logic push_any;
    logic proc_fire;
    logic proc_read_issue;

    typedef enum logic [1:0] {
        RD_IDLE,
        RD_TOKEN_WAIT_PORT,
        RD_TOKEN_WAIT_DATA,
        RD_RESP
    } rd_state_t;

    rd_state_t rd_state;
    logic [CTRL_AXI_DATA_W-1:0] rdata_q;
    logic [CTRL_AXI_DATA_W-1:0] status_word;
    logic [1:0] rresp_q;
    logic r_is_token_q;
    logic [TOKEN_ADDR_W-1:0] token_rd_addr_q;
    logic ps_token_read_issue;

    initial begin
        if (TOKEN_DEPTH != (1 << TOKEN_ADDR_W))
            $error("TOKEN_DEPTH must be a power of two");
        if (CTRL_AXI_DATA_W != 32)
            $error("token_plane currently expects a 32-bit AXI-Lite data bus");
        if ((TOKEN_W % 8) != 0)
            $error("TOKEN_W must be byte aligned");
        if (TOKEN_W > CTRL_AXI_DATA_W)
            $error("TOKEN_W must fit in CTRL_AXI_DATA_W");
    end

    assign wr_ptr           = wr_seq[TOKEN_ADDR_W-1:0];
    assign process_ptr      = process_seq[TOKEN_ADDR_W-1:0];
    assign end_of_input_ptr = end_of_input_seq[TOKEN_ADDR_W-1:0];
    assign poll_ptr         = poll_seq[TOKEN_ADDR_W-1:0];

    assign full         = (context_count == TOKEN_DEPTH);
    assign output_valid = (poll_seq != out_end_seq);

    assign proc_valid = proc_buf_valid;
    assign proc_token = proc_buf_data;
    assign proc_pos   = proc_buf_pos;
    assign proc_fire  = proc_valid && proc_ready;

    always_comb begin
        status_word = '0;
        status_word[TOKEN_STATUS_OUTPUT_VALID_BIT] = output_valid;
        status_word[TOKEN_STATUS_FULL_BIT]         = full;
        status_word[TOKEN_STATUS_OVERFLOW_BIT]     = overflow;
        status_word[TOKEN_STATUS_PROC_VALID_BIT]   = proc_valid;
    end

    // ---------------- AXI write channel ----------------

    assign s_axi_awready = resetn && !aw_hold && !bvalid_q;
    assign s_axi_wready  = resetn && !w_hold  && !bvalid_q;
    assign s_axi_bvalid  = bvalid_q;
    assign s_axi_bresp   = bresp_q;

    assign wr_exec        = aw_hold && w_hold && !bvalid_q;
    assign wr_in_reg_page = (awaddr_q[CTRL_PL_OFF_W-1:TOKEN_REG_OFF_W] == '0);
    assign wr_off         = awaddr_q[TOKEN_REG_OFF_W-1:0];

    assign ps_push = wr_exec && wr_in_reg_page && (wr_off == TOKEN_IN_OFF) &&
                     (&wstrb_q[TOKEN_BYTES-1:0]);

    assign cmd_prompt_commit = wr_exec && wr_in_reg_page && (wr_off == TOKEN_COMMAND_OFF) &&
                               wdata_q[TOKEN_CMD_PROMPT_COMMIT_BIT];
    assign cmd_reset_context = wr_exec && wr_in_reg_page && (wr_off == TOKEN_COMMAND_OFF) &&
                               wdata_q[TOKEN_CMD_RESET_CONTEXT_BIT];
    assign cmd_clear_overflow = wr_exec && wr_in_reg_page && (wr_off == TOKEN_COMMAND_OFF) &&
                                wdata_q[TOKEN_CMD_CLEAR_OVERFLOW_BIT];

    always_ff @(posedge clk) begin
        if (!resetn) begin
            aw_hold  <= 1'b0;
            w_hold   <= 1'b0;
            awaddr_q <= '0;
            wdata_q  <= '0;
            wstrb_q  <= '0;
            bvalid_q <= 1'b0;
            bresp_q  <= AXI_RESP_OKAY;
        end else begin
            if (s_axi_awready && s_axi_awvalid) begin
                aw_hold  <= 1'b1;
                awaddr_q <= s_axi_awaddr;
            end

            if (s_axi_wready && s_axi_wvalid) begin
                w_hold  <= 1'b1;
                wdata_q <= s_axi_wdata;
                wstrb_q <= s_axi_wstrb;
            end

            if (wr_exec) begin
                aw_hold  <= 1'b0;
                w_hold   <= 1'b0;
                bvalid_q <= 1'b1;

                if (!wr_in_reg_page)
                    bresp_q <= AXI_RESP_SLVERR;
                else if ((wr_off == TOKEN_IN_OFF) && !(&wstrb_q[TOKEN_BYTES-1:0]))
                    bresp_q <= AXI_RESP_SLVERR;
                else if ((wr_off == TOKEN_IN_OFF) || (wr_off == TOKEN_COMMAND_OFF))
                    bresp_q <= AXI_RESP_OKAY;
                else
                    bresp_q <= AXI_RESP_SLVERR;
            end else if (bvalid_q && s_axi_bready) begin
                bvalid_q <= 1'b0;
            end
        end
    end

    // AXI writes take priority over generated-token writes for one cycle.
    assign gen_ready = resetn && !wr_exec;
    assign gen_push  = gen_valid && gen_ready;
    assign push_any  = ps_push || gen_push;

    // ---------------- AXI read channel ----------------

    assign s_axi_arready = resetn && (rd_state == RD_IDLE);
    assign s_axi_rvalid  = (rd_state == RD_RESP);
    assign s_axi_rdata   = rdata_q;
    assign s_axi_rresp   = rresp_q;

    assign ps_token_read_issue = (rd_state == RD_TOKEN_WAIT_PORT) && !ps_push;

    always_ff @(posedge clk) begin
        if (!resetn) begin
            rd_state        <= RD_IDLE;
            rdata_q         <= '0;
            rresp_q         <= AXI_RESP_OKAY;
            r_is_token_q    <= 1'b0;
            token_rd_addr_q <= '0;
        end else begin
            case (rd_state)
                RD_IDLE: begin
                    r_is_token_q <= 1'b0;

                    if (s_axi_arvalid && s_axi_arready) begin
                        if (s_axi_araddr[CTRL_PL_OFF_W-1:TOKEN_REG_OFF_W] != '0) begin
                            rdata_q  <= '0;
                            rresp_q  <= AXI_RESP_SLVERR;
                            rd_state <= RD_RESP;
                        end else begin
                            case (s_axi_araddr[TOKEN_REG_OFF_W-1:0])
                            TOKEN_STATUS_OFF: begin
                                rdata_q  <= status_word;
                                rresp_q  <= AXI_RESP_OKAY;
                                rd_state <= RD_RESP;
                            end

                            TOKEN_OUT_OFF: begin
                                if (output_valid) begin
                                    token_rd_addr_q <= poll_seq[TOKEN_ADDR_W-1:0];
                                    rd_state <= RD_TOKEN_WAIT_PORT;
                                end else begin
                                    rdata_q  <= '0;
                                    rresp_q  <= AXI_RESP_SLVERR;
                                    rd_state <= RD_RESP;
                                end
                            end

                            TOKEN_WR_SEQ_OFF: begin
                                rdata_q  <= wr_seq;
                                rresp_q  <= AXI_RESP_OKAY;
                                rd_state <= RD_RESP;
                            end

                            TOKEN_PROC_SEQ_OFF: begin
                                rdata_q  <= process_seq;
                                rresp_q  <= AXI_RESP_OKAY;
                                rd_state <= RD_RESP;
                            end

                            TOKEN_EOI_SEQ_OFF: begin
                                rdata_q  <= end_of_input_seq;
                                rresp_q  <= AXI_RESP_OKAY;
                                rd_state <= RD_RESP;
                            end

                            TOKEN_POLL_SEQ_OFF: begin
                                rdata_q  <= poll_seq;
                                rresp_q  <= AXI_RESP_OKAY;
                                rd_state <= RD_RESP;
                            end

                            TOKEN_OUT_END_OFF: begin
                                rdata_q  <= out_end_seq;
                                rresp_q  <= AXI_RESP_OKAY;
                                rd_state <= RD_RESP;
                            end

                            TOKEN_COUNT_OFF: begin
                                rdata_q  <= {{(CTRL_AXI_DATA_W-TOKEN_COUNT_W){1'b0}}, context_count};
                                rresp_q  <= AXI_RESP_OKAY;
                                rd_state <= RD_RESP;
                            end

                            default: begin
                                rdata_q  <= '0;
                                rresp_q  <= AXI_RESP_SLVERR;
                                rd_state <= RD_RESP;
                            end
                            endcase
                        end
                    end
                end

                RD_TOKEN_WAIT_PORT: begin
                    if (ps_token_read_issue)
                        rd_state <= RD_TOKEN_WAIT_DATA;
                end

                RD_TOKEN_WAIT_DATA: begin
                    rdata_q      <= {{(CTRL_AXI_DATA_W-TOKEN_W){1'b0}}, a_dout};
                    rresp_q      <= AXI_RESP_OKAY;
                    r_is_token_q <= 1'b1;
                    rd_state     <= RD_RESP;
                end

                RD_RESP: begin
                    if (s_axi_rready) begin
                        r_is_token_q <= 1'b0;
                        rd_state     <= RD_IDLE;
                    end
                end

                default: rd_state <= RD_IDLE;
            endcase
        end
    end

    // ---------------- Token/context state ----------------

    always_ff @(posedge clk) begin
        if (!resetn) begin
            wr_seq           <= '0;
            process_seq      <= '0;
            end_of_input_seq <= '0;
            poll_seq         <= '0;
            out_end_seq      <= '0;
            context_count    <= '0;
            overflow         <= 1'b0;
        end else if (cmd_reset_context) begin
            wr_seq           <= '0;
            process_seq      <= '0;
            end_of_input_seq <= '0;
            poll_seq         <= '0;
            out_end_seq      <= '0;
            context_count    <= '0;
            overflow         <= 1'b0;
        end else begin
            if (cmd_clear_overflow)
                overflow <= 1'b0;

            if (push_any) begin
                wr_seq <= wr_seq + 1'b1;

                if (context_count < TOKEN_DEPTH)
                    context_count <= context_count + 1'b1;
                else
                    overflow <= 1'b1;
            end

            if (gen_push)
                out_end_seq <= wr_seq + 1'b1;

            if (cmd_prompt_commit) begin
                end_of_input_seq <= wr_seq;
                poll_seq         <= wr_seq;
                out_end_seq      <= wr_seq;
            end

            if (proc_fire)
                process_seq <= process_seq + 1'b1;

            // TOKEN_OUT is read-and-pop. Advance only after AXI completes the read.
            if ((rd_state == RD_RESP) && s_axi_rready && r_is_token_q)
                poll_seq <= poll_seq + 1'b1;
        end
    end

    // ---------------- Transformer-side prefetch ----------------

    assign proc_read_issue = resetn && !wr_exec && !gen_push &&
                             !proc_buf_valid && !proc_rd_pending &&
                             (process_seq != wr_seq);

    always_ff @(posedge clk) begin
        if (!resetn || cmd_reset_context) begin
            proc_buf_valid  <= 1'b0;
            proc_buf_data   <= '0;
            proc_buf_pos    <= '0;
            proc_rd_pending <= 1'b0;
        end else begin
            if (proc_fire)
                proc_buf_valid <= 1'b0;

            if (proc_read_issue) begin
                proc_buf_pos    <= process_seq[TOKEN_ADDR_W-1:0];
                proc_rd_pending <= 1'b1;
            end

            if (proc_rd_pending) begin
                proc_buf_data   <= b_dout;
                proc_buf_valid  <= 1'b1;
                proc_rd_pending <= 1'b0;
            end
        end
    end

    // ---------------- BRAM ports ----------------
    // Port A: PS token writes + PS TOKEN_OUT reads.
    // Port B: generated-token writes + transformer token reads.

    always_comb begin
        a_en   = 1'b0;
        a_we   = 1'b0;
        a_addr = '0;
        a_din  = wdata_q[TOKEN_W-1:0];

        if (ps_push) begin
            a_en   = 1'b1;
            a_we   = 1'b1;
            a_addr = wr_seq[TOKEN_ADDR_W-1:0];
        end else if (ps_token_read_issue) begin
            a_en   = 1'b1;
            a_we   = 1'b0;
            a_addr = token_rd_addr_q;
        end
    end

    always_comb begin
        b_en   = 1'b0;
        b_we   = 1'b0;
        b_addr = '0;
        b_din  = gen_token;

        if (gen_push) begin
            b_en   = 1'b1;
            b_we   = 1'b1;
            b_addr = wr_seq[TOKEN_ADDR_W-1:0];
        end else if (proc_read_issue) begin
            b_en   = 1'b1;
            b_we   = 1'b0;
            b_addr = process_seq[TOKEN_ADDR_W-1:0];
        end
    end

    token_bram_tdp u_token_bram (
        .clk    (clk),

        .a_en   (a_en),
        .a_we   (a_we),
        .a_addr (a_addr),
        .a_din  (a_din),
        .a_dout (a_dout),

        .b_en   (b_en),
        .b_we   (b_we),
        .b_addr (b_addr),
        .b_din  (b_din),
        .b_dout (b_dout)
    );

    logic _unused;
    assign _unused = ^{s_axi_awprot, s_axi_arprot};

endmodule



import types_pkg::*;
module token_bram_tdp (
    input  logic                                  clk,

    input  logic                                  a_en,
    input  logic                                  a_we,
    input  logic [types_pkg::TOKEN_ADDR_W-1:0]   a_addr,
    input  logic [types_pkg::TOKEN_W-1:0]        a_din,
    output logic [types_pkg::TOKEN_W-1:0]        a_dout,

    input  logic                                  b_en,
    input  logic                                  b_we,
    input  logic [types_pkg::TOKEN_ADDR_W-1:0]   b_addr,
    input  logic [types_pkg::TOKEN_W-1:0]        b_din,
    output logic [types_pkg::TOKEN_W-1:0]        b_dout
);

    (* ram_style = "block" *) logic [TOKEN_W-1:0] mem [0:TOKEN_DEPTH-1];

    always_ff @(posedge clk) begin
        if (a_en) begin
            if (a_we)
                mem[a_addr] <= a_din;
            a_dout <= mem[a_addr];
        end
    end

    always_ff @(posedge clk) begin
        if (b_en) begin
            if (b_we)
                mem[b_addr] <= b_din;
            b_dout <= mem[b_addr];
        end
    end

endmodule