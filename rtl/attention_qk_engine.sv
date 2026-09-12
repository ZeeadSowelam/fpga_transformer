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
    import bitnet_fp32_pkg::*;
    import bitnet_float_pkg::fp32_to_bf16;
    // Two independent K rows alternate in the two-cycle accumulator pipeline.
    // Each row retains the CPU's reversed-adjacent-pair accumulation order.
    typedef enum logic [3:0] {IDLE,LOAD_Q,LOAD_K,ISSUE,DRAIN,SCALE,ROUND_SCORE,EMIT} state_t;
    state_t state;
    logic [2047:0] query, key0, key1;
    logic [12:0] tokens, position, token;
    logic [3:0] beat;
    logic [6:0] element;
    logic load_lane,issue_lane,emit_lane,has_second;
    wire [6:0] operand_element={element[6:1],~element[0]};
    wire [15:0] query_element=query[operand_element*16+:16];
    // An odd tail uses a dummy second dot, but never reads or emits a second K.
    wire [15:0] key_element=issue_lane && !has_second ? 16'd0 : (issue_lane ? key1[operand_element*16+:16] : key0[operand_element*16+:16]);
    logic [2:0] valid;
    logic lane0,lane1,lane2;
    logic [31:0] product,total[0:1];
    fp32_partial_t product_partial,sum_partial,scale_partial;
    wire [31:0] rounded_product=fp32_round(product_partial);
    wire [31:0] rounded_sum=fp32_round(sum_partial);
    wire [15:0] rounded_dot=fp32_to_bf16(total[emit_lane]);
    wire [15:0] rounded_score=fp32_to_bf16(fp32_round(scale_partial));
    assign cmd_ready=resetn && state==IDLE;
    assign q_ready=resetn && state==LOAD_Q;
    assign k_ready=resetn && state==LOAD_K;
    assign out_valid=resetn && state==EMIT;
    assign out_last=token==tokens-1;
    always_ff @(posedge clk) begin
        if (!resetn) begin
            state<=IDLE; busy<=0; done<=0; errors<=0; out_score<=0;
            tokens<=0; position<=0; token<=0; beat<=0; element<=0;
            load_lane<=0; issue_lane<=0; emit_lane<=0; has_second<=0;
            valid<=0; lane0<=0; lane1<=0; lane2<=0; product<=0;
            total[0]<=0; total[1]<=0;
        end else begin
            if (ack) done<=0;
            valid<={valid[1:0],state==ISSUE};
            if (state==ISSUE) begin
                product_partial<=fp32_mul_partial({query_element,16'd0},{key_element,16'd0});
                lane0<=issue_lane;
                if (query_element[14:7]==255 || key_element[14:7]==255) errors[2]<=1;
            end
            if (valid[0]) begin
                product<=rounded_product; lane1<=lane0;
                if (rounded_product[30:23]==255) errors[2]<=1;
            end
            if (valid[1]) begin
                sum_partial<=fp32_add_partial(total[lane1],product); lane2<=lane1;
            end
            if (valid[2]) begin
                total[lane2]<=rounded_sum;
                if (rounded_sum[30:23]==255) errors[2]<=1;
            end
            case (state)
                IDLE: if (cmd_valid) begin
                    done<=0; errors<=0; token<=0; beat<=0; element<=0;
                    load_lane<=0; issue_lane<=0; emit_lane<=0; has_second<=0;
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
                    if (load_lane) key1[beat*128+:128]<=k_data;
                    else key0[beat*128+:128]<=k_data;
                    if (k_last!=(beat==15 && token+{12'd0,load_lane}==tokens-1)) errors[1]<=1;
                    beat<=beat+1;
                    if (beat==15) begin
                        if (!load_lane && token+1<tokens) begin load_lane<=1; has_second<=1; end
                        else begin
                            element<=0; issue_lane<=0; emit_lane<=0;
                            total[0]<=0; total[1]<=0; state<=ISSUE;
                        end
                    end
                end
                ISSUE: begin
                    issue_lane<=!issue_lane;
                    if (issue_lane) begin
                        element<=element+1;
                        if (element==127) state<=DRAIN;
                    end
                end
                DRAIN: if (valid==0) state<=SCALE;
                SCALE: begin
                    scale_partial<=fp32_mul_partial({rounded_dot,16'd0},32'h3db504f3);
                    if (rounded_dot[14:7]==255) errors[2]<=1;
                    state<=ROUND_SCORE;
                end
                ROUND_SCORE: begin
                    out_score<=token>position ? 16'hff7f : rounded_score;
                    if (rounded_score[14:7]==255) errors[2]<=1;
                    state<=EMIT;
                end
                EMIT: if (out_ready) begin
                    if (token==tokens-1) begin busy<=0; done<=1; state<=IDLE; end
                    else begin
                        token<=token+1;
                        if (!emit_lane && has_second) begin emit_lane<=1; state<=SCALE; end
                        else begin beat<=0; load_lane<=0; has_second<=0; state<=LOAD_K; end
                    end
                end
                default: state<=IDLE;
            endcase
        end
    end
endmodule
