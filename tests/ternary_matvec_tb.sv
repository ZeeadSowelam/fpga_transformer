`timescale 1ns / 1ps
module ternary_matvec_tb;
    logic clk=0;
    always #5 clk=~clk;
    logic resetn=0,cmd_valid=0,cmd_ready,busy,done;
    logic [15:0] cmd_cols=0,cmd_rows=0;
    logic cmd_int16=0;
    logic [3:0] errors;
    logic [127:0] activation_data=0,weight_data=0;
    logic activation_valid=0,activation_last=0,activation_ready;
    logic weight_valid=0,weight_last=0,weight_ready;
    logic signed [31:0] result_data;
    logic result_valid,result_last,result_ready=0;
    ternary_matvec dut(.*);
    logic [127:0] activations[0:863],weights[0:4095];
    logic [31:0] expected[0:31];
    integer cases,cf,af,wf,rf,cols,rows,expected_errors,activation_fault,weight_fault,mode=0,bf16_mode,shift,scale,output_error,bf16_input=0;
    integer ai=0,wi=0,ri=0,total_rows=0,cycles=0;
    logic active=0,inject_stalls=1,previous_af=0,previous_wf=0;
    logic stalled=0;
    logic [32:0] held_result;
    logic [31:0] rng=32'h12345678;
    always @(negedge clk) begin
        if (!resetn) begin
            activation_valid=0; weight_valid=0; result_ready=0;
        end else begin
            rng={rng[30:0],rng[31]^rng[21]^rng[1]^rng[0]};
            result_ready=!inject_stalls || rng[3:0]<9;
            if (!activation_valid || previous_af) begin
                activation_valid=active && ai<(cols*((mode||bf16_input)+1)/16) && (!inject_stalls || rng[7:4]<12);
                activation_data=activations[ai]; activation_last=ai==(cols*((mode||bf16_input)+1)/16)-1;
                if (activation_fault && ai==2) activation_last=!activation_last;
            end
            if (!weight_valid || previous_wf) begin
                weight_valid=active && wi<rows*cols/64 && (!inject_stalls || rng[11:8]<11);
                weight_data=weights[wi]; weight_last=wi==rows*cols/64-1;
                if (weight_fault && wi==2) weight_last=!weight_last;
            end
        end
    end
    always @(posedge clk) begin
        cycles++;
        if (cycles>200000) $fatal(1,"Matrix test timeout");
        if (!resetn) begin
            previous_af=0; previous_wf=0; stalled=0;
        end else begin
            if (stalled && (!result_valid || {result_last,result_data}!==held_result))
                $fatal(1,"Matrix result changed under backpressure");
            stalled=result_valid&&!result_ready; held_result={result_last,result_data};
            previous_af=activation_valid&&activation_ready;
            previous_wf=weight_valid&&weight_ready;
            if (previous_af) ai++;
            if (previous_wf) wi++;
            if (result_valid && result_ready) begin
                if (!active || ri>=rows || result_data!==expected[ri] || result_last!==(ri==rows-1))
                    $fatal(1,"Wrong row %0d result: got %h expected %h",ri,result_data,expected[ri]);
                ri++; total_rows++;
            end
        end
    end
    task automatic start(input [15:0] columns,row_count);
        @(negedge clk); #1;
        if (!cmd_ready) $fatal(1,"Command not ready");
        cmd_cols=columns; cmd_rows=row_count; cmd_int16=mode||bf16_input; cmd_valid=1;
        @(negedge clk); #1; cmd_valid=0; cmd_int16=!(mode||bf16_input);
    endtask
    task automatic invalid(input [15:0] columns,row_count);
        start(columns,row_count);
        if (!done || busy || errors!==1 || activation_ready || weight_ready)
            $fatal(1,"Invalid dimensions accepted");
    endtask
    initial begin
        if (!$value$plusargs("CASES=%d",cases)) $fatal(1,"Missing case count");
        cf=$fopen("matvec_cases.txt","r"); af=$fopen("matvec_core_activations.hex","r");
        wf=$fopen("matvec_weights.hex","r"); rf=$fopen("matvec_results.hex","r");
        if (!cf || !af || !wf || !rf) $fatal(1,"Missing vectors");
        repeat(3) @(negedge clk); #1; resetn=1;
        invalid(0,1); invalid(65,1); invalid(6976,1); invalid(64,0); invalid(64,6913);
        for (int c=0;c<cases;c++) begin
            @(negedge clk); #1;
            if ($fscanf(cf,"%d %d %d %d %d %d %d %d %d %d %d",cols,rows,expected_errors,activation_fault,weight_fault,mode,bf16_mode,shift,scale,output_error,bf16_input)!=11)
                $fatal(1,"Missing case");
            for (int i=0;i<(cols*((mode||bf16_input)+1)/16);i++) if ($fscanf(af,"%h",activations[i])!=1) $fatal(1,"Missing activations");
            for (int i=0;i<rows*cols/64;i++) if ($fscanf(wf,"%h",weights[i])!=1) $fatal(1,"Missing weights");
            for (int i=0;i<rows;i++) if ($fscanf(rf,"%h",expected[i])!=1) $fatal(1,"Missing result");
            ai=0; wi=0; ri=0;
            inject_stalls=c!=1;
            start(cols,rows); active=1;
            wait(done); @(negedge clk); #1; active=0;
            if (busy || errors!==expected_errors[3:0] || ri!=rows || wi!=rows*cols/64 || ai!=(cols*((mode||bf16_input)+1)/16))
                $fatal(1,"Matrix completion mismatch for case %0d: errors=%h expected=%h",c,errors,expected_errors);
        end
        // Reset partial vector/cache state, then reload and verify a fresh command.
        cols=64; rows=1; mode=0; bf16_input=0; ai=0; wi=0; ri=0; active=0;
        start(cols,rows); active=1;
        wait(ai==2); @(negedge clk); #1; resetn=0; active=0;
        repeat(3) @(negedge clk); #1;
        if (busy || done || errors || result_valid) $fatal(1,"Reset failed");
        resetn=1;
        for (int i=0;i<4;i++) activations[i]='0;
        weights[0]='0; expected[0]=0; ai=0; wi=0; ri=0;
        activation_fault=0; weight_fault=0;
        start(cols,rows); active=1;
        wait(done); @(negedge clk); #1; active=0;
        if (errors || ri!=1) $fatal(1,"Reset recovery failed");
        $display("PASS: %0d matrices, %0d row results, invalid dimensions and reset recovery",cases,total_rows);
        $finish;
    end
endmodule
