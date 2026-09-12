`timescale 1ns / 1ps
// Split contiguous vocabulary rows over two independent LM-head DMA engines.
// Capture boundaries are whole 128-bit beats. In-place capture uses one child
// so neither child can overwrite hidden input before its peer has cached it.
module lm_head_partition_controller (
    input logic clk, resetn, cmd_valid,
    output logic cmd_ready,
    input logic [39:0] cmd_hidden_addr, cmd_logits_addr,
    input logic [31:0] cmd_first_row, cmd_rows,
    input logic cmd_capture, ack,
    output logic busy, done,
    output logic [3:0] errors,
    output logic [2:0] engine_errors,
    output logic [31:0] selected_token, completed_rows, cycles, read_beats, write_beats,
    output logic [15:0] selected_logit,
    output logic [1:0] child_cmd_valid,
    input logic [1:0] child_cmd_ready, child_done,
    output logic [39:0] child_hidden_addr, child_logits_addr [2],
    output logic [31:0] child_first_row [2], child_rows [2],
    output logic child_capture,
    input logic [3:0] child_errors [2],
    input logic [2:0] child_engine_errors [2],
    input logic [31:0] child_token [2], child_completed_rows [2],
                       child_read_beats [2], child_write_beats [2],
    input logic [15:0] child_logit [2]
);
    import bitnet_board_pkg::*;
    import bitnet_model_pkg::VOCAB_SIZE;
    typedef enum logic [1:0] {IDLE,RUN,FINISH} state_t;
    state_t state;
    logic [1:0] enabled, pending, launched, finished;
    logic [31:0] tokens [2], counts [2];
    logic [15:0] logits [2];
    wire [32:0] row_end={1'b0,cmd_first_row}+{1'b0,cmd_rows};
    wire [33:0] capture_bytes=(({2'b0,cmd_rows}+34'd7)>>3)<<4;
    wire [40:0] hidden_end={1'b0,cmd_hidden_addr}+41'd5120;
    wire [40:0] logits_end={1'b0,cmd_logits_addr}+{7'd0,capture_bytes};
    wire descriptor_ok=cmd_rows!=0 && cmd_first_row<VOCAB_SIZE && row_end<=VOCAB_SIZE &&
        cmd_hidden_addr[3:0]==0 && {1'b0,cmd_hidden_addr}>=SCRATCH_BASE &&
        hidden_end<=SCRATCH_BASE+SCRATCH_BYTES &&
        (!cmd_capture || (cmd_logits_addr[3:0]==0 && {1'b0,cmd_logits_addr}>=SCRATCH_BASE &&
                          logits_end<=SCRATCH_BASE+SCRATCH_BYTES));
    wire overlap=cmd_capture && {1'b0,cmd_logits_addr}<hidden_end &&
                               {1'b0,cmd_hidden_addr}<logits_end;
    wire split=cmd_rows>8 && !overlap;
    wire [31:0] left_rows=split ? ((cmd_rows>>1)+32'd7)&32'hfffffff8 : cmd_rows;
    function automatic logic greater(input logic [15:0] a,b);
        if (a[14:0]==0 && b[14:0]==0) greater=0;
        else if (a[15]!=b[15]) greater=!a[15];
        else greater=a[15] ? a[14:0]<b[14:0] : a[14:0]>b[14:0];
    endfunction
    assign cmd_ready=resetn && !busy;
    assign child_cmd_valid=resetn && state==RUN ? pending : 2'b00;
    always_ff @(posedge clk) begin
        if (!resetn) begin
            state<=IDLE; busy<=0; done<=0; errors<=0; engine_errors<=0;
            selected_token<=32'hffffffff; selected_logit<=0; completed_rows<=0;
            cycles<=0; read_beats<=0; write_beats<=0;
            enabled<=0; pending<=0; launched<=0; finished<=0;
            child_hidden_addr<=0; child_capture<=0;
            for (int i=0;i<2;i++) begin
                child_logits_addr[i]<=0; child_first_row[i]<=0; child_rows[i]<=0;
                tokens[i]<=32'hffffffff; counts[i]<=0; logits[i]<=0;
            end
        end else if (cmd_valid && cmd_ready) begin
            done<=0; errors<=0; engine_errors<=0;
            selected_token<=32'hffffffff; selected_logit<=0; completed_rows<=0;
            cycles<=0; read_beats<=0; write_beats<=0;
            enabled<=split ? 2'b11 : 2'b01;
            pending<=split ? 2'b11 : 2'b01; launched<=0; finished<=0;
            child_hidden_addr<=cmd_hidden_addr; child_capture<=cmd_capture;
            child_logits_addr[0]<=cmd_logits_addr;
            child_logits_addr[1]<=cmd_logits_addr+40'(left_rows*2);
            child_first_row[0]<=cmd_first_row; child_first_row[1]<=cmd_first_row+left_rows;
            child_rows[0]<=left_rows; child_rows[1]<=cmd_rows-left_rows;
            for (int i=0;i<2;i++) begin tokens[i]<=32'hffffffff; counts[i]<=0; logits[i]<=0; end
            if (!descriptor_ok) begin done<=1; errors<=1; pending<=0; end
            else begin state<=RUN; busy<=1; end
        end else if (busy) begin
            cycles<=cycles+1;
            read_beats<=(launched[0] ? child_read_beats[0] : 0)+
                        (launched[1] ? child_read_beats[1] : 0);
            write_beats<=(launched[0] ? child_write_beats[0] : 0)+
                         (launched[1] ? child_write_beats[1] : 0);
            if (state==RUN) begin
                for (int i=0;i<2;i++) begin
                    if (pending[i] && child_cmd_ready[i]) begin pending[i]<=0; launched[i]<=1; end
                    if (launched[i] && child_done[i]) begin
                        finished[i]<=1; tokens[i]<=child_token[i];
                        logits[i]<=child_logit[i]; counts[i]<=child_completed_rows[i];
                    end
                end
                // OR both children together, including simultaneous faults.
                errors<=errors | ((launched[0] && child_done[0]) ? child_errors[0] : 4'd0) |
                                 ((launched[1] && child_done[1]) ? child_errors[1] : 4'd0);
                engine_errors<=engine_errors |
                    ((launched[0] && child_done[0]) ? child_engine_errors[0] : 3'd0) |
                    ((launched[1] && child_done[1]) ? child_engine_errors[1] : 3'd0);
                if ((finished & enabled)==enabled) state<=FINISH;
            end else if (state==FINISH) begin
                completed_rows<=counts[0]+counts[1];
                if (errors==0) begin
                    if (enabled[1] && greater(logits[1],logits[0])) begin
                        selected_token<=tokens[1]; selected_logit<=logits[1];
                    end else begin selected_token<=tokens[0]; selected_logit<=logits[0]; end
                end
                busy<=0; done<=1; state<=IDLE;
            end
        end else if (ack) done<=0;
    end
endmodule
