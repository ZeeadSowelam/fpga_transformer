`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 09/06/2026 08:11:49 PM
// Design Name: 
// Module Name: axi_read_itf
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

import types_pkg::*;
module axi_read_itf (    
    // Request interface
    input logic                     req_valid,
    output logic                    req_ready,
    input logic [AXI_ADDR_W-5:0]    req_addr,
    input logic [7:0]               req_len,
    
    // Response interface
    output logic                    resp_valid,
    input logic                     resp_ready,
    output logic [AXI_DATA_W-1:0]   resp_data,
    output logic                    resp_last,
    output logic                    resp_error,
    
    // DFP AXI Read Address Channel
    //output logic [ID_W-1:0]       m_axi_arid,     // Read transaction ID; returned with RID on the response
    output logic [AXI_ADDR_W-1:0]   m_axi_araddr,   // Starting byte address of the read transaction
    output logic [7:0]              m_axi_arlen,    // Burst length minus 1; 0 = 1 beat, 255 = 256 beats
    output logic [2:0]              m_axi_arsize,   // Bytes per beat as log2(bytes); 4 = 16 bytes / 128 bits
    output logic [1:0]              m_axi_arburst,  // Burst type; 2'b01 = incrementing address (INCR)
    output logic                    m_axi_arvalid,  // High when the read-address request is valid
    input  logic                    m_axi_arready,  // High when AXI slave is ready to accept the read request,

    // DFP AXI Read Data Channel
    //input  logic [ID_W-1:0]       m_axi_rid,      // Transaction ID associated with the returned read data
    input  logic [AXI_DATA_W-1:0]   m_axi_rdata,    // Read data returned by the AXI slave
    input  logic [1:0]              m_axi_rresp,    // Read response status: OKAY, EXOKAY, SLVERR, or DECERR
    input  logic                    m_axi_rlast,    // High on the final data beat of the read burst
    input  logic                    m_axi_rvalid,   // High when RDATA/RRESP/RID are valid
    output logic                    m_axi_rready    // High when this module is ready to accept returned read data
);

    //assign m_axi_arid =     '0;
    assign m_axi_araddr =   {req_addr, 4'b0000};
    assign m_axi_arlen =    req_len;
    assign m_axi_arsize =   AXI_WEIGHT_ARSIZE;
    assign m_axi_arburst =  AXI_WEIGHT_ARBURST;
    assign m_axi_arvalid =  req_valid;
    assign req_ready =      m_axi_arready;
    
    assign resp_data =      m_axi_rdata;
    assign resp_error    =  m_axi_rresp[1]; // 00 OKAY, 01 EXOKAY, 10 SLVERR, 11 DECERR
    assign resp_last =      m_axi_rlast;
    assign resp_valid =     m_axi_rvalid;
    assign m_axi_rready =   resp_ready;
    
endmodule













