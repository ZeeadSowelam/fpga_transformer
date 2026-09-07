`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 09/06/2026 11:13:03 PM
// Design Name: 
// Module Name: trit_decode
// Project Name: 
// Target Devices: 
// Tool Versions: 
// Description: 
// 
// Dependencies: 
// 
// Revision:
// Revision 0.01 - File Created
// Additional Comments:
// 
//////////////////////////////////////////////////////////////////////////////////


`timescale 1ns / 1ps
// sv_wrapper: skip
module trit_decode (
    input  logic         clk,
    input  logic         resetn,

    input  logic         in_valid,
    output logic         in_ready,
    input  logic [127:0] in_data,
    input  logic         in_last,
    input  logic         in_error,

    output logic         out_valid,
    input  logic         out_ready,
    output logic [159:0] out_data,
    output logic         out_last,
    output logic         out_error
);

    logic [159:0] decoded_data;
    logic         decoded_invalid;

    // One output register: 1-cycle latency, 1 beat/cycle throughput.
    assign in_ready = ~out_valid || out_ready;

    always_comb begin
        decoded_invalid = 1'b0;

        for (int i = 0; i < 16; i++) begin
            decoded_data[i*10 +: 10] = decode_byte(in_data[i*8 +: 8]);

            if (in_data[i*8 +: 8] >= 8'd243)
                decoded_invalid = 1'b1;
        end
    end

    always_ff @(posedge clk) begin
        if (!resetn) begin
            out_valid <= 1'b0;
            out_data  <= '0;
            out_last  <= 1'b0;
            out_error <= 1'b0;

        end else if (in_ready) begin
            out_valid <= in_valid;

            if (in_valid) begin
                out_data  <= decoded_data;
                out_last  <= in_last;
                out_error <= in_error || decoded_invalid;
            end
        end
    end


    // Flat 5-trit lookup.
    // Base-3 digit: 0 -> 00, 1 -> 01, 2 -> 10.
    function automatic logic [9:0] decode_byte(input logic [7:0] x);
        case (x)
            8'd0  : decode_byte = 10'b00_00_00_00_00;
            8'd1  : decode_byte = 10'b00_00_00_00_01;
            8'd2  : decode_byte = 10'b00_00_00_00_10;
            8'd3  : decode_byte = 10'b00_00_00_01_00;
            8'd4  : decode_byte = 10'b00_00_00_01_01;
            8'd5  : decode_byte = 10'b00_00_00_01_10;
            8'd6  : decode_byte = 10'b00_00_00_10_00;
            8'd7  : decode_byte = 10'b00_00_00_10_01;
            8'd8  : decode_byte = 10'b00_00_00_10_10;
            8'd9  : decode_byte = 10'b00_00_01_00_00;
            8'd10 : decode_byte = 10'b00_00_01_00_01;
            8'd11 : decode_byte = 10'b00_00_01_00_10;
            8'd12 : decode_byte = 10'b00_00_01_01_00;
            8'd13 : decode_byte = 10'b00_00_01_01_01;
            8'd14 : decode_byte = 10'b00_00_01_01_10;
            8'd15 : decode_byte = 10'b00_00_01_10_00;
            8'd16 : decode_byte = 10'b00_00_01_10_01;
            8'd17 : decode_byte = 10'b00_00_01_10_10;
            8'd18 : decode_byte = 10'b00_00_10_00_00;
            8'd19 : decode_byte = 10'b00_00_10_00_01;
            8'd20 : decode_byte = 10'b00_00_10_00_10;
            8'd21 : decode_byte = 10'b00_00_10_01_00;
            8'd22 : decode_byte = 10'b00_00_10_01_01;
            8'd23 : decode_byte = 10'b00_00_10_01_10;
            8'd24 : decode_byte = 10'b00_00_10_10_00;
            8'd25 : decode_byte = 10'b00_00_10_10_01;
            8'd26 : decode_byte = 10'b00_00_10_10_10;
            8'd27 : decode_byte = 10'b00_01_00_00_00;
            8'd28 : decode_byte = 10'b00_01_00_00_01;
            8'd29 : decode_byte = 10'b00_01_00_00_10;
            8'd30 : decode_byte = 10'b00_01_00_01_00;
            8'd31 : decode_byte = 10'b00_01_00_01_01;
            8'd32 : decode_byte = 10'b00_01_00_01_10;
            8'd33 : decode_byte = 10'b00_01_00_10_00;
            8'd34 : decode_byte = 10'b00_01_00_10_01;
            8'd35 : decode_byte = 10'b00_01_00_10_10;
            8'd36 : decode_byte = 10'b00_01_01_00_00;
            8'd37 : decode_byte = 10'b00_01_01_00_01;
            8'd38 : decode_byte = 10'b00_01_01_00_10;
            8'd39 : decode_byte = 10'b00_01_01_01_00;
            8'd40 : decode_byte = 10'b00_01_01_01_01;
            8'd41 : decode_byte = 10'b00_01_01_01_10;
            8'd42 : decode_byte = 10'b00_01_01_10_00;
            8'd43 : decode_byte = 10'b00_01_01_10_01;
            8'd44 : decode_byte = 10'b00_01_01_10_10;
            8'd45 : decode_byte = 10'b00_01_10_00_00;
            8'd46 : decode_byte = 10'b00_01_10_00_01;
            8'd47 : decode_byte = 10'b00_01_10_00_10;
            8'd48 : decode_byte = 10'b00_01_10_01_00;
            8'd49 : decode_byte = 10'b00_01_10_01_01;
            8'd50 : decode_byte = 10'b00_01_10_01_10;
            8'd51 : decode_byte = 10'b00_01_10_10_00;
            8'd52 : decode_byte = 10'b00_01_10_10_01;
            8'd53 : decode_byte = 10'b00_01_10_10_10;
            8'd54 : decode_byte = 10'b00_10_00_00_00;
            8'd55 : decode_byte = 10'b00_10_00_00_01;
            8'd56 : decode_byte = 10'b00_10_00_00_10;
            8'd57 : decode_byte = 10'b00_10_00_01_00;
            8'd58 : decode_byte = 10'b00_10_00_01_01;
            8'd59 : decode_byte = 10'b00_10_00_01_10;
            8'd60 : decode_byte = 10'b00_10_00_10_00;
            8'd61 : decode_byte = 10'b00_10_00_10_01;
            8'd62 : decode_byte = 10'b00_10_00_10_10;
            8'd63 : decode_byte = 10'b00_10_01_00_00;
            8'd64 : decode_byte = 10'b00_10_01_00_01;
            8'd65 : decode_byte = 10'b00_10_01_00_10;
            8'd66 : decode_byte = 10'b00_10_01_01_00;
            8'd67 : decode_byte = 10'b00_10_01_01_01;
            8'd68 : decode_byte = 10'b00_10_01_01_10;
            8'd69 : decode_byte = 10'b00_10_01_10_00;
            8'd70 : decode_byte = 10'b00_10_01_10_01;
            8'd71 : decode_byte = 10'b00_10_01_10_10;
            8'd72 : decode_byte = 10'b00_10_10_00_00;
            8'd73 : decode_byte = 10'b00_10_10_00_01;
            8'd74 : decode_byte = 10'b00_10_10_00_10;
            8'd75 : decode_byte = 10'b00_10_10_01_00;
            8'd76 : decode_byte = 10'b00_10_10_01_01;
            8'd77 : decode_byte = 10'b00_10_10_01_10;
            8'd78 : decode_byte = 10'b00_10_10_10_00;
            8'd79 : decode_byte = 10'b00_10_10_10_01;
            8'd80 : decode_byte = 10'b00_10_10_10_10;
            8'd81 : decode_byte = 10'b01_00_00_00_00;
            8'd82 : decode_byte = 10'b01_00_00_00_01;
            8'd83 : decode_byte = 10'b01_00_00_00_10;
            8'd84 : decode_byte = 10'b01_00_00_01_00;
            8'd85 : decode_byte = 10'b01_00_00_01_01;
            8'd86 : decode_byte = 10'b01_00_00_01_10;
            8'd87 : decode_byte = 10'b01_00_00_10_00;
            8'd88 : decode_byte = 10'b01_00_00_10_01;
            8'd89 : decode_byte = 10'b01_00_00_10_10;
            8'd90 : decode_byte = 10'b01_00_01_00_00;
            8'd91 : decode_byte = 10'b01_00_01_00_01;
            8'd92 : decode_byte = 10'b01_00_01_00_10;
            8'd93 : decode_byte = 10'b01_00_01_01_00;
            8'd94 : decode_byte = 10'b01_00_01_01_01;
            8'd95 : decode_byte = 10'b01_00_01_01_10;
            8'd96 : decode_byte = 10'b01_00_01_10_00;
            8'd97 : decode_byte = 10'b01_00_01_10_01;
            8'd98 : decode_byte = 10'b01_00_01_10_10;
            8'd99 : decode_byte = 10'b01_00_10_00_00;
            8'd100: decode_byte = 10'b01_00_10_00_01;
            8'd101: decode_byte = 10'b01_00_10_00_10;
            8'd102: decode_byte = 10'b01_00_10_01_00;
            8'd103: decode_byte = 10'b01_00_10_01_01;
            8'd104: decode_byte = 10'b01_00_10_01_10;
            8'd105: decode_byte = 10'b01_00_10_10_00;
            8'd106: decode_byte = 10'b01_00_10_10_01;
            8'd107: decode_byte = 10'b01_00_10_10_10;
            8'd108: decode_byte = 10'b01_01_00_00_00;
            8'd109: decode_byte = 10'b01_01_00_00_01;
            8'd110: decode_byte = 10'b01_01_00_00_10;
            8'd111: decode_byte = 10'b01_01_00_01_00;
            8'd112: decode_byte = 10'b01_01_00_01_01;
            8'd113: decode_byte = 10'b01_01_00_01_10;
            8'd114: decode_byte = 10'b01_01_00_10_00;
            8'd115: decode_byte = 10'b01_01_00_10_01;
            8'd116: decode_byte = 10'b01_01_00_10_10;
            8'd117: decode_byte = 10'b01_01_01_00_00;
            8'd118: decode_byte = 10'b01_01_01_00_01;
            8'd119: decode_byte = 10'b01_01_01_00_10;
            8'd120: decode_byte = 10'b01_01_01_01_00;
            8'd121: decode_byte = 10'b01_01_01_01_01;
            8'd122: decode_byte = 10'b01_01_01_01_10;
            8'd123: decode_byte = 10'b01_01_01_10_00;
            8'd124: decode_byte = 10'b01_01_01_10_01;
            8'd125: decode_byte = 10'b01_01_01_10_10;
            8'd126: decode_byte = 10'b01_01_10_00_00;
            8'd127: decode_byte = 10'b01_01_10_00_01;
            8'd128: decode_byte = 10'b01_01_10_00_10;
            8'd129: decode_byte = 10'b01_01_10_01_00;
            8'd130: decode_byte = 10'b01_01_10_01_01;
            8'd131: decode_byte = 10'b01_01_10_01_10;
            8'd132: decode_byte = 10'b01_01_10_10_00;
            8'd133: decode_byte = 10'b01_01_10_10_01;
            8'd134: decode_byte = 10'b01_01_10_10_10;
            8'd135: decode_byte = 10'b01_10_00_00_00;
            8'd136: decode_byte = 10'b01_10_00_00_01;
            8'd137: decode_byte = 10'b01_10_00_00_10;
            8'd138: decode_byte = 10'b01_10_00_01_00;
            8'd139: decode_byte = 10'b01_10_00_01_01;
            8'd140: decode_byte = 10'b01_10_00_01_10;
            8'd141: decode_byte = 10'b01_10_00_10_00;
            8'd142: decode_byte = 10'b01_10_00_10_01;
            8'd143: decode_byte = 10'b01_10_00_10_10;
            8'd144: decode_byte = 10'b01_10_01_00_00;
            8'd145: decode_byte = 10'b01_10_01_00_01;
            8'd146: decode_byte = 10'b01_10_01_00_10;
            8'd147: decode_byte = 10'b01_10_01_01_00;
            8'd148: decode_byte = 10'b01_10_01_01_01;
            8'd149: decode_byte = 10'b01_10_01_01_10;
            8'd150: decode_byte = 10'b01_10_01_10_00;
            8'd151: decode_byte = 10'b01_10_01_10_01;
            8'd152: decode_byte = 10'b01_10_01_10_10;
            8'd153: decode_byte = 10'b01_10_10_00_00;
            8'd154: decode_byte = 10'b01_10_10_00_01;
            8'd155: decode_byte = 10'b01_10_10_00_10;
            8'd156: decode_byte = 10'b01_10_10_01_00;
            8'd157: decode_byte = 10'b01_10_10_01_01;
            8'd158: decode_byte = 10'b01_10_10_01_10;
            8'd159: decode_byte = 10'b01_10_10_10_00;
            8'd160: decode_byte = 10'b01_10_10_10_01;
            8'd161: decode_byte = 10'b01_10_10_10_10;
            8'd162: decode_byte = 10'b10_00_00_00_00;
            8'd163: decode_byte = 10'b10_00_00_00_01;
            8'd164: decode_byte = 10'b10_00_00_00_10;
            8'd165: decode_byte = 10'b10_00_00_01_00;
            8'd166: decode_byte = 10'b10_00_00_01_01;
            8'd167: decode_byte = 10'b10_00_00_01_10;
            8'd168: decode_byte = 10'b10_00_00_10_00;
            8'd169: decode_byte = 10'b10_00_00_10_01;
            8'd170: decode_byte = 10'b10_00_00_10_10;
            8'd171: decode_byte = 10'b10_00_01_00_00;
            8'd172: decode_byte = 10'b10_00_01_00_01;
            8'd173: decode_byte = 10'b10_00_01_00_10;
            8'd174: decode_byte = 10'b10_00_01_01_00;
            8'd175: decode_byte = 10'b10_00_01_01_01;
            8'd176: decode_byte = 10'b10_00_01_01_10;
            8'd177: decode_byte = 10'b10_00_01_10_00;
            8'd178: decode_byte = 10'b10_00_01_10_01;
            8'd179: decode_byte = 10'b10_00_01_10_10;
            8'd180: decode_byte = 10'b10_00_10_00_00;
            8'd181: decode_byte = 10'b10_00_10_00_01;
            8'd182: decode_byte = 10'b10_00_10_00_10;
            8'd183: decode_byte = 10'b10_00_10_01_00;
            8'd184: decode_byte = 10'b10_00_10_01_01;
            8'd185: decode_byte = 10'b10_00_10_01_10;
            8'd186: decode_byte = 10'b10_00_10_10_00;
            8'd187: decode_byte = 10'b10_00_10_10_01;
            8'd188: decode_byte = 10'b10_00_10_10_10;
            8'd189: decode_byte = 10'b10_01_00_00_00;
            8'd190: decode_byte = 10'b10_01_00_00_01;
            8'd191: decode_byte = 10'b10_01_00_00_10;
            8'd192: decode_byte = 10'b10_01_00_01_00;
            8'd193: decode_byte = 10'b10_01_00_01_01;
            8'd194: decode_byte = 10'b10_01_00_01_10;
            8'd195: decode_byte = 10'b10_01_00_10_00;
            8'd196: decode_byte = 10'b10_01_00_10_01;
            8'd197: decode_byte = 10'b10_01_00_10_10;
            8'd198: decode_byte = 10'b10_01_01_00_00;
            8'd199: decode_byte = 10'b10_01_01_00_01;
            8'd200: decode_byte = 10'b10_01_01_00_10;
            8'd201: decode_byte = 10'b10_01_01_01_00;
            8'd202: decode_byte = 10'b10_01_01_01_01;
            8'd203: decode_byte = 10'b10_01_01_01_10;
            8'd204: decode_byte = 10'b10_01_01_10_00;
            8'd205: decode_byte = 10'b10_01_01_10_01;
            8'd206: decode_byte = 10'b10_01_01_10_10;
            8'd207: decode_byte = 10'b10_01_10_00_00;
            8'd208: decode_byte = 10'b10_01_10_00_01;
            8'd209: decode_byte = 10'b10_01_10_00_10;
            8'd210: decode_byte = 10'b10_01_10_01_00;
            8'd211: decode_byte = 10'b10_01_10_01_01;
            8'd212: decode_byte = 10'b10_01_10_01_10;
            8'd213: decode_byte = 10'b10_01_10_10_00;
            8'd214: decode_byte = 10'b10_01_10_10_01;
            8'd215: decode_byte = 10'b10_01_10_10_10;
            8'd216: decode_byte = 10'b10_10_00_00_00;
            8'd217: decode_byte = 10'b10_10_00_00_01;
            8'd218: decode_byte = 10'b10_10_00_00_10;
            8'd219: decode_byte = 10'b10_10_00_01_00;
            8'd220: decode_byte = 10'b10_10_00_01_01;
            8'd221: decode_byte = 10'b10_10_00_01_10;
            8'd222: decode_byte = 10'b10_10_00_10_00;
            8'd223: decode_byte = 10'b10_10_00_10_01;
            8'd224: decode_byte = 10'b10_10_00_10_10;
            8'd225: decode_byte = 10'b10_10_01_00_00;
            8'd226: decode_byte = 10'b10_10_01_00_01;
            8'd227: decode_byte = 10'b10_10_01_00_10;
            8'd228: decode_byte = 10'b10_10_01_01_00;
            8'd229: decode_byte = 10'b10_10_01_01_01;
            8'd230: decode_byte = 10'b10_10_01_01_10;
            8'd231: decode_byte = 10'b10_10_01_10_00;
            8'd232: decode_byte = 10'b10_10_01_10_01;
            8'd233: decode_byte = 10'b10_10_01_10_10;
            8'd234: decode_byte = 10'b10_10_10_00_00;
            8'd235: decode_byte = 10'b10_10_10_00_01;
            8'd236: decode_byte = 10'b10_10_10_00_10;
            8'd237: decode_byte = 10'b10_10_10_01_00;
            8'd238: decode_byte = 10'b10_10_10_01_01;
            8'd239: decode_byte = 10'b10_10_10_01_10;
            8'd240: decode_byte = 10'b10_10_10_10_00;
            8'd241: decode_byte = 10'b10_10_10_10_01;
            8'd242: decode_byte = 10'b10_10_10_10_10;

            default: decode_byte = 10'b0;
        endcase
    endfunction

endmodule
