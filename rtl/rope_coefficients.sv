`timescale 1ns / 1ps
// Generate one BF16 sin/cos pair from a 12-bit sequence position and 6-bit
// half-head dimension. Static 64-word frequency ROM, FP32 angle multiplication,
// bounded range reduction and 40 Q40 CORDIC iterations; no per-position table.
module rope_coefficients (
    input logic clk, resetn,
    input logic in_valid,
    output logic in_ready,
    input logic [11:0] in_position,
    input logic [5:0] in_dimension,
    output logic out_valid,
    input logic out_ready,
    output logic [15:0] out_cos, out_sin
);
    import bitnet_rope_pkg::*;
    import bitnet_fp32_pkg::*;
    import bitnet_float_pkg::int32_to_fp32;
    import bitnet_float_pkg::fp32_to_bf16;
    typedef enum logic [3:0] {IDLE,FREQUENCY,MULTIPLY,ANGLE,REDUCE,QUADRANT,ROTATE,ROUND,HOLD} state_t;
    state_t state;
    logic [31:0] frequencies[0:63];
    logic signed [53:0] angles[0:39];
    initial begin
        $readmemh("rope_frequency.mem",frequencies);
        $readmemh("rope_atan.mem",angles);
    end
    logic [31:0] frequency,position_float,angle_float;
    fp32_partial_t product;
    logic signed [53:0] z;
    logic signed [43:0] x,y;
    logic [3:0] reduction_bit;
    logic [5:0] iteration;
    logic negate;
    wire signed [53:0] reduction=ROPE_TWO_PI<<reduction_bit;
    wire signed [43:0] dx=y>>>iteration,dy=x>>>iteration;
    function automatic logic [15:0] fixed_bf16(input logic signed [43:0] value);
        fp32_partial_t partial;
        logic [43:0] magnitude;
        begin
            magnitude=value[43] ? -value : value;
            partial='{special:1'b0,value:32'd0,sign:value[43],exponent:12'sd110,
                      significand:{8'd0,magnitude}};
            fixed_bf16=fp32_to_bf16(fp32_round(partial));
        end
    endfunction
    assign in_ready=resetn && state==IDLE;
    assign out_valid=resetn && state==HOLD;
    always_ff @(posedge clk) begin
        if (!resetn) begin
            state<=IDLE; out_cos<=0; out_sin<=0;
            z<=0; x<=0; y<=0; iteration<=0; reduction_bit<=0; negate<=0;
        end else case (state)
            IDLE: if (in_valid) begin
                frequency<=frequencies[in_dimension];
                position_float<=int32_to_fp32({20'd0,in_position});
                state<=FREQUENCY;
            end
            FREQUENCY: begin
                product<=fp32_mul_partial(position_float,frequency); state<=MULTIPLY;
            end
            MULTIPLY: begin angle_float<=fp32_round(product); state<=ANGLE; end
            ANGLE: begin
                if (angle_float==0) begin out_cos<=16'h3f80; out_sin<=0; state<=HOLD; end
                else begin
                    // min nonzero angle is >2**-19, so exponent >=108. A
                    // 24-bit significand loses at most two low bits in Q40.
                    if (angle_float[30:23]>=110)
                        z<=$signed({30'd0,1'b1,angle_float[22:0]})<<(angle_float[30:23]-8'd110);
                    else z<=$signed({30'd0,1'b1,angle_float[22:0]})>> (8'd110-angle_float[30:23]);
                    reduction_bit<=9; state<=REDUCE;
                end
            end
            REDUCE: begin
                if (z>=reduction) z<=z-reduction;
                if (reduction_bit==0) state<=QUADRANT;
                else reduction_bit<=reduction_bit-1;
            end
            QUADRANT: begin
                // Reduce [0,2*pi) into [-pi/2,pi/2], flipping both outputs
                // in the middle half of the circle.
                negate<=0;
                if (z>ROPE_PI+(ROPE_PI>>>1)) z<=z-ROPE_TWO_PI;
                else if (z>(ROPE_PI>>>1)) begin z<=z-ROPE_PI; negate<=1; end
                x<=ROPE_GAIN; y<=0; iteration<=0; state<=ROTATE;
            end
            ROTATE: begin
                if (z>=0) begin x<=x-dx; y<=y+dy; z<=z-angles[iteration]; end
                else begin x<=x+dx; y<=y-dy; z<=z+angles[iteration]; end
                if (iteration==39) state<=ROUND;
                else iteration<=iteration+1;
            end
            ROUND: begin
                out_cos<=fixed_bf16(negate ? -x : x);
                out_sin<=fixed_bf16(negate ? -y : y);
                state<=HOLD;
            end
            HOLD: if (out_ready) state<=IDLE;
            default: state<=IDLE;
        endcase
    end
endmodule
