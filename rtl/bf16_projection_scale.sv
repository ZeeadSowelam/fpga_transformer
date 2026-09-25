`timescale 1ns / 1ps
// Six elastic stages implementing the verified projection output contract:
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
    // An underflowed normal FP32 significand has 24 meaningful bits. Shift
    // distances above 24 round to zero; distances 1..24 keep guard and sticky.
    function automatic logic [23:0] round_underflow24(input logic [23:0] significand,
                                                       input logic [4:0] distance);
        logic [25:0] jammed;
        begin
            jammed={significand,2'b00};
            if (distance[4]) jammed=(jammed>>16) | {25'd0,(|jammed[15:0])};
            if (distance[3]) jammed=(jammed>>8) | {25'd0,(|jammed[7:0])};
            if (distance[2]) jammed=(jammed>>4) | {25'd0,(|jammed[3:0])};
            if (distance[1]) jammed=(jammed>>2) | {25'd0,(|jammed[1:0])};
            if (distance[0]) jammed=(jammed>>1) | {25'd0,jammed[0]};
            round_underflow24=jammed[25:2]
                + {23'd0,(jammed[1] && (jammed[0] || jammed[2]))};
        end
    endfunction

    function automatic logic [31:0] scaled_fp32(input logic [31:0] value,
                                                  input logic signed [9:0] exponent);
        logic [4:0] distance;
        logic [23:0] subnormal;
        begin
            distance=5'(10'sd1-exponent);
            subnormal=round_underflow24({1'b1,value[22:0]},distance);
            if (value[30:0]==0) scaled_fp32=value;
            else if (exponent>=10'sd255) scaled_fp32={value[31],8'hff,23'd0};
            else if (exponent>0) scaled_fp32={value[31],8'(exponent),value[22:0]};
            else if (exponent < -10'sd23) scaled_fp32={value[31],31'd0};
            else scaled_fp32={value[31],7'd0,subnormal};
        end
    endfunction

    logic converted_valid, converted_ready, exponent_valid, exponent_ready;
    logic scaled_valid, scaled_ready, linear_valid, linear_ready;
    logic [31:0] converted, exponent_value_q, scaled_q;
    logic signed [8:0] shift_q;
    logic signed [9:0] exponent_q;
    logic [15:0] scale_q, exponent_scale_q, scaled_scale_q, linear_q, linear_scale_q;
    logic last_q, error_q, exponent_last_q, exponent_error_q;
    logic scaled_last_q, scaled_error_q, linear_last_q, linear_error_q;
    assign scaled_ready=!linear_valid || linear_ready;
    assign exponent_ready=!scaled_valid || scaled_ready;
    assign converted_ready=!exponent_valid || exponent_ready;
    assign in_ready=resetn && (!converted_valid || converted_ready);
    always_ff @(posedge clk) begin
        if (!resetn) begin
            converted_valid<=0; converted<=0; shift_q<=0; scale_q<=0; last_q<=0; error_q<=0;
            exponent_valid<=0; exponent_value_q<=0; exponent_q<=0;
            exponent_scale_q<=0; exponent_last_q<=0; exponent_error_q<=0;
            scaled_valid<=0; scaled_q<=0; scaled_scale_q<=0;
            scaled_last_q<=0; scaled_error_q<=0;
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
                exponent_valid<=converted_valid;
                if (converted_valid) begin
                    exponent_value_q<=converted;
                    exponent_q<=10'({1'b0,converted[30:23]})+10'($signed(shift_q));
                    exponent_scale_q<=scale_q; exponent_last_q<=last_q; exponent_error_q<=error_q;
                end
            end
            if (exponent_ready) begin
                scaled_valid<=exponent_valid;
                if (exponent_valid) begin
                    scaled_q<=scaled_fp32(exponent_value_q,exponent_q);
                    scaled_scale_q<=exponent_scale_q;
                    scaled_last_q<=exponent_last_q; scaled_error_q<=exponent_error_q;
                end
            end
            if (scaled_ready) begin
                linear_valid<=scaled_valid;
                if (scaled_valid) begin
                    linear_q<=fp32_to_bf16(scaled_q);
                    linear_scale_q<=scaled_scale_q;
                    linear_last_q<=scaled_last_q; linear_error_q<=scaled_error_q;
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
