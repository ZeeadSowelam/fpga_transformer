`timescale 1ns / 1ps
// Registered boundary retains and times command, AXI and completion paths.
module matvec_parallel_dma_timing (
    input logic clk, resetn,
    input logic cmd_valid,
    output logic cmd_ready,
    input logic [39:0] cmd_activation_addr, cmd_weight_addr, cmd_result_addr,
    input logic [15:0] cmd_cols, cmd_rows,
    input logic cmd_int16,
    input logic cmd_bf16_output,
    input logic cmd_bf16_input,
    input logic signed [8:0] cmd_shift,
    input logic [15:0] cmd_weight_scale,
    input logic cmd_scale_from_ddr,
    input logic [39:0] cmd_scale_addr,
    input logic ack,
    output logic busy, done,
    output logic [8:0] errors, // invalid command, AXI read/write, core[3:0], scaling, quantization
    output logic [31:0] cycles, read_beats, write_beats, read_wait, compute_stalls,
    output logic [39:0] m_axi_araddr [2],
    output logic [7:0] m_axi_arlen [2],
    output logic [2:0] m_axi_arsize [2],
    output logic [1:0] m_axi_arburst [2],
    output logic [5:0] m_axi_arid [2],
    output logic [3:0] m_axi_arcache [2],
    output logic [2:0] m_axi_arprot [2],
    output logic m_axi_arlock [2],
    output logic [3:0] m_axi_arqos [2],
    output logic m_axi_arvalid [2],
    input logic m_axi_arready [2],
    input logic [127:0] m_axi_rdata [2],
    input logic [1:0] m_axi_rresp [2],
    input logic [5:0] m_axi_rid [2],
    input logic m_axi_rlast [2], m_axi_rvalid [2],
    output logic m_axi_rready [2],
    output logic [39:0] m_axi_awaddr [2],
    output logic [7:0] m_axi_awlen [2],
    output logic [2:0] m_axi_awsize [2],
    output logic [1:0] m_axi_awburst [2],
    output logic [5:0] m_axi_awid [2],
    output logic [3:0] m_axi_awcache [2],
    output logic [2:0] m_axi_awprot [2],
    output logic m_axi_awlock [2],
    output logic [3:0] m_axi_awqos [2],
    output logic m_axi_awvalid [2],
    input logic m_axi_awready [2],
    output logic [127:0] m_axi_wdata [2],
    output logic [15:0] m_axi_wstrb [2],
    output logic m_axi_wlast [2], m_axi_wvalid [2],
    input logic m_axi_wready [2],
    input logic [1:0] m_axi_bresp [2],
    input logic [5:0] m_axi_bid [2],
    input logic m_axi_bvalid [2],
    output logic m_axi_bready [2]
);
    logic resetn_q;
    logic cmd_valid_q;
    logic cmd_ready_d;
    logic [39:0] cmd_activation_addr_q;
    logic [39:0] cmd_weight_addr_q;
    logic [39:0] cmd_result_addr_q;
    logic [15:0] cmd_cols_q;
    logic [15:0] cmd_rows_q;
    logic cmd_int16_q;
    logic cmd_bf16_output_q;
    logic cmd_bf16_input_q;
    logic signed [8:0] cmd_shift_q;
    logic [15:0] cmd_weight_scale_q;
    logic cmd_scale_from_ddr_q;
    logic [39:0] cmd_scale_addr_q;
    logic ack_q;
    logic busy_d;
    logic done_d;
    logic [8:0] errors_d;
    logic [31:0] cycles_d;
    logic [31:0] read_beats_d;
    logic [31:0] write_beats_d;
    logic [31:0] read_wait_d;
    logic [31:0] compute_stalls_d;
    logic [39:0] m_axi_araddr_d [2];
    logic [7:0] m_axi_arlen_d [2];
    logic [2:0] m_axi_arsize_d [2];
    logic [1:0] m_axi_arburst_d [2];
    logic [5:0] m_axi_arid_d [2];
    logic [3:0] m_axi_arcache_d [2];
    logic [2:0] m_axi_arprot_d [2];
    logic m_axi_arlock_d [2];
    logic [3:0] m_axi_arqos_d [2];
    logic m_axi_arvalid_d [2];
    logic m_axi_arready_q [2];
    logic [127:0] m_axi_rdata_q [2];
    logic [1:0] m_axi_rresp_q [2];
    logic [5:0] m_axi_rid_q [2];
    logic m_axi_rlast_q [2];
    logic m_axi_rvalid_q [2];
    logic m_axi_rready_d [2];
    logic [39:0] m_axi_awaddr_d [2];
    logic [7:0] m_axi_awlen_d [2];
    logic [2:0] m_axi_awsize_d [2];
    logic [1:0] m_axi_awburst_d [2];
    logic [5:0] m_axi_awid_d [2];
    logic [3:0] m_axi_awcache_d [2];
    logic [2:0] m_axi_awprot_d [2];
    logic m_axi_awlock_d [2];
    logic [3:0] m_axi_awqos_d [2];
    logic m_axi_awvalid_d [2];
    logic m_axi_awready_q [2];
    logic [127:0] m_axi_wdata_d [2];
    logic [15:0] m_axi_wstrb_d [2];
    logic m_axi_wlast_d [2];
    logic m_axi_wvalid_d [2];
    logic m_axi_wready_q [2];
    logic [1:0] m_axi_bresp_q [2];
    logic [5:0] m_axi_bid_q [2];
    logic m_axi_bvalid_q [2];
    logic m_axi_bready_d [2];
    always_ff @(posedge clk) begin
        resetn_q<=resetn;
        cmd_valid_q<=cmd_valid;
        cmd_ready<=cmd_ready_d;
        cmd_activation_addr_q<=cmd_activation_addr;
        cmd_weight_addr_q<=cmd_weight_addr;
        cmd_result_addr_q<=cmd_result_addr;
        cmd_cols_q<=cmd_cols;
        cmd_rows_q<=cmd_rows;
        cmd_int16_q<=cmd_int16;
        cmd_bf16_output_q<=cmd_bf16_output;
        cmd_bf16_input_q<=cmd_bf16_input;
        cmd_shift_q<=cmd_shift;
        cmd_weight_scale_q<=cmd_weight_scale;
        cmd_scale_from_ddr_q<=cmd_scale_from_ddr;
        cmd_scale_addr_q<=cmd_scale_addr;
        ack_q<=ack;
        busy<=busy_d;
        done<=done_d;
        errors<=errors_d;
        cycles<=cycles_d;
        read_beats<=read_beats_d;
        write_beats<=write_beats_d;
        read_wait<=read_wait_d;
        compute_stalls<=compute_stalls_d;
        m_axi_araddr<=m_axi_araddr_d;
        m_axi_arlen<=m_axi_arlen_d;
        m_axi_arsize<=m_axi_arsize_d;
        m_axi_arburst<=m_axi_arburst_d;
        m_axi_arid<=m_axi_arid_d;
        m_axi_arcache<=m_axi_arcache_d;
        m_axi_arprot<=m_axi_arprot_d;
        m_axi_arlock<=m_axi_arlock_d;
        m_axi_arqos<=m_axi_arqos_d;
        m_axi_arvalid<=m_axi_arvalid_d;
        m_axi_arready_q<=m_axi_arready;
        m_axi_rdata_q<=m_axi_rdata;
        m_axi_rresp_q<=m_axi_rresp;
        m_axi_rid_q<=m_axi_rid;
        m_axi_rlast_q<=m_axi_rlast;
        m_axi_rvalid_q<=m_axi_rvalid;
        m_axi_rready<=m_axi_rready_d;
        m_axi_awaddr<=m_axi_awaddr_d;
        m_axi_awlen<=m_axi_awlen_d;
        m_axi_awsize<=m_axi_awsize_d;
        m_axi_awburst<=m_axi_awburst_d;
        m_axi_awid<=m_axi_awid_d;
        m_axi_awcache<=m_axi_awcache_d;
        m_axi_awprot<=m_axi_awprot_d;
        m_axi_awlock<=m_axi_awlock_d;
        m_axi_awqos<=m_axi_awqos_d;
        m_axi_awvalid<=m_axi_awvalid_d;
        m_axi_awready_q<=m_axi_awready;
        m_axi_wdata<=m_axi_wdata_d;
        m_axi_wstrb<=m_axi_wstrb_d;
        m_axi_wlast<=m_axi_wlast_d;
        m_axi_wvalid<=m_axi_wvalid_d;
        m_axi_wready_q<=m_axi_wready;
        m_axi_bresp_q<=m_axi_bresp;
        m_axi_bid_q<=m_axi_bid;
        m_axi_bvalid_q<=m_axi_bvalid;
        m_axi_bready<=m_axi_bready_d;
    end
    matvec_parallel_dma #(.RADIX3(1)) dut (
        .clk(clk),
        .resetn(resetn_q),
        .cmd_valid(cmd_valid_q),
        .cmd_ready(cmd_ready_d),
        .cmd_activation_addr(cmd_activation_addr_q),
        .cmd_weight_addr(cmd_weight_addr_q),
        .cmd_result_addr(cmd_result_addr_q),
        .cmd_cols(cmd_cols_q),
        .cmd_rows(cmd_rows_q),
        .cmd_int16(cmd_int16_q),
        .cmd_bf16_output(cmd_bf16_output_q),
        .cmd_bf16_input(cmd_bf16_input_q),
        .cmd_shift(cmd_shift_q),
        .cmd_weight_scale(cmd_weight_scale_q),
        .cmd_scale_from_ddr(cmd_scale_from_ddr_q),
        .cmd_scale_addr(cmd_scale_addr_q),
        .ack(ack_q),
        .busy(busy_d),
        .done(done_d),
        .errors(errors_d),
        .cycles(cycles_d),
        .read_beats(read_beats_d),
        .write_beats(write_beats_d),
        .read_wait(read_wait_d),
        .compute_stalls(compute_stalls_d),
        .m_axi_araddr(m_axi_araddr_d),
        .m_axi_arlen(m_axi_arlen_d),
        .m_axi_arsize(m_axi_arsize_d),
        .m_axi_arburst(m_axi_arburst_d),
        .m_axi_arid(m_axi_arid_d),
        .m_axi_arcache(m_axi_arcache_d),
        .m_axi_arprot(m_axi_arprot_d),
        .m_axi_arlock(m_axi_arlock_d),
        .m_axi_arqos(m_axi_arqos_d),
        .m_axi_arvalid(m_axi_arvalid_d),
        .m_axi_arready(m_axi_arready_q),
        .m_axi_rdata(m_axi_rdata_q),
        .m_axi_rresp(m_axi_rresp_q),
        .m_axi_rid(m_axi_rid_q),
        .m_axi_rlast(m_axi_rlast_q),
        .m_axi_rvalid(m_axi_rvalid_q),
        .m_axi_rready(m_axi_rready_d),
        .m_axi_awaddr(m_axi_awaddr_d),
        .m_axi_awlen(m_axi_awlen_d),
        .m_axi_awsize(m_axi_awsize_d),
        .m_axi_awburst(m_axi_awburst_d),
        .m_axi_awid(m_axi_awid_d),
        .m_axi_awcache(m_axi_awcache_d),
        .m_axi_awprot(m_axi_awprot_d),
        .m_axi_awlock(m_axi_awlock_d),
        .m_axi_awqos(m_axi_awqos_d),
        .m_axi_awvalid(m_axi_awvalid_d),
        .m_axi_awready(m_axi_awready_q),
        .m_axi_wdata(m_axi_wdata_d),
        .m_axi_wstrb(m_axi_wstrb_d),
        .m_axi_wlast(m_axi_wlast_d),
        .m_axi_wvalid(m_axi_wvalid_d),
        .m_axi_wready(m_axi_wready_q),
        .m_axi_bresp(m_axi_bresp_q),
        .m_axi_bid(m_axi_bid_q),
        .m_axi_bvalid(m_axi_bvalid_q),
        .m_axi_bready(m_axi_bready_d)
    );
endmodule
