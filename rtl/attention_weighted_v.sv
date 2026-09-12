`timescale 1ns / 1ps
// One BF16 probability per cached V head, 128 BF16 dimensions per head.
// Products and serial per-dimension sums are FP32; results round to BF16.
module attention_weighted_v (
    input logic clk,resetn,
    input logic cmd_valid,
    output logic cmd_ready,
    input logic [12:0] cmd_tokens,
    input logic ack,
    output logic busy,done,
    output logic [2:0] errors,
    input logic [15:0] p_data,
    input logic p_valid,p_last,
    output logic p_ready,
    input logic [127:0] v_data,
    input logic v_valid,v_last,
    output logic v_ready,
    output logic [127:0] out_data,
    output logic out_valid,out_last,
    input logic out_ready
);
    import bitnet_fp32_pkg::*;
    import bitnet_float_pkg::fp32_to_bf16;
    typedef enum logic [3:0] {IDLE,PROBABILITY,LOAD_V,ISSUE,DRAIN,READ_OUT,PACK,EMIT} state_t;
    state_t state;
    logic [12:0] tokens,token;
    logic [15:0] probability;
    logic [127:0] word;
    logic [3:0] beat;
    logic [2:0] lane;
    logic [6:0] output_element;
    wire [6:0] element={beat,lane};
    wire issue=state==ISSUE;
    logic [2:0] valid;
    logic [6:0] address0,address1,address2;
    logic first;
    (* ram_style="block" *) logic [31:0] accumulators[0:127];
    logic [31:0] accumulator_read,previous,product;
    fp32_partial_t product_partial,sum_partial;
    wire [31:0] rounded_product=fp32_round(product_partial);
    wire [31:0] rounded_sum=fp32_round(sum_partial);
    wire [15:0] rounded_output=fp32_to_bf16(accumulator_read);
    assign cmd_ready=resetn && state==IDLE;
    assign p_ready=resetn && state==PROBABILITY;
    assign v_ready=resetn && state==LOAD_V;
    assign out_valid=resetn && state==EMIT;
    assign out_last=output_element==127;
    always_ff @(posedge clk) begin
        accumulator_read<=accumulators[state==READ_OUT ? output_element : element];
        if (resetn && valid[2]) accumulators[address2]<=rounded_sum;
    end
    always_ff @(posedge clk) begin
        if (!resetn) begin
            state<=IDLE; busy<=0; done<=0; errors<=0; tokens<=0; token<=0;
            probability<=0; word<=0; beat<=0; lane<=0; output_element<=0;
            valid<=0; address0<=0; address1<=0; address2<=0; first<=0;
            previous<=0; product<=0; out_data<=0;
        end else begin
            if (ack) done<=0;
            valid<={valid[1:0],issue};
            if (issue) begin
                product_partial<=fp32_mul_partial({probability,16'd0},{word[lane*16+:16],16'd0});
                address0<=element; first<=token==0;
            end
            if (valid[0]) begin
                product<=rounded_product;
                previous<=first ? 32'd0 : accumulator_read;
                address1<=address0;
                if (rounded_product[30:23]==255) errors[2]<=1;
            end
            if (valid[1]) begin sum_partial<=fp32_add_partial(previous,product); address2<=address1; end
            if (valid[2] && rounded_sum[30:23]==255) errors[2]<=1;
            case(state)
                IDLE: if (cmd_valid) begin
                    done<=0; errors<=0; token<=0; beat<=0; lane<=0; output_element<=0;
                    if (cmd_tokens==0 || cmd_tokens>4096) begin done<=1; errors<=1; end
                    else begin tokens<=cmd_tokens; busy<=1; state<=PROBABILITY; end
                end
                PROBABILITY: if (p_valid) begin
                    probability<=p_data;
                    if (p_last!=(token==tokens-1)) errors[1]<=1;
                    if (p_data[14:7]==255) errors[2]<=1;
                    state<=LOAD_V;
                end
                LOAD_V: if (v_valid) begin
                    word<=v_data; lane<=0;
                    if (v_last!=(token==tokens-1 && beat==15)) errors[1]<=1;
                    state<=ISSUE;
                end
                ISSUE: begin
                    lane<=lane+1;
                    if (lane==7) begin
                        if (beat==15) state<=DRAIN;
                        else begin beat<=beat+1; state<=LOAD_V; end
                    end
                end
                DRAIN: if (valid==0) begin
                    if (token==tokens-1) begin output_element<=0; state<=READ_OUT; end
                    else begin token<=token+1; beat<=0; state<=PROBABILITY; end
                end
                READ_OUT: state<=PACK;
                PACK: begin
                    out_data[output_element[2:0]*16+:16]<=rounded_output;
                    if (rounded_output[14:7]==255) errors[2]<=1;
                    if (output_element[2:0]==7) state<=EMIT;
                    else begin output_element<=output_element+1; state<=READ_OUT; end
                end
                EMIT: if (out_ready) begin
                    if (output_element==127) begin busy<=0; done<=1; state<=IDLE; end
                    else begin output_element<=output_element+1; state<=READ_OUT; end
                end
                default: state<=IDLE;
            endcase
        end
    end
endmodule
