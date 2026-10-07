// Passive counters for the four physical 128-bit HP AXI data interfaces.
// One window starts on start and covers clocks for which active is high.
// Results hold after active falls, until the next start. Each accepted beat
// represents 16 HP-interface bytes; this is not a DDR-controller byte count.
module axi_bandwidth_monitor #(parameter integer PORTS=4) (
    input  logic clk,
    input  logic resetn,
    input  logic start,
    input  logic active,
    input  logic [PORTS-1:0] arvalid,
    input  logic [PORTS-1:0] arready,
    input  logic [PORTS-1:0] rvalid,
    input  logic [PORTS-1:0] rready,
    input  logic [PORTS-1:0] rlast,
    input  logic [PORTS-1:0] wvalid,
    input  logic [PORTS-1:0] wready,
    output logic [31:0] cycles,
    output logic overflow,
    output logic invalid,
    output logic [31:0] read_beats [0:PORTS-1],
    output logic [31:0] write_beats [0:PORTS-1],
    output logic [31:0] read_backpressure [0:PORTS-1],
    output logic [31:0] memory_wait [0:PORTS-1],
    output logic [31:0] ar_stall [0:PORTS-1]
);
    logic active_previous;
    // Every physical HP read source uses axi_read_stream with at most eight
    // outstanding bursts. 8 bits leaves ample room for malformed traffic
    // while avoiding a 32-bit carry chain on the observed AR/RLAST path.
    logic [7:0] outstanding [0:PORTS-1];

    function automatic [31:0] saturated_increment(input logic [31:0] value);
        saturated_increment = value == 32'hffffffff ? value : value + 32'd1;
    endfunction

    always_ff @(posedge clk) begin
        if (!resetn) begin
            active_previous <= 1'b0;
            cycles <= 32'd0;
            overflow <= 1'b0;
            invalid <= 1'b0;
            for (integer p=0; p<PORTS; p=p+1) begin
                read_beats[p] <= 32'd0;
                write_beats[p] <= 32'd0;
                read_backpressure[p] <= 32'd0;
                memory_wait[p] <= 32'd0;
                ar_stall[p] <= 32'd0;
                outstanding[p] <= 8'd0;
            end
        end else begin
            active_previous <= active;
            if (start) begin
                active_previous <= 1'b0;
                cycles <= 32'd0;
                overflow <= 1'b0;
                invalid <= 1'b0;
                for (integer p=0; p<PORTS; p=p+1) begin
                    read_beats[p] <= 32'd0;
                    write_beats[p] <= 32'd0;
                    read_backpressure[p] <= 32'd0;
                    memory_wait[p] <= 32'd0;
                    ar_stall[p] <= 32'd0;
                    outstanding[p] <= 8'd0;
                end
            end else if (active) begin
                cycles <= saturated_increment(cycles);
                if (cycles == 32'hffffffff) overflow <= 1'b1;
                for (integer p=0; p<PORTS; p=p+1) begin : count_port
                    logic ar_fire, r_fire, rlast_fire;
                    ar_fire = arvalid[p] && arready[p];
                    r_fire = rvalid[p] && rready[p];
                    rlast_fire = r_fire && rlast[p];
                    if (rvalid[p] && outstanding[p] == 0 && !ar_fire)
                        invalid <= 1'b1;
                    if (r_fire) begin
                        read_beats[p] <= saturated_increment(read_beats[p]);
                        if (read_beats[p] == 32'hffffffff) overflow <= 1'b1;
                    end
                    if (wvalid[p] && wready[p]) begin
                        write_beats[p] <= saturated_increment(write_beats[p]);
                        if (write_beats[p] == 32'hffffffff) overflow <= 1'b1;
                    end
                    if (rvalid[p] && !rready[p]) begin
                        read_backpressure[p] <= saturated_increment(read_backpressure[p]);
                        if (read_backpressure[p] == 32'hffffffff) overflow <= 1'b1;
                    end
                    if (!rvalid[p] && outstanding[p] != 0) begin
                        memory_wait[p] <= saturated_increment(memory_wait[p]);
                        if (memory_wait[p] == 32'hffffffff) overflow <= 1'b1;
                    end
                    if (arvalid[p] && !arready[p]) begin
                        ar_stall[p] <= saturated_increment(ar_stall[p]);
                        if (ar_stall[p] == 32'hffffffff) overflow <= 1'b1;
                    end
                    // Paired AR/RLAST handshakes leave the burst count unchanged.
                    if (ar_fire && !rlast_fire) begin
                        if (outstanding[p] == 8'hff) begin
                            overflow <= 1'b1;
                            invalid <= 1'b1;
                        end else outstanding[p] <= outstanding[p] + 8'd1;
                    end else if (rlast_fire && !ar_fire) begin
                        if (outstanding[p] == 0) invalid <= 1'b1;
                        else outstanding[p] <= outstanding[p] - 8'd1;
                    end
                end
            end else if (active_previous) begin
                // A completed command must have drained its read transactions.
                for (integer p=0; p<PORTS; p=p+1)
                    if (outstanding[p] != 0) invalid <= 1'b1;
            end
        end
    end
endmodule
