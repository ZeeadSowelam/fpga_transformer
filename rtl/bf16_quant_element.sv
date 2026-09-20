`timescale 1ns / 1ps
// One BF16 activation -> ActQuant int8 level -> exact shared int16 coefficient.
// Five elastic stages: significand product, FP32 rounding, integer rounding,
// ROM, sign application. The scale is positive normal FP32 from bf16_quant_params;
// the activation belongs to that vector (so its rounded magnitude is <=127).
// Bad operands, out-of-range levels/banks, or incoming errors return zero+error.
module bf16_quant_element (
    input logic clk, resetn,
    input logic in_valid,
    output logic in_ready,
    input logic [15:0] in_value,
    input logic [31:0] in_scale,
    input logic [7:0] in_bank,
    input logic in_last, in_error,
    output logic out_valid,
    input logic out_ready,
    output logic signed [15:0] out_coefficient,
    output logic signed [7:0] out_q,
    output logic out_last, out_error
);
    import bitnet_float_pkg::*;
    // 128 ordinary banks fit exactly in 16K entries; the 128-entry floor
    // bank must not double the block-ROM address depth for the entire table.
    logic [14:0] coefficient_init[0:16511];
    (* rom_style="block" *) logic [14:0] coefficient_main[0:16383];
    (* rom_style="distributed" *) logic [14:0] coefficient_floor[0:127];
    initial begin
        $readmemh("quant_coeff.mem",coefficient_init);
        for(integer i=0;i<16384;i++) coefficient_main[i]=coefficient_init[i];
        for(integer i=0;i<128;i++) coefficient_floor[i]=coefficient_init[16384+i];
    end
    logic product_valid, product_ready, round_valid, round_ready, level_valid, level_ready, rom_valid, rom_ready;
    logic [31:0] product_q, rounded_product, rounded_q, level;
    logic signed [10:0] integer_shift_q;
    logic round_overflow,round_sign,round_last,round_error;
    logic [7:0] round_bank;
    logic signed [9:0] power_q;
    logic [7:0] bank_q;
    logic sign_q,last_q,error_q,level_sign,level_last,level_error,rom_sign,rom_last,rom_error;
    logic [6:0] level_q,rom_level;
    logic [14:0] coefficient_address,coefficient_q;
    integer leading;
    wire [7:0] mantissa={in_value[14:7]!=0,in_value[6:0]};
    always_comb begin
        leading=0;
        for (integer i=0;i<32;i++) if (product_q[i]) leading=i;
        // Preserve the FP32 product rounding before the integer rounding.
        rounded_product=round_shift(product_q,leading-23);
        if (round_overflow) level=128;
        else level=round_shift(rounded_q,$signed(integer_shift_q));
    end
    assign rom_ready=!out_valid || out_ready;
    assign level_ready=!rom_valid || rom_ready;
    assign round_ready=!level_valid || level_ready;
    assign product_ready=!round_valid || round_ready;
    assign in_ready=resetn && (!product_valid || product_ready);
    always_ff @(posedge clk) if (level_valid && level_ready) begin
        if(coefficient_address[14]) coefficient_q<=coefficient_floor[coefficient_address[6:0]];
        else coefficient_q<=coefficient_main[coefficient_address[13:0]];
    end
    always_ff @(posedge clk) begin
        if (!resetn) begin
            product_valid<=0; product_q<=0; power_q<=0; bank_q<=0; sign_q<=0; last_q<=0; error_q<=0;
            round_valid<=0; rounded_q<=0; integer_shift_q<=0; round_overflow<=0;
            round_sign<=0; round_last<=0; round_error<=0; round_bank<=0;
            level_valid<=0; level_q<=0; level_sign<=0; level_last<=0; level_error<=0; coefficient_address<=0;
            rom_valid<=0; rom_sign<=0; rom_last<=0; rom_error<=0; rom_level<=0;
            out_valid<=0; out_coefficient<=0; out_q<=0; out_last<=0; out_error<=0;
        end else begin
            if (in_ready) begin
                product_valid<=in_valid;
                if (in_valid) begin
                    product_q<=mantissa*{1'b1,in_scale[22:0]};
                    power_q<=10'(in_value[14:7]==0 ? 1 : in_value[14:7])+10'(in_scale[30:23])-10'd284;
                    bank_q<=in_bank; sign_q<=in_value[15]; last_q<=in_last;
                    error_q<=in_error || in_value[14:7]==255 || in_scale[31] ||
                             in_scale[30:23]==0 || in_scale[30:23]==255 || in_bank>128;
                end
            end
            if (product_ready) begin
                round_valid<=product_valid;
                if (product_valid) begin
                    rounded_q<=rounded_product;
                    integer_shift_q<=11'(23-leading-$signed(power_q));
                    round_overflow<=leading+$signed(power_q)>=7;
                    round_sign<=sign_q; round_last<=last_q; round_error<=error_q; round_bank<=bank_q;
                end
            end
            if (round_ready) begin
                level_valid<=round_valid;
                if (round_valid) begin
                    level_q<=level[6:0]; level_sign<=round_sign; level_last<=round_last;
                    level_error<=round_error || level>127;
                    coefficient_address<=round_error || level>127 ? 15'd0 : {round_bank,level[6:0]};
                end
            end
            if (level_ready) begin
                rom_valid<=level_valid;
                if (level_valid) begin
                    rom_sign<=level_sign; rom_last<=level_last; rom_error<=level_error; rom_level<=level_q;
                end
            end
            if (rom_ready) begin
                out_valid<=rom_valid;
                if (rom_valid) begin
                    out_last<=rom_last; out_error<=rom_error;
                    out_coefficient<=rom_error ? 16'd0 : rom_sign ? -$signed({1'b0,coefficient_q}) : $signed({1'b0,coefficient_q});
                    out_q<=rom_error ? 8'd0 : rom_sign ? -$signed({1'b0,rom_level}) : $signed({1'b0,rom_level});
                end
            end
        end
    end
endmodule
