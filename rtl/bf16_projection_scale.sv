`timescale 1ns / 1ps
// Four elastic stages implementing the verified projection output contract:
// BF16(BF16(ldexp(FP32(int32_sum), shift)) * BF16(weight_scale)).
// Keep FP32 integer-conversion rounding: direct int32->BF16 is not equivalent.
module bf16_projection_scale (
    input logic clk, resetn,
    input logic in_valid,
    output logic in_ready,
    input logic signed [31:0] in_sum,
    input logic signed [8:0] in_shift,
    input logic [15:0] in_weight_scale,
    input logic in_last, in_error,
    output logic out_valid,
    input logic out_ready,
    output logic [15:0] out_value,
    output logic out_last, out_error
);
    import bitnet_float_pkg::*;
    logic converted_valid, converted_ready, linear_valid, linear_ready;
    logic [31:0] converted;
    logic signed [8:0] shift_q;
    logic [15:0] scale_q, linear_q, linear_scale_q;
    logic last_q, error_q, linear_last_q, linear_error_q;
    assign converted_ready=!linear_valid || linear_ready;
    assign in_ready=resetn && (!converted_valid || converted_ready);
    always_ff @(posedge clk) begin
        if (!resetn) begin
            converted_valid<=0; converted<=0; shift_q<=0; scale_q<=0; last_q<=0; error_q<=0;
            linear_valid<=0; linear_q<=0; linear_scale_q<=0; linear_last_q<=0; linear_error_q<=0;
        end else begin
            if (in_ready) begin
                converted_valid<=in_valid;
                if (in_valid) begin
                    converted<=int32_to_fp32(in_sum); shift_q<=in_shift;
                    scale_q<=in_weight_scale; last_q<=in_last; error_q<=in_error;
                end
            end
            if (converted_ready) begin
                linear_valid<=converted_valid;
                if (converted_valid) begin
                    linear_q<=fp32_to_bf16(scale_integer_fp32(converted,shift_q));
                    linear_scale_q<=scale_q; linear_last_q<=last_q; linear_error_q<=error_q;
                end
            end
        end
    end
    bf16_mul multiply (
        .clk(clk),.resetn(resetn),.in_valid(linear_valid),.in_ready(linear_ready),
        .in_a(linear_q),.in_b(linear_scale_q),.in_last(linear_last_q),.in_error(linear_error_q),
        .out_valid(out_valid),.out_ready(out_ready),.out_value(out_value),.out_last(out_last),.out_error(out_error)
    );
endmodule
