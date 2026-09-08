`timescale 1ns / 1ps
// Bring-up AXI-Lite control + integer arithmetic, ABI 1. This is not the full
// inference controller. Addresses are relative to a 64 KiB PS aperture.
module bitnet_control (
    input logic clk,
    input logic resetn,
    input logic [15:0] s_axi_awaddr,
    input logic [2:0] s_axi_awprot,
    input logic s_axi_awvalid,
    output logic s_axi_awready,
    input logic [31:0] s_axi_wdata,
    input logic [3:0] s_axi_wstrb,
    input logic s_axi_wvalid,
    output logic s_axi_wready,
    output logic [1:0] s_axi_bresp,
    output logic s_axi_bvalid,
    input logic s_axi_bready,
    input logic [15:0] s_axi_araddr,
    input logic [2:0] s_axi_arprot,
    input logic s_axi_arvalid,
    output logic s_axi_arready,
    output logic [31:0] s_axi_rdata,
    output logic [1:0] s_axi_rresp,
    output logic s_axi_rvalid,
    input logic s_axi_rready,
    output logic irq
);
    logic aw_pending, w_pending;
    logic [15:0] awaddr;
    logic [31:0] wdata;
    logic [3:0] wstrb;
    logic [31:0] scratch, ticks, weights;
    logic [127:0] activations;
    logic [1:0] irq_enable;
    logic software_irq, read_pop;
    logic dot_in_valid, dot_in_ready, dot_out_valid, dot_out_ready, dot_error;
    logic signed [31:0] dot_sum;
    wire write_execute = aw_pending && w_pending && !s_axi_bvalid;
    wire [1:0] irq_sources = {dot_out_valid, software_irq};

    assign s_axi_awready = resetn && !aw_pending && !s_axi_bvalid;
    assign s_axi_wready = resetn && !w_pending && !s_axi_bvalid;
    assign s_axi_arready = resetn && !s_axi_rvalid;
    assign irq = |(irq_enable & irq_sources);
    assign dot_in_valid = write_execute && awaddr == 16'h0054 && wstrb[0] && wdata[0];
    assign dot_out_ready = s_axi_rvalid && s_axi_rready && read_pop;
    ternary_dot dot (
        .clk(clk), .resetn(resetn), .in_valid(dot_in_valid), .in_ready(dot_in_ready),
        .in_activations(activations), .in_weights(weights), .in_last(wdata[1]),
        .out_valid(dot_out_valid), .out_ready(dot_out_ready), .out_sum(dot_sum),
        .out_error(dot_error)
    );

    function automatic [31:0] merge_bytes(input [31:0] old_value, new_value,
                                         input [3:0] strobes);
        for (int byte_index = 0; byte_index < 4; byte_index++)
            merge_bytes[byte_index*8 +: 8] = strobes[byte_index] ?
                new_value[byte_index*8 +: 8] : old_value[byte_index*8 +: 8];
    endfunction

    always_ff @(posedge clk) begin
        if (!resetn) begin
            aw_pending <= 0;
            w_pending <= 0;
            awaddr <= 0;
            wdata <= 0;
            wstrb <= 0;
            s_axi_bvalid <= 0;
            s_axi_bresp <= 0;
            s_axi_rvalid <= 0;
            s_axi_rresp <= 0;
            s_axi_rdata <= 0;
            scratch <= 0;
            ticks <= 0;
            weights <= 0;
            activations <= 0;
            irq_enable <= 0;
            software_irq <= 0;
            read_pop <= 0;
        end else begin
            ticks <= ticks + 1;
            if (s_axi_awvalid && s_axi_awready) begin
                aw_pending <= 1;
                awaddr <= s_axi_awaddr;
            end
            if (s_axi_wvalid && s_axi_wready) begin
                w_pending <= 1;
                wdata <= s_axi_wdata;
                wstrb <= s_axi_wstrb;
            end
            if (s_axi_bvalid && s_axi_bready) s_axi_bvalid <= 0;
            if (write_execute) begin
                aw_pending <= 0;
                w_pending <= 0;
                s_axi_bvalid <= 1;
                s_axi_bresp <= 0;
                case (awaddr)
                    16'h0010: scratch <= merge_bytes(scratch, wdata, wstrb);
                    16'h0014: if (wstrb[0]) irq_enable <= wdata[1:0];
                    16'h0018: if (wstrb[0] && wdata[0]) software_irq <= 0;
                    16'h001c: if (wstrb[0] && wdata[0]) software_irq <= 1;
                    16'h0040: activations[31:0] <= merge_bytes(activations[31:0], wdata, wstrb);
                    16'h0044: activations[63:32] <= merge_bytes(activations[63:32], wdata, wstrb);
                    16'h0048: activations[95:64] <= merge_bytes(activations[95:64], wdata, wstrb);
                    16'h004c: activations[127:96] <= merge_bytes(activations[127:96], wdata, wstrb);
                    16'h0050: weights <= merge_bytes(weights, wdata, wstrb);
                    16'h0054: if (dot_in_valid && !dot_in_ready) s_axi_bresp <= 2'b10;
                    default: s_axi_bresp <= 2'b10;
                endcase
            end
            if (s_axi_rvalid && s_axi_rready) begin
                s_axi_rvalid <= 0;
                read_pop <= 0;
            end
            if (s_axi_arvalid && s_axi_arready) begin
                s_axi_rvalid <= 1;
                s_axi_rresp <= 0;
                s_axi_rdata <= 0;
                read_pop <= 0;
                case (s_axi_araddr)
                    16'h0000: s_axi_rdata <= 32'h424e5431;
                    16'h0004: s_axi_rdata <= 1;
                    16'h0008: s_axi_rdata <= 3; // IRQ and ternary dot capabilities
                    16'h000c: s_axi_rdata <= 100000000;
                    16'h0010: s_axi_rdata <= scratch;
                    16'h0014: s_axi_rdata <= {30'd0, irq_enable};
                    16'h0018: s_axi_rdata <= {30'd0, irq_sources};
                    16'h0020: s_axi_rdata <= ticks;
                    16'h0040: s_axi_rdata <= activations[31:0];
                    16'h0044: s_axi_rdata <= activations[63:32];
                    16'h0048: s_axi_rdata <= activations[95:64];
                    16'h004c: s_axi_rdata <= activations[127:96];
                    16'h0050: s_axi_rdata <= weights;
                    16'h0058: s_axi_rdata <= {29'd0, dot_error, dot_out_valid, dot_in_ready};
                    16'h005c: begin
                        if (dot_out_valid) begin
                            s_axi_rdata <= dot_sum;
                            // Side effect occurs on R acceptance, so stalled
                            // reads cannot pop a result or change returned data.
                            read_pop <= 1;
                        end else s_axi_rresp <= 2'b10;
                    end
                    default: s_axi_rresp <= 2'b10;
                endcase
            end
        end
    end
endmodule
