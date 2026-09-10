`timescale 1ns / 1ps
// Two elastic stages. IEEE BF16 round-nearest-even, gradual underflow, signed
// zero and canonical quiet NaN. Error flags any nonfinite input/output or the
// incoming error. For BF16 operands the exact 16-bit significand product has
// enough precision to reproduce BF16(FP32(a)*FP32(b)), including subnormals.
module bf16_mul (
    input logic clk, resetn,
    input logic in_valid,
    output logic in_ready,
    input logic [15:0] in_a, in_b,
    input logic in_last, in_error,
    output logic out_valid,
    input logic out_ready,
    output logic [15:0] out_value,
    output logic out_last, out_error
);
    import bitnet_float_pkg::*;
    logic product_valid, product_ready, sign_q, last_q, error_q, special_q;
    logic [15:0] product_q, special_value_q, rounded;
    logic signed [9:0] power_q;
    wire [7:0] a_mantissa={in_a[14:7]!=0,in_a[6:0]};
    wire [7:0] b_mantissa={in_b[14:7]!=0,in_b[6:0]};
    wire a_special=in_a[14:7]==255;
    wire b_special=in_b[14:7]==255;
    wire nan_result=(a_special && in_a[6:0]!=0) || (b_special && in_b[6:0]!=0) ||
                    (a_special && in_b[14:0]==0) || (b_special && in_a[14:0]==0);
    assign product_ready=!out_valid || out_ready;
    assign in_ready=resetn && (!product_valid || product_ready);
    assign rounded=special_q ? special_value_q : bf16_product_round(sign_q,product_q,power_q);
    always_ff @(posedge clk) begin
        if (!resetn) begin
            product_valid<=0; product_q<=0; power_q<=0; sign_q<=0;
            last_q<=0; error_q<=0; special_q<=0; special_value_q<=0;
            out_valid<=0; out_value<=0; out_last<=0; out_error<=0;
        end else begin
            if (in_ready) begin
                product_valid<=in_valid;
                if (in_valid) begin
                    product_q<=a_mantissa*b_mantissa;
                    power_q<=10'(in_a[14:7]==0 ? 1 : in_a[14:7])+
                             10'(in_b[14:7]==0 ? 1 : in_b[14:7])-10'd268;
                    sign_q<=in_a[15]^in_b[15]; last_q<=in_last;
                    error_q<=in_error || a_special || b_special;
                    special_q<=a_special || b_special;
                    special_value_q<=nan_result ? 16'h7fc0 : {in_a[15]^in_b[15],8'hff,7'd0};
                end
            end
            if (product_ready) begin
                out_valid<=product_valid;
                if (product_valid) begin
                    out_value<=rounded; out_last<=last_q;
                    out_error<=error_q || rounded[14:7]==255;
                end
            end
        end
    end
endmodule
