`timescale 1ns / 1ps
// Eight BF16 products per accepted beat, exact signed accumulation at 2**-170.
// Weights must be zero or have BF16 exponent 97..130 (pinned table bound).
// Hidden operands may be any finite BF16. No FP32 rounding occurs in the dot.
module lm_head_dot (
    input logic clk, resetn,
    input logic cmd_valid,
    output logic cmd_ready,
    input logic [15:0] cmd_length,
    input logic ack,
    output logic busy, done,
    output logic [2:0] errors, // descriptor, last marker, operand/model range
    output logic [15:0] result,
    input logic [127:0] in_hidden, in_weight,
    input logic in_valid, in_last,
    output logic in_ready
);
    typedef enum logic [3:0] {IDLE,LOAD,DRAIN,TREE1,TREE2,FOLD,ROUND,WAIT_RESULT} state_t;
    state_t state;
    logic [8:0] beats, count;
    logic [2:0] valid;
    (* use_dsp="yes" *) logic [15:0] product [0:7];
    logic [8:0] shift [0:7];
    logic [7:0] sign0;
    logic signed [16:0] signed_narrow [0:7];
    logic [8:0] shift1 [0:7];
    logic signed [314:0] signed_product [0:7];
    // Each beat contributes its 315-bit two's-complement residue. Accumulate
    // ten independent unsigned base-2**32 columns; defer carry propagation.
    // 320 beats/lane need 41 bits; the eight-lane sum needs 44 bits.
    (* use_dsp="yes" *) logic [40:0] accum [0:7][0:9];
    (* use_dsp="yes" *) logic [41:0] pairs [0:3][0:9];
    (* use_dsp="yes" *) logic [42:0] halves [0:1][0:9];
    (* use_dsp="yes" *) logic [43:0] columns [0:9];
    logic [319:0] assembled;
    wire signed [314:0] total=assembled[314:0];
    logic [3:0] column_index;
    logic [11:0] carry;
    wire [43:0] folded=columns[column_index]+{32'd0,carry};
    logic round_ready, round_valid;
    logic [15:0] round_value;
    wire fire=in_valid && in_ready;
    assign cmd_ready=resetn && !busy;
    assign in_ready=resetn && state==LOAD;
    lm_head_round rounder (
        .clk(clk),.resetn(resetn),.in_valid(state==ROUND),.in_ready(round_ready),
        .in_sum(total),.out_valid(round_valid),.out_ready(1'b1),.out_value(round_value)
    );
    always_ff @(posedge clk) begin
        if (!resetn) begin
            state<=IDLE; busy<=0; done<=0; errors<=0; result<=0;
            beats<=0; count<=0; valid<=0; sign0<=0; assembled<=0; column_index<=0; carry<=0;
            for (integer i=0;i<8;i=i+1) begin
                product[i]<=0; shift[i]<=0; signed_narrow[i]<=0; shift1[i]<=0;
                signed_product[i]<=0;
                for(integer j=0;j<10;j++) accum[i][j]<=0;
            end
            for (integer i=0;i<4;i=i+1) for(integer j=0;j<10;j++) pairs[i][j]<=0;
            for (integer i=0;i<2;i=i+1) for(integer j=0;j<10;j++) halves[i][j]<=0;
            for(integer j=0;j<10;j++) columns[j]<=0;
        end else if (cmd_valid && cmd_ready) begin
            done<=0; errors<=0; result<=0; count<=0; valid<=0;
            beats<=9'(cmd_length>>3);
            for (integer i=0;i<8;i=i+1) for(integer j=0;j<10;j++) accum[i][j]<=0;
            if (cmd_length==0 || cmd_length>2560 || cmd_length[2:0]!=0) begin
                done<=1; errors<=1; result<=16'h7fc0;
            end else begin busy<=1; state<=LOAD; end
        end else if (busy) begin
            valid<={valid[1:0],fire};
            if (fire) begin
                count<=count+1;
                if (in_last!=(count==beats-1)) errors[1]<=1;
                if (count==beats-1) state<=DRAIN;
            end
            for (integer i=0;i<8;i=i+1) begin : lane
                logic [15:0] a,b;
                logic [7:0] ae,be,am,bm;
                logic bad;
                logic [319:0] residue;
                residue={5'd0,signed_product[i]};
                a=in_hidden[i*16 +:16]; b=in_weight[i*16 +:16];
                ae=a[14:7]; be=b[14:7];
                am={ae!=0,a[6:0]}; bm={be!=0,b[6:0]};
                bad=ae==255 || (b[14:0]!=0 && (be<97 || be>130));
                if (fire) begin
                    sign0[i]<=a[15]^b[15];
                    if (bad) errors[2]<=1;
                    product[i]<=bad ? 16'd0 : 16'(am)*16'(bm);
                    // Zero products use a harmless shift, avoiding unsigned
                    // underflow from zero-weight exponent encodings.
                    shift[i]<=bad || am==0 || bm==0 ? 9'd0 :
                              (ae==0 ? 9'd1 : {1'b0,ae})+{1'b0,be}-9'd98;
                end
                if (valid[0]) begin
                    // Negate at 17 bits, then sign-extend before shifting.
                    // This equals wide negation modulo 2**315 and preserves
                    // the three-stage valid pipeline, including bubbles.
                    signed_narrow[i]<=sign0[i] ? -$signed({1'b0,product[i]}) : $signed({1'b0,product[i]});
                    shift1[i]<=shift[i];
                end
                if (valid[1]) signed_product[i]<={{298{signed_narrow[i][16]}},signed_narrow[i]} << shift1[i];
                if (valid[2]) for(integer j=0;j<10;j++)
                    accum[i][j]<=accum[i][j]+{9'd0,residue[j*32 +:32]};
            end
            case (state)
                DRAIN: if (valid==0) begin
                    for (integer i=0;i<4;i=i+1) for(integer j=0;j<10;j++)
                        pairs[i][j]<={1'b0,accum[2*i][j]}+{1'b0,accum[2*i+1][j]};
                    state<=TREE1;
                end
                TREE1: begin
                    for(integer i=0;i<2;i++) for(integer j=0;j<10;j++)
                        halves[i][j]<={1'b0,pairs[2*i][j]}+{1'b0,pairs[2*i+1][j]};
                    state<=TREE2;
                end
                TREE2: begin
                    for(integer j=0;j<10;j++) columns[j]<={1'b0,halves[0][j]}+{1'b0,halves[1][j]};
                    column_index<=0; carry<=0; state<=FOLD;
                end
                FOLD: begin
                    assembled[column_index*32 +:32]<=folded[31:0];
                    carry<=folded[43:32];
                    if(column_index==9) state<=ROUND;
                    else column_index<=column_index+1;
                end
                ROUND: if (round_ready) state<=WAIT_RESULT;
                WAIT_RESULT: if (round_valid) begin
                    result<=errors!=0 ? 16'h7fc0 : round_value;
                    busy<=0; done<=1; state<=IDLE;
                end
                default: ;
            endcase
        end else if (ack) done<=0;
    end
endmodule
