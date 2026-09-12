`timescale 1ns / 1ps
// Exact signed LM-head accumulator * 2**-170 -> BF16, round-to-nearest-even.
// Three elastic stages: magnitude, extraction, rounding. The full 315-bit
// signed input range is supported, including BF16 underflow and overflow.
module lm_head_round (
    input logic clk, resetn,
    input logic in_valid,
    output logic in_ready,
    input logic signed [314:0] in_sum,
    output logic out_valid,
    input logic out_ready,
    output logic [15:0] out_value
);
    logic [1:0] valid;
    logic sign0, sign1, normal1, zero1, guard1, sticky1;
    logic [314:0] magnitude;
    logic [7:0] fraction1;
    logic signed [9:0] exponent1;
    logic [8:0] leading, shift;
    logic [314:0] discarded;
    wire advance=!out_valid || out_ready;
    wire [8:0] rounded={1'b0,fraction1} + 9'(guard1 && (sticky1 || fraction1[0]));
    wire signed [9:0] final_exponent=exponent1 + (rounded[8] ? 10'sd1 : 10'sd0);
    wire [7:0] biased_exponent=8'(final_exponent+10'sd127);
    assign in_ready=resetn && advance;
    always_comb begin
        leading=0;
        for (integer i=0;i<315;i=i+1)
            if (magnitude[i]) leading=9'(i);
        shift=leading<44 ? 9'd37 : leading-9'd7;
        discarded=magnitude << (9'd315-shift);
    end
    always_ff @(posedge clk) begin
        if (!resetn) begin
            valid<=0; out_valid<=0; out_value<=0; magnitude<=0;
            sign0<=0; sign1<=0; normal1<=0; zero1<=0; guard1<=0; sticky1<=0;
            fraction1<=0; exponent1<=0;
        end else if (advance) begin
            valid<={valid[0],in_valid}; out_valid<=valid[1];
            if (in_valid) begin
                sign0<=in_sum[314];
                magnitude<=in_sum[314] ? -in_sum : in_sum;
            end
            if (valid[0]) begin
                sign1<=sign0; zero1<=magnitude==0; normal1<=leading>=44;
                exponent1<=$signed({1'b0,leading})-10'sd170;
                fraction1<=8'(magnitude>>shift);
                guard1<=discarded[314]; sticky1<=|discarded[313:0];
            end
            if (valid[1]) begin
                if (zero1) out_value<=0;
                else if (!normal1) out_value<={sign1,7'd0,rounded[7:0]};
                else if (final_exponent>127) out_value<={sign1,8'hff,7'd0};
                else out_value<={sign1,biased_exponent,rounded[8] ? 7'd0 : rounded[6:0]};
            end
        end
    end
endmodule
