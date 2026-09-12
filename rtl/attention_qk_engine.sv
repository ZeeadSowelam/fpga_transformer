`timescale 1ns / 1ps
// One Q head reused across 1..4096 contiguous cached K heads. Each head has
// 128 BF16 elements, transported in sixteen 128-bit beats. Output scores are
// scalar BF16, ready for the softmax row buffer. Position applies causal masking.
module attention_qk_engine (
    input logic clk, resetn,
    input logic cmd_valid,
    output logic cmd_ready,
    input logic [12:0] cmd_tokens, cmd_position,
    input logic ack,
    output logic busy, done,
    output logic [2:0] errors, // descriptor, stream marker, non-finite arithmetic
    input logic [127:0] q_data, k_data,
    input logic q_valid, q_last, k_valid, k_last,
    output logic q_ready, k_ready,
    output logic [15:0] out_score,
    output logic out_valid, out_last,
    input logic out_ready
);
    typedef enum logic [2:0] {IDLE,LOAD_Q,LOAD_K,ISSUE,WAIT_SCORE,EMIT} state_t;
    state_t state;
    logic [2047:0] query, key;
    logic [12:0] tokens, position, token;
    logic [3:0] beat;
    logic [6:0] element;
    // The pinned CPU BF16 dot accumulates each adjacent pair high element first.
    // Keep stream framing and the logical last counter independent of this order.
    wire [6:0] operand_element={element[6:1],~element[0]};
    logic pair_ready, score_valid;
    logic [15:0] score;
    logic [1:0] score_errors;
    bf16_attention_score dot (
        .clk(clk),.resetn(resetn),
        .in_valid(state==ISSUE),.in_ready(pair_ready),
        .in_q(query[operand_element*16+:16]),.in_k(key[operand_element*16+:16]),
        .in_last(element==127),.out_valid(score_valid),
        .out_ready(state==WAIT_SCORE),.out_dot(),.out_score(score),.out_errors(score_errors)
    );
    assign cmd_ready=resetn && state==IDLE;
    assign q_ready=resetn && state==LOAD_Q;
    assign k_ready=resetn && state==LOAD_K;
    assign out_valid=resetn && state==EMIT;
    assign out_last=token==tokens-1;
    always_ff @(posedge clk) begin
        if (!resetn) begin
            state<=IDLE; busy<=0; done<=0; errors<=0; out_score<=0;
            tokens<=0; position<=0; token<=0; beat<=0; element<=0;
        end else begin
            if (ack) done<=0;
            case (state)
                IDLE: if (cmd_valid) begin
                    done<=0; errors<=0; token<=0; beat<=0; element<=0;
                    if (cmd_tokens==0 || cmd_tokens>4096 || cmd_position>=cmd_tokens) begin
                        done<=1; errors<=1;
                    end else begin
                        tokens<=cmd_tokens; position<=cmd_position;
                        state<=LOAD_Q; busy<=1;
                    end
                end
                LOAD_Q: if (q_valid) begin
                    query[beat*128+:128]<=q_data;
                    if (q_last!=(beat==15)) errors[1]<=1;
                    beat<=beat+1;
                    if (beat==15) state<=LOAD_K;
                end
                LOAD_K: if (k_valid) begin
                    key[beat*128+:128]<=k_data;
                    if (k_last!=(beat==15 && token==tokens-1)) errors[1]<=1;
                    beat<=beat+1;
                    if (beat==15) begin element<=0; state<=ISSUE; end
                end
                ISSUE: if (pair_ready) begin
                    element<=element+1;
                    if (element==127) state<=WAIT_SCORE;
                end
                WAIT_SCORE: if (score_valid) begin
                    out_score<=token>position ? 16'hff7f : score;
                    errors<=errors | {score_errors[1],score_errors[0],1'b0};
                    state<=EMIT;
                end
                EMIT: if (out_ready) begin
                    if (token==tokens-1) begin busy<=0; done<=1; state<=IDLE; end
                    else begin token<=token+1; beat<=0; state<=LOAD_K; end
                end
                default: state<=IDLE;
            endcase
        end
    end
endmodule
