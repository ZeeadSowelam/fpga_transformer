`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 09/06/2026 09:47:34 PM
// Design Name: 
// Module Name: model_fetch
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

import types_pkg::*;

module model_fetch (
    input  logic                        clk,
    input  logic                        resetn,

    // Blocking matrix request
    input  logic                        req_valid,
    output logic                        req_ready,
    input  logic [$clog2(N_LAYERS)-1:0] req_layer,
    input  matrix_t                     req_matrix,

    // AXI read master 0: byte addresses, 128-bit data
    output logic                        m00_axi_arvalid,
    input  logic                        m00_axi_arready,
    output logic [AXI_ADDR_W-1:0]       m00_axi_araddr,
    output logic [7:0]                  m00_axi_arlen,
    output logic [2:0]                  m00_axi_arsize,
    output logic [1:0]                  m00_axi_arburst,

    input  logic                        m00_axi_rvalid,
    output logic                        m00_axi_rready,
    input  logic [AXI_DATA_W-1:0]       m00_axi_rdata,
    input  logic                        m00_axi_rlast,
    input  logic [1:0]                  m00_axi_rresp,

    // AXI read master 1: byte addresses, 128-bit data
    output logic                        m01_axi_arvalid,
    input  logic                        m01_axi_arready,
    output logic [AXI_ADDR_W-1:0]       m01_axi_araddr,
    output logic [7:0]                  m01_axi_arlen,
    output logic [2:0]                  m01_axi_arsize,
    output logic [1:0]                  m01_axi_arburst,

    input  logic                        m01_axi_rvalid,
    output logic                        m01_axi_rready,
    input  logic [AXI_DATA_W-1:0]       m01_axi_rdata,
    input  logic                        m01_axi_rlast,
    input  logic [1:0]                  m01_axi_rresp,

    // AXI read master 2: byte addresses, 128-bit data
    output logic                        m02_axi_arvalid,
    input  logic                        m02_axi_arready,
    output logic [AXI_ADDR_W-1:0]       m02_axi_araddr,
    output logic [7:0]                  m02_axi_arlen,
    output logic [2:0]                  m02_axi_arsize,
    output logic [1:0]                  m02_axi_arburst,

    input  logic                        m02_axi_rvalid,
    output logic                        m02_axi_rready,
    input  logic [AXI_DATA_W-1:0]       m02_axi_rdata,
    input  logic                        m02_axi_rlast,
    input  logic [1:0]                  m02_axi_rresp,

    // AXI read master 3: byte addresses, 128-bit data
    output logic                        m03_axi_arvalid,
    input  logic                        m03_axi_arready,
    output logic [AXI_ADDR_W-1:0]       m03_axi_araddr,
    output logic [7:0]                  m03_axi_arlen,
    output logic [2:0]                  m03_axi_arsize,
    output logic [1:0]                  m03_axi_arburst,

    input  logic                        m03_axi_rvalid,
    output logic                        m03_axi_rready,
    input  logic [AXI_DATA_W-1:0]       m03_axi_rdata,
    input  logic                        m03_axi_rlast,
    input  logic [1:0]                  m03_axi_rresp,

    // Decoded weight streams: 80 trits = 160 bits / channel
    output logic                        weight0_valid,
    input  logic                        weight0_ready,
    output logic [159:0]                weight0_data,
    output logic                        weight0_error,

    output logic                        weight1_valid,
    input  logic                        weight1_ready,
    output logic [159:0]                weight1_data,
    output logic                        weight1_error,

    output logic                        weight2_valid,
    input  logic                        weight2_ready,
    output logic [159:0]                weight2_data,
    output logic                        weight2_error,

    output logic                        weight3_valid,
    input  logic                        weight3_ready,
    output logic [159:0]                weight3_data,
    output logic                        weight3_error
);

    localparam int MAX_BURSTS  = FFN_MATRIX_BYTES / AXI_BURST_BYTES;
    localparam int BURST_CNT_W = $clog2(MAX_BURSTS + 1);

    logic busy;

    logic [AXI_ADDR_W-1:0] next_addr0, next_addr1, next_addr2, next_addr3;
    logic [BURST_CNT_W-1:0] issue_left0, issue_left1, issue_left2, issue_left3;
    logic [BURST_CNT_W-1:0] recv_left0, recv_left1, recv_left2, recv_left3;

    logic weight0_last, weight1_last, weight2_last, weight3_last;


    assign req_ready = ~busy;

    assign m00_axi_arvalid = busy && (issue_left0 != 0);
    assign m01_axi_arvalid = busy && (issue_left1 != 0);
    assign m02_axi_arvalid = busy && (issue_left2 != 0);
    assign m03_axi_arvalid = busy && (issue_left3 != 0);

    assign m00_axi_araddr = next_addr0;
    assign m01_axi_araddr = next_addr1;
    assign m02_axi_araddr = next_addr2;
    assign m03_axi_araddr = next_addr3;

    assign m00_axi_arlen = AXI_WEIGHT_ARLEN;
    assign m00_axi_arsize = AXI_WEIGHT_ARSIZE;
    assign m00_axi_arburst = AXI_WEIGHT_ARBURST;
    assign m01_axi_arlen = AXI_WEIGHT_ARLEN;
    assign m01_axi_arsize = AXI_WEIGHT_ARSIZE;
    assign m01_axi_arburst = AXI_WEIGHT_ARBURST;
    assign m02_axi_arlen = AXI_WEIGHT_ARLEN;
    assign m02_axi_arsize = AXI_WEIGHT_ARSIZE;
    assign m02_axi_arburst = AXI_WEIGHT_ARBURST;
    assign m03_axi_arlen = AXI_WEIGHT_ARLEN;
    assign m03_axi_arsize = AXI_WEIGHT_ARSIZE;
    assign m03_axi_arburst = AXI_WEIGHT_ARBURST;


    trit_decode decode0 (
        .clk       (clk),
        .resetn    (resetn),
        .in_valid  (m00_axi_rvalid),
        .in_ready  (m00_axi_rready),
        .in_data   (m00_axi_rdata),
        .in_last   (m00_axi_rlast),
        .in_error  (m00_axi_rresp[1]),
        .out_valid (weight0_valid),
        .out_ready (weight0_ready),
        .out_data  (weight0_data),
        .out_last  (weight0_last),
        .out_error (weight0_error)
    );

    trit_decode decode1 (
        .clk       (clk),
        .resetn    (resetn),
        .in_valid  (m01_axi_rvalid),
        .in_ready  (m01_axi_rready),
        .in_data   (m01_axi_rdata),
        .in_last   (m01_axi_rlast),
        .in_error  (m01_axi_rresp[1]),
        .out_valid (weight1_valid),
        .out_ready (weight1_ready),
        .out_data  (weight1_data),
        .out_last  (weight1_last),
        .out_error (weight1_error)
    );

    trit_decode decode2 (
        .clk       (clk),
        .resetn    (resetn),
        .in_valid  (m02_axi_rvalid),
        .in_ready  (m02_axi_rready),
        .in_data   (m02_axi_rdata),
        .in_last   (m02_axi_rlast),
        .in_error  (m02_axi_rresp[1]),
        .out_valid (weight2_valid),
        .out_ready (weight2_ready),
        .out_data  (weight2_data),
        .out_last  (weight2_last),
        .out_error (weight2_error)
    );

    trit_decode decode3 (
        .clk       (clk),
        .resetn    (resetn),
        .in_valid  (m03_axi_rvalid),
        .in_ready  (m03_axi_rready),
        .in_data   (m03_axi_rdata),
        .in_last   (m03_axi_rlast),
        .in_error  (m03_axi_rresp[1]),
        .out_valid (weight3_valid),
        .out_ready (weight3_ready),
        .out_data  (weight3_data),
        .out_last  (weight3_last),
        .out_error (weight3_error)
    );


    always_ff @(posedge clk) begin
        if (!resetn) begin
            busy <= 1'b0;

            next_addr0 <= '0;
            next_addr1 <= '0;
            next_addr2 <= '0;
            next_addr3 <= '0;

            issue_left0 <= '0;
            issue_left1 <= '0;
            issue_left2 <= '0;
            issue_left3 <= '0;

            recv_left0 <= '0;
            recv_left1 <= '0;
            recv_left2 <= '0;
            recv_left3 <= '0;

        end else begin

            // Start new matrix fetch
            if (req_valid && req_ready) begin
                busy <= 1'b1;

                next_addr0 <= weight_port_base(0) + (req_layer * LAYER_STRIDE_BYTES) + matrix_offset(req_matrix);
                next_addr1 <= weight_port_base(1) + (req_layer * LAYER_STRIDE_BYTES) + matrix_offset(req_matrix);
                next_addr2 <= weight_port_base(2) + (req_layer * LAYER_STRIDE_BYTES) + matrix_offset(req_matrix);
                next_addr3 <= weight_port_base(3) + (req_layer * LAYER_STRIDE_BYTES) + matrix_offset(req_matrix);

                issue_left0 <= matrix_size(req_matrix) / AXI_BURST_BYTES;
                issue_left1 <= matrix_size(req_matrix) / AXI_BURST_BYTES;
                issue_left2 <= matrix_size(req_matrix) / AXI_BURST_BYTES;
                issue_left3 <= matrix_size(req_matrix) / AXI_BURST_BYTES;

                recv_left0 <= matrix_size(req_matrix) / AXI_BURST_BYTES;
                recv_left1 <= matrix_size(req_matrix) / AXI_BURST_BYTES;
                recv_left2 <= matrix_size(req_matrix) / AXI_BURST_BYTES;
                recv_left3 <= matrix_size(req_matrix) / AXI_BURST_BYTES;
            end

            if (busy) begin

                // Issue next 256-byte burst whenever AXI can accept it
                if (m00_axi_arvalid && m00_axi_arready) begin
                    next_addr0  <= next_addr0 + AXI_BURST_BYTES;
                    issue_left0 <= issue_left0 - 1'b1;
                end

                if (m01_axi_arvalid && m01_axi_arready) begin
                    next_addr1  <= next_addr1 + AXI_BURST_BYTES;
                    issue_left1 <= issue_left1 - 1'b1;
                end

                if (m02_axi_arvalid && m02_axi_arready) begin
                    next_addr2  <= next_addr2 + AXI_BURST_BYTES;
                    issue_left2 <= issue_left2 - 1'b1;
                end

                if (m03_axi_arvalid && m03_axi_arready) begin
                    next_addr3  <= next_addr3 + AXI_BURST_BYTES;
                    issue_left3 <= issue_left3 - 1'b1;
                end

                // Count completion after decoded final beat is consumed
                if (weight0_valid && weight0_ready && weight0_last)
                    recv_left0 <= recv_left0 - 1'b1;

                if (weight1_valid && weight1_ready && weight1_last)
                    recv_left1 <= recv_left1 - 1'b1;

                if (weight2_valid && weight2_ready && weight2_last)
                    recv_left2 <= recv_left2 - 1'b1;

                if (weight3_valid && weight3_ready && weight3_last)
                    recv_left3 <= recv_left3 - 1'b1;

                if ((recv_left0 == 0) &&
                    (recv_left1 == 0) &&
                    (recv_left2 == 0) &&
                    (recv_left3 == 0))
                    busy <= 1'b0;
            end
        end
    end

endmodule
