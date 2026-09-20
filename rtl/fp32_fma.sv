`timescale 1ns / 1ps
// FP32 fused multiply-add: full 48-bit product, aligned addition, one RNE round.
// Product, alignment and addition have separate cycles; no intermediate FP32 round.
module fp32_fma (
    input logic clk, resetn,
    input logic in_valid,
    output logic in_ready,
    input logic [31:0] in_a, in_b, in_c,
    output logic out_valid,
    input logic out_ready,
    output logic [31:0] out_value
);
    import bitnet_fp32_pkg::*;
    typedef enum logic [2:0] {IDLE,ALIGN,ADD,ROUND,EMIT} state_t;
    state_t state;
    fp32_partial_t product, sum;
    logic [31:0] addend;
    typedef struct packed {
        logic bypass;
        fp32_partial_t result;
        logic [51:0] major, shifted;
        logic major_sign, minor_sign;
        logic signed [11:0] weight;
    } aligned_t;
    aligned_t aligned;
    wire [51:0] total=aligned.major_sign==aligned.minor_sign ?
        aligned.major+aligned.shifted : aligned.major-aligned.shifted;

    function automatic aligned_t align_product(input fp32_partial_t p,
                                                 input logic [31:0] c);
        logic [51:0] ps, cs, major, minor, shifted;
        logic signed [12:0] pe, ce, weight;
        logic major_sign, minor_sign, sticky;
        integer pl, cl, distance;
        begin
            align_product='0;
            align_product.bypass=1'b1;
            if (p.special) align_product.result=fp32_add_partial(p.value,c);
            else if (fp32_is_nan(c)) align_product.result=fp32_special(FP32_QNAN);
            else if (fp32_is_inf(c)) align_product.result=fp32_special(c);
            else if (p.significand==0) align_product.result=fp32_add_partial({p.sign,31'd0},c);
            else if (c[30:0]==0) align_product.result=p;
            else begin
                ps=p.significand;
                cs={28'd0,c[30:23]!=0,c[22:0]};
                pl=0; cl=0;
                for (integer i=0;i<52;i++) begin
                    if (ps[i]) pl=i;
                    if (cs[i]) cl=i;
                end
                // Bit 50 is the normalized leading bit. The full product has
                // at most 48 bits, leaving three exact low bits before alignment.
                ps=ps << (50-pl); cs=cs << (50-cl);
                pe=13'($signed(p.exponent))-13'(50-pl);
                ce=13'({5'd0,c[30:23]==0 ? 8'd1 : c[30:23]})-13'(50-cl);
                if (pe>ce || (pe==ce && ps>=cs)) begin
                    major=ps; minor=cs; weight=pe; distance=integer'(pe-ce);
                    major_sign=p.sign; minor_sign=c[31];
                end else begin
                    major=cs; minor=ps; weight=ce; distance=integer'(ce-pe);
                    major_sign=c[31]; minor_sign=p.sign;
                end
                sticky=0;
                for (integer i=0;i<52;i++)
                    if (i<distance) sticky=sticky | minor[i];
                shifted=distance>=52 ? 52'd0 : minor >> distance;
                shifted=shifted | {51'd0,sticky};
                align_product.bypass=1'b0;
                align_product.major=major; align_product.shifted=shifted;
                align_product.major_sign=major_sign; align_product.minor_sign=minor_sign;
                align_product.weight=12'(weight);
            end
        end
    endfunction

    assign in_ready=resetn && state==IDLE;
    assign out_valid=resetn && state==EMIT;
    always_ff @(posedge clk) begin
        if (!resetn) begin
            state<=IDLE; product<='0; sum<='0; aligned<='0; addend<=0; out_value<=0;
        end else case (state)
            IDLE: if (in_valid) begin
                product<=fp32_mul_partial(in_a,in_b); addend<=in_c; state<=ALIGN;
            end
            ALIGN: begin aligned<=align_product(product,addend); state<=ADD; end
            ADD: begin
                sum<=aligned.bypass ? aligned.result :
                    fp32_partial_t'('{special:1'b0,value:32'd0,
                                      sign:total!=0 && aligned.major_sign,
                                      exponent:aligned.weight,significand:total});
                state<=ROUND;
            end
            ROUND: begin out_value<=fp32_round(sum); state<=EMIT; end
            EMIT: if (out_ready) state<=IDLE;
            default: state<=IDLE;
        endcase
    end
endmodule
