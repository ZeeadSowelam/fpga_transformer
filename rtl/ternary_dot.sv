`timescale 1ns / 1ps
// Integer dot-product primitive. One beat contains LANES signed activations and
// LANES two-bit ternary codes (-1=0, 0=1, +1=2; 3 is an error).
// Lane zero is in the least significant bits, matching the packed DDR image.
// Packets end with in_last. The producer must keep data stable until accepted.
// An invalid code poisons the packet but is evaluated as zero; consumers must
// reject results with out_error. Reset discards any partial packet/result.
// Packet sums must fit ACC_W. The default safely covers the target's maximum
// 6912-term dot product for both int8 and int16 activation coefficients.
module ternary_dot #(
    parameter integer LANES = 16,
    parameter integer ACT_W = 8,
    parameter integer ACC_W = 32
) (
    input  logic clk,
    input  logic resetn,
    input  logic in_valid,
    output logic in_ready,
    input  logic [LANES*ACT_W-1:0] in_activations,
    input  logic [LANES*2-1:0] in_weights,
    input  logic in_last,
    output logic out_valid,
    input  logic out_ready,
    output logic signed [ACC_W-1:0] out_sum,
    output logic out_error
);
    // Sign extend before negating the most-negative signed coefficient.
    localparam integer SUM_W = ACT_W + 1 + $clog2(LANES);
    // Trade spare DSP arithmetic for LUT/routing capacity in wide projections.
    (* use_dsp="yes" *) logic signed [SUM_W-1:0] tree [1:2*LANES-1];
    logic [LANES-1:0] bad_code;
    logic signed [ACC_W-1:0] accumulator;
    logic packet_error;
    logic beat_valid, beat_last, beat_error, accumulate_ready;
    logic signed [SUM_W-1:0] beat_sum;
    localparam integer GROUPS = LANES >= 16 ? 4 : 1;
    logic signed [SUM_W-1:0] group_sum [0:GROUPS-1];
    (* use_dsp="yes" *) logic signed [SUM_W-1:0] upper_tree [1:2*GROUPS-1];
    logic group_valid, group_last, group_error, beat_ready;
    for (genvar group_index=0;group_index<GROUPS;group_index++) begin : group_leaves
        assign upper_tree[GROUPS+group_index]=group_sum[group_index];
    end
    for (genvar node=1;node<GROUPS;node++) begin : group_tree
        assign upper_tree[node]=upper_tree[2*node]+upper_tree[2*node+1];
    end

    initial begin
        if (LANES < 1 || (LANES & (LANES-1)) != 0)
            $fatal(1, "LANES must be a power of two");
        if (ACT_W != 8 && ACT_W != 16) $fatal(1, "ACT_W must be 8 or 16");
        if (ACC_W < SUM_W)
            $fatal(1, "ACC_W too small for one beat");
    end

    for (genvar lane = 0; lane < LANES; lane++) begin : products
        logic signed [SUM_W-1:0] activation;
        assign activation = {{(SUM_W-ACT_W){in_activations[lane*ACT_W+ACT_W-1]}},
                             in_activations[lane*ACT_W +: ACT_W]};
        always_comb begin
            bad_code[lane] = 1'b0;
            case (in_weights[lane*2 +: 2])
                2'd0: tree[LANES+lane] = -activation;
                2'd1: tree[LANES+lane] = '0;
                2'd2: tree[LANES+lane] = activation;
                default: begin
                    tree[LANES+lane] = '0;
                    bad_code[lane] = 1'b1;
                end
            endcase
        end
    end
    for (genvar node = 1; node < LANES; node++) begin : add_tree
        assign tree[node] = tree[2*node] + tree[2*node+1];
    end

    // Register subtrees separately from the final beat sum and accumulator.
    // Elastic stages preserve one accepted beat per cycle under backpressure.
    assign accumulate_ready = !out_valid || out_ready;
    assign beat_ready = !beat_valid || accumulate_ready;
    assign in_ready = resetn && (!group_valid || beat_ready);
    always_ff @(posedge clk) begin
        if (!resetn) begin
            accumulator <= '0;
            packet_error <= 1'b0;
            out_valid <= 1'b0;
            out_sum <= '0;
            out_error <= 1'b0;
            beat_valid <= 1'b0;
            beat_last <= 1'b0;
            beat_error <= 1'b0;
            beat_sum <= '0;
            group_valid <= 0; group_last <= 0; group_error <= 0;
            for(integer i=0;i<GROUPS;i++) group_sum[i]<='0;
        end else begin
            if (out_valid && out_ready)
                out_valid <= 1'b0;
            if (in_ready) begin
                group_valid <= in_valid;
                if (in_valid) begin
                    for(integer i=0;i<GROUPS;i++) group_sum[i]<=tree[GROUPS+i];
                    group_last <= in_last;
                    group_error <= |bad_code;
                end
            end
            if (beat_ready) begin
                beat_valid <= group_valid;
                if (group_valid) begin
                    beat_sum <= upper_tree[1];
                    beat_last <= group_last;
                    beat_error <= group_error;
                end
            end
            if (beat_valid && accumulate_ready) begin
                if (beat_last) begin
                    out_sum <= accumulator + beat_sum;
                    out_error <= packet_error || beat_error;
                    out_valid <= 1'b1;
                    accumulator <= '0;
                    packet_error <= 1'b0;
                end else begin
                    accumulator <= accumulator + beat_sum;
                    packet_error <= packet_error || beat_error;
                end
            end
        end
    end
endmodule
