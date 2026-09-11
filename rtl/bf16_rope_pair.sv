`timescale 1ns / 1ps
// One pair of half-split head elements per cycle. The same coefficient applies
// to both halves: y0=BF16(BF16(x0*cos)+BF16(-x1*sin)),
//                    y1=BF16(BF16(x1*cos)+BF16( x0*sin)).
// Coefficients are supplied by the position engine, not computed in this block.
module bf16_rope_pair (
    input logic clk, resetn,
    input logic in_valid,
    output logic in_ready,
    input logic [15:0] in_low, in_high, in_cos, in_sin,
    input logic in_last,
    output logic out_valid,
    input logic out_ready,
    output logic [15:0] out_low, out_high,
    output logic out_last, out_error
);
    import bitnet_fp32_pkg::*;
    import bitnet_float_pkg::fp32_to_bf16;
    fp32_partial_t products[0:3], sums[0:1];
    logic [15:0] rounded[0:3];
    logic [3:0] valid, last;
    wire advance=!valid[3] || out_ready;
    assign in_ready=resetn && advance;
    assign out_valid=resetn && valid[3];
    assign out_last=last[3];
    assign out_error=out_low[14:7]==255 || out_high[14:7]==255;
    always_ff @(posedge clk) begin
        if (!resetn) begin
            valid<=0; last<=0; out_low<=0; out_high<=0;
        end else if (advance) begin
            valid<={valid[2:0],in_valid};
            last<={last[2:0],in_last};
            if (in_valid) begin
                products[0]<=fp32_mul_partial({in_low,16'd0},{in_cos,16'd0});
                products[1]<=fp32_mul_partial({~in_high[15],in_high[14:0],16'd0},{in_sin,16'd0});
                products[2]<=fp32_mul_partial({in_high,16'd0},{in_cos,16'd0});
                products[3]<=fp32_mul_partial({in_low,16'd0},{in_sin,16'd0});
            end
            if (valid[0]) for (integer i=0;i<4;i++)
                rounded[i]<=fp32_to_bf16(fp32_round(products[i]));
            if (valid[1]) begin
                sums[0]<=fp32_add_partial({rounded[0],16'd0},{rounded[1],16'd0});
                sums[1]<=fp32_add_partial({rounded[2],16'd0},{rounded[3],16'd0});
            end
            if (valid[2]) begin
                out_low<=fp32_to_bf16(fp32_round(sums[0]));
                out_high<=fp32_to_bf16(fp32_round(sums[1]));
            end
        end
    end
endmodule
