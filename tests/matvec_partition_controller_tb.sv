`timescale 1ns / 1ps
module matvec_partition_controller_tb;
    logic clk=0,resetn=0,cmd_valid=0,cmd_ready,ack=0,busy,done;
    always #5 clk=~clk;
    logic [39:0] cmd_activation_addr=40'h800010000,cmd_weight_addr=40'h800100000,cmd_result_addr=40'h801000000,cmd_scale_addr=40'h800000000;
    logic [15:0] cmd_cols=2560,cmd_rows=0,cmd_weight_scale=16'h3f00;
    logic cmd_int16=1,cmd_bf16_output=0,cmd_bf16_input=1,cmd_scale_from_ddr=0;
    logic signed [8:0] cmd_shift=-14;
    wire [8:0] errors;
    wire [31:0] cycles,read_beats,write_beats,read_wait,compute_stalls;
    wire [1:0] child_cmd_valid;
    logic [1:0] child_cmd_ready=0,child_done=3;
    logic [8:0] child_errors[2];
    logic [31:0] child_read_beats[2],child_write_beats[2],child_read_wait[2],child_compute_stalls[2];
    wire [39:0] child_activation_addr,child_weight_addr[2],child_result_addr[2],child_scale_addr;
    wire [15:0] child_cols,child_rows[2],child_weight_scale;
    wire child_int16,child_bf16_output,child_bf16_input,child_scale_from_ddr;
    wire signed [8:0] child_shift;
    matvec_partition_controller dut(.*);
    integer waits[2],launches[2],expected_rows,expected_left,expected_cols,checks=0;
    logic mode;
    always @(posedge clk) begin
        if(!resetn) begin
            for(integer i=0;i<2;i++) begin
                waits[i]=0;launches[i]=0;child_done[i]<=1;
                child_read_beats[i]<=0;child_write_beats[i]<=0;child_read_wait[i]<=0;child_compute_stalls[i]<=0;
            end
        end else begin
            for(integer i=0;i<2;i++) begin
                if(child_cmd_valid[i] && child_cmd_ready[i]) begin
                    launches[i]++;
                    if(child_rows[i]!=(i==0 ? expected_left : expected_rows-expected_left)) $fatal(1,"Wrong split rows");
                    if(child_weight_addr[i]!==40'h800100000+(i==0 ? 0 : expected_left*((expected_cols+79)/80)*16)) $fatal(1,"Wrong weight offset");
                    if(child_result_addr[i]!==40'h801000000+(i==0 ? 0 : expected_left*(mode ? 2 : 4))) $fatal(1,"Wrong output offset");
                    if(child_cols!=expected_cols || child_activation_addr!=40'h800010000 || child_weight_scale!=16'h3f00 ||
                       child_shift!=-14 || !child_int16 || !child_bf16_input || child_bf16_output!=mode)
                        $fatal(1,"Descriptor not latched");
                    child_done[i]<=0;waits[i]=i==0 ? 5 : 13;
                end else if(waits[i]>0) begin
                    waits[i]--;
                    if(waits[i]==0) begin
                        child_done[i]<=1;child_read_beats[i]<=i==0 ? 123 : 456;
                        child_write_beats[i]<=i==0 ? 3 : 4;child_read_wait[i]<=i+1;child_compute_stalls[i]<=i+3;
                    end
                end
            end
        end
    end
    task launch;
        @(negedge clk);cmd_valid=1;
        @(negedge clk);cmd_valid=0;
    endtask
    task check_case(input integer rows, input logic bf16, input logic faults, input integer columns=2560);
        integer before0,before1;
        before0=launches[0];before1=launches[1];
        expected_rows=rows;expected_cols=columns;mode=bf16;
        expected_left=rows>(bf16 ? 8 : 4) ? ((rows/2+(bf16 ? 7 : 3))/(bf16 ? 8 : 4))*(bf16 ? 8 : 4) : rows;
        cmd_rows=rows;cmd_cols=columns;cmd_bf16_output=bf16;
        child_errors[0]=faults ? 9'h002 : 0;child_errors[1]=faults ? 9'h104 : 0;
        child_cmd_ready=1;
        launch();cmd_rows=0;cmd_cols=0;cmd_bf16_output=!bf16;
        repeat(6) @(negedge clk);
        if(expected_left<rows && done) $fatal(1,"Completed before unlaunched peer");
        child_cmd_ready=3;
        wait(done);@(negedge clk);
        if(busy || launches[0]!=before0+1 || launches[1]!=before1+(expected_left<rows)) $fatal(1,"Missing/duplicate child launch");
        if(read_beats!=(expected_left<rows ? 579 : 123) || write_beats!=(expected_left<rows ? 7 : 3) ||
           read_wait!=(expected_left<rows ? 3 : 1) || compute_stalls!=(expected_left<rows ? 7 : 3)) $fatal(1,"Wrong counter sums");
        if(errors!=(faults ? (expected_left<rows ? 9'h106 : 9'h002) : 0)) $fatal(1,"Lost child errors");
        checks++;
    endtask
    initial begin
        child_errors[0]=0;child_errors[1]=0;
        repeat(3) @(negedge clk);resetn=1;
        for(integer format=0;format<2;format++) begin
            for(integer rows=1;rows<=33;rows++) check_case(rows,format!=0,rows%3==0);
            check_case(640,format!=0,0);check_case(2560,format!=0,0);check_case(6912,format!=0,1);
        end
        // All admitted widths exercise radix-3 tail padding and stride arithmetic.
        for(integer columns=64;columns<=6912;columns+=64) begin
            check_case(17,0,0,columns);
            check_case(128,1,0,columns);
        end
        // Full-span validation must reject before either peer issues work.
        for(integer fault=0;fault<13;fault++) begin
            integer before0,before1;
            before0=launches[0];before1=launches[1];
            cmd_cols=2560;cmd_rows=9;cmd_bf16_output=1;cmd_result_addr=40'h801000000;cmd_weight_addr=40'h800100000;
            cmd_scale_from_ddr=0;cmd_scale_addr=40'h800000000;
            case(fault)
                0: cmd_cols=65;
                1: cmd_rows=0;
                2: cmd_result_addr=cmd_activation_addr;
                3: cmd_weight_addr=40'h87ffffff0;
                4: cmd_result_addr=40'h87ffffff0;
                5: begin cmd_scale_from_ddr=1;cmd_bf16_output=0;end
                6: begin cmd_scale_from_ddr=1;cmd_scale_addr=40'h800000002;end
                7: begin cmd_scale_from_ddr=1;cmd_scale_addr=40'h87ffffff0;end
                8: begin cmd_scale_from_ddr=1;cmd_scale_addr=cmd_result_addr;end
                9: cmd_rows=6913;
                10: cmd_cols=0;
                11: cmd_cols=6976;
                12: cmd_cols=65535;
            endcase
            launch();
            // Rejection follows the descriptor capture/validation boundary.
            if(child_cmd_valid) $fatal(1,"Child launched before validation");
            wait(done); @(negedge clk);
            if(!done || busy || errors!=1 || child_cmd_valid || cycles!=1) $fatal(1,"Invalid global descriptor issued work");
            repeat(3) @(negedge clk);
            if(launches[0]!=before0 || launches[1]!=before1) $fatal(1,"Rejected descriptor launched child");
            checks++;
        end
        cmd_result_addr=40'h801000000;cmd_weight_addr=40'h800100000;
        cmd_scale_from_ddr=0;
        // Reset pending ownership before either child can start, then recover.
        cmd_cols=2560;cmd_rows=17;child_cmd_ready=0;
        launch();repeat(3) @(negedge clk);
        if(!busy || !child_cmd_valid) $fatal(1,"Missing pending command for reset test");
        resetn=0;repeat(3) @(negedge clk);
        if(busy || done || child_cmd_valid || errors) $fatal(1,"Reset retained ownership");
        resetn=1;
        check_case(17,1,0);
        @(negedge clk);ack=1;@(negedge clk);ack=0;
        if(done) $fatal(1,"ACK failed");
        $display("PASS: %0d matvec partition cases, beat-safe splits, staggered peers, counters, global rejection and faults",checks);
        $finish;
    end
    initial begin #100000; $fatal(1,"Partition timeout");end
endmodule
