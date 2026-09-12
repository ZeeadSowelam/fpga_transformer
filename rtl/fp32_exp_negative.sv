`timescale 1ns / 1ps
// Softmax exp for non-positive FP32 inputs. Range reduction and a degree-14
// polynomial use Q48 integers; only the final result rounds to FP32. This is
// an approximation, not a claim of correctly-rounded exp for every FP32 input.
module fp32_exp_negative (
    input logic clk,resetn,
    input logic in_valid,
    output logic in_ready,
    input logic [31:0] in_value,
    output logic out_valid,
    input logic out_ready,
    output logic [31:0] out_value,
    output logic out_error
);
    import bitnet_fp32_pkg::*;
    import bitnet_exp_pkg::*;
    typedef enum logic [3:0] {IDLE,RANGE_MUL,RANGE_INDEX,RANGE_OFFSET,RESIDUAL,
                             POLY_MUL,POLY_ADD,ROUND,EMIT} state_t;
    state_t state;
    logic [54:0] magnitude;
    logic [103:0] range_product;
    logic [55:0] offset;
    logic [7:0] power;
    logic signed [49:0] residual,polynomial;
    logic signed [99:0] product;
    logic [3:0] coefficient;
    fp32_partial_t result;
    always_comb begin
        result='0;
        result.exponent=12'sd102-$signed({4'd0,power});
        result.significand={2'd0,polynomial};
    end
    assign in_ready=resetn && state==IDLE;
    assign out_valid=resetn && state==EMIT;
    always_ff @(posedge clk) begin
        if (!resetn) begin
            state<=IDLE; out_value<=0; out_error<=0;
            magnitude<=0; range_product<=0; offset<=0; power<=0;
            residual<=0; polynomial<=0; product<=0; coefficient<=0;
        end else case(state)
            IDLE: if (in_valid) begin
                out_error<=0;
                if (fp32_is_nan(in_value) || (!in_value[31] && in_value[30:0]!=0)) begin
                    out_value<=FP32_QNAN; out_error<=1; state<=EMIT;
                end else if (in_value[30:0]==0) begin
                    out_value<=32'h3f800000; state<=EMIT;
                end else if (in_value[30:0]>=31'h42d00000) begin
                    // exp(-104) is below half of the smallest FP32 subnormal.
                    out_value<=0; state<=EMIT;
                end else begin
                    if (in_value[30:23]>=102)
                        magnitude<={31'd0,1'b1,in_value[22:0]} << (in_value[30:23]-8'd102);
                    else if (in_value[30:23]<48) magnitude<=0;
                    else magnitude<={31'd0,1'b1,in_value[22:0]} >> (8'd102-in_value[30:23]);
                    state<=RANGE_MUL;
                end
            end
            RANGE_MUL: begin range_product<=magnitude*EXP_LOG2E; state<=RANGE_INDEX; end
            RANGE_INDEX: begin power<=range_product[103:96]; state<=RANGE_OFFSET; end
            RANGE_OFFSET: begin offset<=power*EXP_LN2; state<=RESIDUAL; end
            RESIDUAL: begin
                residual<=$signed(50'(magnitude-offset));
                polynomial<=exp_coefficient(14); coefficient<=13; state<=POLY_MUL;
            end
            POLY_MUL: begin product<=polynomial*residual; state<=POLY_ADD; end
            POLY_ADD: begin
                polynomial<=50'(product >>> 48)+exp_coefficient(coefficient);
                if (coefficient==0) state<=ROUND;
                else begin coefficient<=coefficient-1; state<=POLY_MUL; end
            end
            ROUND: begin out_value<=fp32_round(result); state<=EMIT; end
            EMIT: if (out_ready) state<=IDLE;
            default: state<=IDLE;
        endcase
    end
endmodule
