`timescale 1ns / 1ps
// Exact signed LM-head accumulator * 2**-170 -> BF16, round-to-nearest-even.
// Six elastic stages: magnitude, leading group, leading bit, extraction,
// sticky reduction, rounding. The full 315-bit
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
    logic [4:0] valid;
    logic sign0, sign1, sign2, sign3, sign4;
    logic zero1, zero2, zero3, zero4;
    logic normal2, normal3, normal4;
    logic guard3, guard4, sticky4;
    logic [314:0] magnitude, magnitude1, magnitude2;
    logic [7:0] fraction3, fraction4;
    logic signed [9:0] exponent2, exponent3, exponent4;
    logic [8:0] leading, shift2;
    logic [8:0] shift;
    logic [314:0] discarded;
    logic [19:0] discarded_groups, discarded_groups3;
    logic [511:0] padded;
    logic [31:0] groups;
    logic [15:0] group16, selected_group1;
    logic [7:0] group8, bit8;
    logic [3:0] group4, bit4;
    logic [1:0] group2, bit2;
    logic [4:0] group_index, group_index1;
    logic [3:0] bit_index;
    wire advance=!out_valid || out_ready;
    wire [8:0] rounded={1'b0,fraction4} + 9'(guard4 && (sticky4 || fraction4[0]));
    wire signed [9:0] final_exponent=exponent4 + (rounded[8] ? 10'sd1 : 10'sd0);
    wire [7:0] biased_exponent=8'(final_exponent+10'sd127);
    assign in_ready=resetn && advance;
    always_comb begin
        // Balanced 32-to-1 group selection, followed by balanced 16-to-1
        // selection inside the winning group. Padding covers all 315 bits.
        padded={197'd0,magnitude};
        for (integer i=0;i<32;i=i+1)
            groups[i]=|padded[16*i +: 16];
        group_index[4]=|groups[31:16];
        group16=group_index[4] ? groups[31:16] : groups[15:0];
        group_index[3]=|group16[15:8];
        group8=group_index[3] ? group16[15:8] : group16[7:0];
        group_index[2]=|group8[7:4];
        group4=group_index[2] ? group8[7:4] : group8[3:0];
        group_index[1]=|group4[3:2];
        group2=group_index[1] ? group4[3:2] : group4[1:0];
        group_index[0]=group2[1];

        bit_index[3]=|selected_group1[15:8];
        bit8=bit_index[3] ? selected_group1[15:8] : selected_group1[7:0];
        bit_index[2]=|bit8[7:4];
        bit4=bit_index[2] ? bit8[7:4] : bit8[3:0];
        bit_index[1]=|bit4[3:2];
        bit2=bit_index[1] ? bit4[3:2] : bit4[1:0];
        bit_index[0]=bit2[1];
        leading={group_index1,bit_index};
        shift=leading<44 ? 9'd37 : leading-9'd7;
        discarded=magnitude2 << (9'd315-shift2);
        for (integer i=0;i<19;i=i+1)
            discarded_groups[i]=|discarded[16*i +: 16];
        discarded_groups[19]=|discarded[313:304];
    end
    always_ff @(posedge clk) begin
        if (!resetn) begin
            valid<=0; out_valid<=0; out_value<=0;
            magnitude<=0; magnitude1<=0; magnitude2<=0;
            sign0<=0; sign1<=0; sign2<=0; sign3<=0; sign4<=0;
            zero1<=0; zero2<=0; zero3<=0; zero4<=0;
            normal2<=0; normal3<=0; normal4<=0;
            guard3<=0; guard4<=0; sticky4<=0;
            fraction3<=0; fraction4<=0;
            exponent2<=0; exponent3<=0; exponent4<=0; shift2<=0;
            group_index1<=0; selected_group1<=0; discarded_groups3<=0;
        end else if (advance) begin
            valid<={valid[3:0],in_valid}; out_valid<=valid[4];
            if (in_valid) begin
                sign0<=in_sum[314];
                magnitude<=in_sum[314] ? -in_sum : in_sum;
            end
            if (valid[0]) begin
                magnitude1<=magnitude;
                sign1<=sign0; zero1<=magnitude==0;
                group_index1<=group_index;
                selected_group1<=padded[16*group_index +: 16];
            end
            if (valid[1]) begin
                magnitude2<=magnitude1;
                sign2<=sign1; zero2<=zero1; normal2<=leading>=44;
                exponent2<=$signed({1'b0,leading})-10'sd170;
                shift2<=shift;
            end
            if (valid[2]) begin
                sign3<=sign2; zero3<=zero2; normal3<=normal2;
                exponent3<=exponent2;
                fraction3<=8'(magnitude2>>shift2);
                guard3<=discarded[314];
                discarded_groups3<=discarded_groups;
            end
            if (valid[3]) begin
                sign4<=sign3; zero4<=zero3; normal4<=normal3;
                exponent4<=exponent3; fraction4<=fraction3; guard4<=guard3;
                sticky4<=|discarded_groups3;
            end
            if (valid[4]) begin
                if (zero4) out_value<=0;
                else if (!normal4) out_value<={sign4,7'd0,rounded[7:0]};
                else if (final_exponent>127) out_value<={sign4,8'hff,7'd0};
                else out_value<={sign4,biased_exponent,rounded[8] ? 7'd0 : rounded[6:0]};
            end
        end
    end
endmodule
