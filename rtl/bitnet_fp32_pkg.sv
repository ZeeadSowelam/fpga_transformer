`timescale 1ns / 1ps
// Correctly rounded IEEE-754 binary32 addition and multiplication. Each
// operation is split into an operand-alignment half and a normalize/round half
// so the halves can occupy separate pipeline stages. A partial result denotes
// (-1)**sign * significand * 2**(exponent-150), or a literal special value.
package bitnet_fp32_pkg;
    localparam logic [31:0] FP32_QNAN=32'h7fc00000;

    typedef struct packed {
        logic special;
        logic [31:0] value;
        logic sign;
        logic signed [11:0] exponent;
        logic [51:0] significand;
    } fp32_partial_t;

    function automatic logic fp32_is_nan(input logic [31:0] value);
        fp32_is_nan=value[30:23]==255 && value[22:0]!=0;
    endfunction

    function automatic logic fp32_is_inf(input logic [31:0] value);
        fp32_is_inf=value[30:23]==255 && value[22:0]==0;
    endfunction

    function automatic logic [31:0] bf16_to_fp32(input logic [15:0] value);
        bf16_to_fp32={value,16'd0};
    endfunction

    // torch.maximum propagates a NaN operand, so a negative NaN is not clamped.
    function automatic logic [15:0] bf16_relu(input logic [15:0] value);
        bf16_relu=(value[14:7]==255 && value[6:0]!=0) ? value
                  : (value[15] && value[14:0]!=0) ? 16'd0 : value;
    endfunction

    // Round to nearest, ties to even. Callers keep at most 52 significant bits,
    // so any shift wide enough to overflow the halfway constant yields zero.
    function automatic logic [63:0] fp32_round_shift(input logic [63:0] value,
                                                   input logic signed [12:0] shift);
        logic [63:0] retained;
        logic guard_bit, sticky;
        logic [5:0] distance;
        begin
            distance=6'(shift);
            guard_bit=0; sticky=0; retained=0;
            if (shift<=0) fp32_round_shift=value << -shift;
            else if (shift>=64) fp32_round_shift=0;
            else begin
                retained=value >> distance;
                guard_bit=value[distance-6'd1];
                // Constant bit tests avoid a shifted mask followed by a
                // 64-bit subtract and magnitude comparison on the round path.
                for (integer bit_index=0;bit_index<63;bit_index++)
                    if (7'(bit_index)+7'd1 < {1'b0,distance}) sticky=sticky | value[bit_index];
                fp32_round_shift=retained + {63'd0,(guard_bit && (sticky || retained[0]))};
            end
        end
    endfunction

    // Register between these functions to separate leading-bit/exponent
    // selection from the variable shift and round-to-nearest-even increment.
    typedef struct packed {
        logic special;
        logic [31:0] value;
        logic sign, subnormal;
        logic signed [12:0] exponent, shift;
        logic [51:0] significand;
    } fp32_round_input_t;

    function automatic fp32_round_input_t fp32_prepare_round(input fp32_partial_t partial);
        logic signed [12:0] leading, weight, exponent;
        begin
            fp32_prepare_round='0;
            fp32_prepare_round.sign=partial.sign;
            fp32_prepare_round.significand=partial.significand;
            if (partial.special || partial.significand==0) begin
                fp32_prepare_round.special=1;
                fp32_prepare_round.value=partial.special ? partial.value : {partial.sign,31'd0};
            end else begin
                leading=0;
                for(integer i=0;i<52;i++) if(partial.significand[i]) leading=13'(i);
                weight=13'($signed(partial.exponent));
                exponent=weight+leading-13'sd23;
                fp32_prepare_round.exponent=exponent;
                fp32_prepare_round.subnormal=exponent<=0;
                fp32_prepare_round.shift=exponent<=0 ? 13'sd1-weight : leading-13'sd23;
            end
        end
    endfunction

    function automatic logic [31:0] fp32_finish_round(input fp32_round_input_t prepared);
        logic [63:0] rounded;
        logic signed [12:0] exponent;
        begin
            rounded=fp32_round_shift({12'd0,prepared.significand},$signed(prepared.shift));
            exponent=$signed(prepared.exponent);
            if(prepared.special) fp32_finish_round=prepared.value;
            else if(prepared.subnormal) fp32_finish_round={prepared.sign,7'd0,rounded[23:0]};
            else begin
                if(rounded[24]) begin rounded=rounded>>1;exponent=exponent+13'sd1;end
                fp32_finish_round=exponent>=255 ? {prepared.sign,8'hff,23'd0}
                    : {prepared.sign,8'(exponent),rounded[22:0]};
            end
        end
    endfunction

    function automatic logic [31:0] fp32_round(input fp32_partial_t partial);
        logic signed [12:0] leading, exponent, weight;
        logic [63:0] rounded;
        begin
            // Reinterpret explicitly: packed struct members are not reliably
            // treated as signed by every tool.
            weight=13'($signed(partial.exponent));
            if (partial.special) fp32_round=partial.value;
            else if (partial.significand==0) fp32_round={partial.sign,31'd0};
            else begin
                leading=0;
                for (integer index=0;index<52;index++) if (partial.significand[index]) leading=13'(index);
                exponent=weight+leading-13'sd23;
                if (exponent<=0) begin
                    // Subnormal encoding; a rounding carry promotes the value to
                    // the smallest normal, which this bit pattern already is.
                    rounded=fp32_round_shift({12'd0,partial.significand},13'sd1-weight);
                    fp32_round={partial.sign,7'd0,rounded[23:0]};
                end else begin
                    rounded=fp32_round_shift({12'd0,partial.significand},leading-13'sd23);
                    if (rounded[24]) begin rounded=rounded >> 1; exponent=exponent+13'sd1; end
                    fp32_round=exponent>=255 ? {partial.sign,8'hff,23'd0}
                                             : {partial.sign,8'(exponent),rounded[22:0]};
                end
            end
        end
    endfunction

    function automatic fp32_partial_t fp32_special(input logic [31:0] value);
        fp32_special='{special:1'b1,value:value,sign:1'b0,exponent:12'sd0,significand:52'd0};
    endfunction

    // Guard, round and sticky bits below the aligned significands. Massive
    // cancellation only happens when the exponents differ by at most one, and
    // that case discards nothing, so three extra bits round correctly.
    function automatic fp32_partial_t fp32_add_partial(input logic [31:0] a, b);
        logic [31:0] major, minor;
        logic [8:0] major_exponent, minor_exponent;
        logic [26:0] aligned;
        logic [51:0] extended;
        logic [27:0] sum;
        integer shift;
        logic sticky, sign;
        begin
            if (fp32_is_nan(a) || fp32_is_nan(b)) fp32_add_partial=fp32_special(FP32_QNAN);
            else if (fp32_is_inf(a) && fp32_is_inf(b))
                fp32_add_partial=fp32_special(a[31]==b[31] ? a : FP32_QNAN);
            else if (fp32_is_inf(a)) fp32_add_partial=fp32_special(a);
            else if (fp32_is_inf(b)) fp32_add_partial=fp32_special(b);
            else begin
                major=b[30:0]>a[30:0] ? b : a;
                minor=b[30:0]>a[30:0] ? a : b;
                major_exponent=major[30:23]==0 ? 9'd1 : {1'b0,major[30:23]};
                minor_exponent=minor[30:23]==0 ? 9'd1 : {1'b0,minor[30:23]};
                shift=integer'(major_exponent)-integer'(minor_exponent);
                if (shift>31) shift=31;
                aligned={major[30:23]!=0,major[22:0],3'd0};
                extended={25'd0,minor[30:23]!=0,minor[22:0],3'd0};
                sticky=(extended & ((52'd1 << shift)-1))!=0;
                extended=(extended >> shift) | {51'd0,sticky};
                sum=major[31]==minor[31] ? {1'b0,aligned}+{1'b0,extended[26:0]}
                                         : {1'b0,aligned}-{1'b0,extended[26:0]};
                // An exact cancellation is +0 under round to nearest; two zero
                // operands keep a negative sign only when both are negative.
                sign=sum==0 ? (a[31] && b[31]) : major[31];
                fp32_add_partial='{special:1'b0,value:32'd0,sign:sign,
                                   exponent:$signed({3'd0,major_exponent})-12'sd3,
                                   significand:{24'd0,sum}};
            end
        end
    endfunction

    function automatic fp32_partial_t fp32_mul_partial(input logic [31:0] a, b);
        logic [8:0] a_exponent, b_exponent;
        logic [23:0] a_significand, b_significand;
        logic [47:0] product;
        begin
            if (fp32_is_nan(a) || fp32_is_nan(b)) fp32_mul_partial=fp32_special(FP32_QNAN);
            else if (fp32_is_inf(a)) fp32_mul_partial=fp32_special(b[30:0]==0 ? FP32_QNAN : {a[31]^b[31],31'h7f800000});
            else if (fp32_is_inf(b)) fp32_mul_partial=fp32_special(a[30:0]==0 ? FP32_QNAN : {a[31]^b[31],31'h7f800000});
            else begin
                a_exponent=a[30:23]==0 ? 9'd1 : {1'b0,a[30:23]};
                b_exponent=b[30:23]==0 ? 9'd1 : {1'b0,b[30:23]};
                a_significand={a[30:23]!=0,a[22:0]};
                b_significand={b[30:23]!=0,b[22:0]};
                // Assign through a full-width variable: a concatenated product
                // would be self-determined and truncate to 24 bits.
                product={24'd0,a_significand}*{24'd0,b_significand};
                fp32_mul_partial='{special:1'b0,value:32'd0,sign:a[31]^b[31],
                                   exponent:$signed({3'd0,a_exponent})+$signed({3'd0,b_exponent})-12'sd150,
                                   significand:{4'd0,product}};
            end
        end
    endfunction

    function automatic integer fp32_leading(input logic [23:0] value);
        begin
            fp32_leading=0;
            for (integer index=0;index<24;index++) if (value[index]) fp32_leading=index;
        end
    endfunction

    // Significand and exponent of a finite nonzero operand, with subnormals
    // shifted up so the implicit bit is always present.
    function automatic logic [23:0] fp32_normal_significand(input logic [31:0] value);
        logic [23:0] raw;
        begin
            raw={value[30:23]!=0,value[22:0]};
            fp32_normal_significand=value[30:23]!=0 ? raw : raw << (23-fp32_leading(raw));
        end
    endfunction

    function automatic integer fp32_normal_exponent(input logic [31:0] value);
        begin
            fp32_normal_exponent=value[30:23]!=0 ? integer'(value[30:23])
                                                 : 1-(23-fp32_leading({1'b0,value[22:0]}));
        end
    endfunction

    function automatic logic [31:0] fp32_add(input logic [31:0] a, b);
        fp32_add=fp32_round(fp32_add_partial(a,b));
    endfunction

    function automatic logic [31:0] fp32_mul(input logic [31:0] a, b);
        fp32_mul=fp32_round(fp32_mul_partial(a,b));
    endfunction
endpackage
