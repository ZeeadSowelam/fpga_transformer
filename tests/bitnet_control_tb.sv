`timescale 1ns / 1ps
module bitnet_control_tb;
    logic clk = 0;
    always #5 clk = ~clk;
    logic resetn = 0;
    logic [15:0] s_axi_awaddr = 0, s_axi_araddr = 0;
    logic [2:0] s_axi_awprot = 0, s_axi_arprot = 0;
    logic [31:0] s_axi_wdata = 0, s_axi_rdata;
    logic [3:0] s_axi_wstrb = 0;
    logic s_axi_awvalid = 0, s_axi_awready;
    logic s_axi_wvalid = 0, s_axi_wready;
    logic s_axi_bvalid, s_axi_bready = 0;
    logic [1:0] s_axi_bresp, s_axi_rresp;
    logic s_axi_arvalid = 0, s_axi_arready;
    logic s_axi_rvalid, s_axi_rready = 0;
    logic irq;
    bitnet_control dut(.*);
    logic [160:0] beats [0:65535];
    logic [32:0] expected [0:1023];
    integer beat_count, packet_count, packets = 0;
    logic [31:0] value;

    task automatic aw(input [15:0] address);
        @(negedge clk);
        s_axi_awaddr = address;
        s_axi_awvalid = 1;
        do @(posedge clk); while (!s_axi_awready);
        @(negedge clk);
        s_axi_awvalid = 0;
    endtask
    task automatic wd(input [31:0] data, input [3:0] strb);
        @(negedge clk);
        s_axi_wdata = data;
        s_axi_wstrb = strb;
        s_axi_wvalid = 1;
        do @(posedge clk); while (!s_axi_wready);
        @(negedge clk);
        s_axi_wvalid = 0;
    endtask
    task automatic write_reg(input [15:0] address, input [31:0] data,
                             input [3:0] strb = 15, input integer order = 0,
                             input [1:0] response = 0);
        if (order == 0) begin aw(address); wd(data, strb); end
        else if (order == 1) begin wd(data, strb); aw(address); end
        else fork aw(address); wd(data, strb); join
        wait(s_axi_bvalid);
        repeat (3) begin
            @(negedge clk);
            if (!s_axi_bvalid || s_axi_bresp !== response || s_axi_awready || s_axi_wready)
                $fatal(1, "Write response/backpressure mismatch at %h", address);
        end
        s_axi_bready = 1;
        @(negedge clk);
        s_axi_bready = 0;
    endtask
    task automatic read_reg(input [15:0] address, output [31:0] data,
                            input [1:0] response = 0);
        @(negedge clk);
        s_axi_araddr = address;
        s_axi_arvalid = 1;
        do @(posedge clk); while (!s_axi_arready);
        @(negedge clk);
        s_axi_arvalid = 0;
        wait(s_axi_rvalid);
        data = s_axi_rdata;
        repeat (3) begin
            @(negedge clk);
            if (!s_axi_rvalid || s_axi_rresp !== response || s_axi_rdata !== data)
                $fatal(1, "Read response unstable/wrong at %h", address);
            if (address == 16'h005c && response == 0 && !dut.dot_out_valid)
                $fatal(1, "Result popped before R channel acceptance");
        end
        s_axi_rready = 1;
        @(negedge clk);
        s_axi_rready = 0;
    endtask

    initial begin
        #20000000;
        $fatal(1, "Control simulation timeout");
    end
    initial begin
        if (!$value$plusargs("BEATS=%d", beat_count) || !$value$plusargs("PACKETS=%d", packet_count))
            $fatal(1, "Missing vector counts");
        $readmemh("dot_beats.hex", beats, 0, beat_count-1);
        $readmemh("dot_expected.hex", expected, 0, packet_count-1);
        repeat (3) @(negedge clk);
        resetn = 1;
        read_reg(0, value);
        if (value !== 32'h424e5431) $fatal(1, "Wrong ID");
        write_reg(16'h10, 32'h12345678, 15, 0);
        write_reg(16'h10, 32'hffeeddcc, 5, 1);
        read_reg(16'h10, value);
        if (value !== 32'h12ee56cc) $fatal(1, "Byte strobes broken");
        write_reg(16'h10, 0, 0, 2);
        read_reg(16'h10, value);
        if (value !== 32'h12ee56cc) $fatal(1, "Zero strobes changed register");
        write_reg(0, 1, 15, 0, 2);
        read_reg(16'hffff, value, 2);
        read_reg(16'h11, value, 2);
        read_reg(16'h5c, value, 2);
        write_reg(16'h1c, 1);
        if (irq) $fatal(1, "Disabled IRQ asserted");
        write_reg(16'h14, 3);
        if (!irq) $fatal(1, "Software IRQ missing");
        write_reg(16'h18, 1, 0);
        if (!irq) $fatal(1, "Zero strobe cleared IRQ");
        write_reg(16'h18, 1);
        if (irq) $fatal(1, "Software IRQ failed to clear");
        for (int beat = 0; beat < beat_count; beat++) begin
            for (int word_index = 0; word_index < 4; word_index++)
                write_reg(16'h40 + 4*word_index, beats[beat][word_index*32 +: 32], 15, beat % 3);
            write_reg(16'h50, beats[beat][159:128]);
            write_reg(16'h54, {30'd0, beats[beat][160], 1'b1});
            if (beats[beat][160]) begin
                read_reg(16'h58, value);
                if (!value[1] || value[2] !== expected[packets][32] || !irq)
                    $fatal(1, "Missing/wrong completion status %0d", packets);
                read_reg(16'h5c, value);
                if (value !== expected[packets][31:0])
                    $fatal(1, "Wrong arithmetic result %0d: %h", packets, value);
                if (irq) $fatal(1, "Completion IRQ failed to clear on result consumption");
                packets++;
            end
        end
        if (packets != packet_count) $fatal(1, "Packet count mismatch");
        // An accepted AW without W must be discarded by reset.
        aw(16'h10);
        resetn = 0;
        repeat (3) @(negedge clk);
        resetn = 1;
        read_reg(16'h10, value);
        if (value !== 0 || irq) $fatal(1, "Reset failed");
        $display("PASS: AXI-Lite register/IRQ tests and %0d checkpoint-vector packets", packets);
        $finish;
    end
endmodule
