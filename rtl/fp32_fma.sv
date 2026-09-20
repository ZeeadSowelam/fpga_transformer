`timescale 1ns / 1ps
// FP32 fused multiply-add: full 48-bit product, aligned addition, one RNE round.
// Product, normalization, alignment and addition have separate cycles;
// no intermediate FP32 round.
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
    typedef enum logic [2:0] {IDLE,NORMALIZE,ALIGN,ADD,ROUND,EMIT} state_t;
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

    typedef struct packed {
        logic bypass;
        fp32_partial_t result;
        logic [51:0] ps, cs;
        logic signed [12:0] pe, ce;
        logic product_sign, addend_sign;
    } normalized_t;
    normalized_t normalized;

    function automatic normalized_t normalize_product(input fp32_partial_t p,
                                                       input logic [31:0] c);
        logic [51:0] ps, cs;
        integer pl, cl;
        begin
            normalize_product='0;
            normalize_product.bypass=1'b1;
            if (p.special) normalize_product.result=fp32_add_partial(p.value,c);
            else if (fp32_is_nan(c)) normalize_product.result=fp32_special(FP32_QNAN);
            else if (fp32_is_inf(c)) normalize_product.result=fp32_special(c);
            else if (p.significand==0) normalize_product.result=fp32_add_partial({p.sign,31'd0},c);
            else if (c[30:0]==0) normalize_product.result=p;
            else begin
                ps=p.significand;
                cs={28'd0,c[30:23]!=0,c[22:0]};
                pl=0; cl=0;
                for (integer i=0;i<52;i++) begin
                    if (ps[i]) pl=i;
                    if (cs[i]) cl=i;
                end
                // Bit 50 remains the exact normalized leading bit; the full
                // product has at most 48 bits, with no discarded low bits here.
                normalize_product.ps=ps << (50-pl);
                normalize_product.cs=cs << (50-cl);
                normalize_product.pe=13'($signed(p.exponent))-13'(50-pl);
                normalize_product.ce=13'({5'd0,c[30:23]==0 ? 8'd1 : c[30:23]})-13'(50-cl);
                normalize_product.product_sign=p.sign;
                normalize_product.addend_sign=c[31];
                normalize_product.bypass=1'b0;
            end
        end
    endfunction

    function automatic aligned_t align_product(input normalized_t n);
        logic [51:0] major, minor, shifted;
        logic signed [12:0] weight;
        logic major_sign, minor_sign, sticky;
        integer distance;
        begin
            align_product='0;
            align_product.bypass=n.bypass;
            align_product.result=n.result;
            if (!n.bypass) begin
                if (n.pe>n.ce || (n.pe==n.ce && n.ps>=n.cs)) begin
                    major=n.ps; minor=n.cs; weight=n.pe; distance=integer'(n.pe-n.ce);
                    major_sign=n.product_sign; minor_sign=n.addend_sign;
                end else begin
                    major=n.cs; minor=n.ps; weight=n.ce; distance=integer'(n.ce-n.pe);
                    major_sign=n.addend_sign; minor_sign=n.product_sign;
                end
                sticky=0;
                for (integer i=0;i<52;i++)
                    if (i<distance) sticky=sticky | minor[i];
                shifted=distance>=52 ? 52'd0 : minor >> distance;
                shifted=shifted | {51'd0,sticky};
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
            state<=IDLE; product<='0; sum<='0; aligned<='0; normalized<='0; addend<=0; out_value<=0;
        end else case (state)
            IDLE: if (in_valid) begin
                product<=fp32_mul_partial(in_a,in_b); addend<=in_c; state<=NORMALIZE;
            end
            NORMALIZE: begin normalized<=normalize_product(product,addend); state<=ALIGN; end
            ALIGN: begin aligned<=align_product(normalized); state<=ADD; end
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
