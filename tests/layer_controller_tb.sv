`timescale 1ns / 1ps
module layer_controller_tb;
    logic clk=0; always #5 clk=~clk;
    logic resetn=0,cmd_valid=0,cmd_ready,cmd_clear=0,ack=0,busy,done,faulted;
    logic [5:0] cmd_layer=0,errors;
    logic [12:0] cmd_position=0;
    logic [39:0] cmd_x_addr,cmd_y_addr,cmd_workspace_addr;
    logic [6:0] vector_errors,copy_errors;
    logic [8:0] matvec_errors;
    logic [3:0] multihead_errors;
    logic [2:0] cache_errors;
    logic [5:0] attention_errors;
    logic [4:0] active_stage,completed_stages;
    logic stage_done;
    logic [31:0] cycles;
    logic vec_cmd_valid,vec_cmd_ready,vec_ack,vec_done=0;
    logic [2:0] vec_op;
    logic [15:0] vec_length,vec_position;
    logic [31:0] vec_epsilon;
    logic [39:0] vec_a_addr,vec_b_addr,vec_y_addr;
    logic [6:0] vec_result_errors=0;
    logic mv_cmd_valid,mv_cmd_ready,mv_ack,mv_done=0;
    logic [39:0] mv_activation_addr,mv_weight_addr,mv_result_addr,mv_scale_addr;
    logic [15:0] mv_cols,mv_rows,mv_weight_scale;
    logic mv_int16,mv_bf16_input,mv_bf16_output,mv_scale_from_ddr;
    logic signed [8:0] mv_shift;
    logic [8:0] mv_result_errors=0;
    logic attn_cmd_valid,attn_cmd_ready,attn_ack,attn_done=0;
    logic [39:0] attn_q_addr,attn_k_addr,attn_v_addr,attn_y_addr;
    logic [12:0] attn_tokens,attn_position;
    logic [5:0] attn_result_errors=0;
    layer_controller dut(.*);
    localparam logic [39:0] SCRATCH=40'h859121000,CACHE=40'h846521000;
    localparam logic [39:0] X=SCRATCH+40'h40000,Y=SCRATCH+40'h42000,W=SCRATCH;
    integer ticks=0,commands=0,pending=0,kind=0,peer_stage=0;
    integer issued_copy=0,issued_head=0,issued_vec=0,issued_mv=0,stage_pulses=0;
    integer expected_layer,expected_position,fail_stage=-1,fail_copy=-1,fail_head=-1;
    logic fail_pending;
    logic [39:0] ex,ey,ew,base,ea,eb,ez,es;
    integer eop,elen,erows,etype;
    logic held_vec=0,held_mv=0,held_attn=0;
    wire [186:0] vd={vec_op,vec_length,vec_position,vec_epsilon,vec_a_addr,vec_b_addr,vec_y_addr};
    wire [220:0] md={mv_activation_addr,mv_weight_addr,mv_result_addr,mv_scale_addr,mv_cols,mv_rows,
                           mv_weight_scale,mv_int16,mv_bf16_input,mv_bf16_output,mv_scale_from_ddr,mv_shift};
    wire [185:0] ad={attn_q_addr,attn_k_addr,attn_v_addr,attn_y_addr,attn_tokens,attn_position};
    logic [186:0] last_vd;
    logic [220:0] last_md;
    logic [185:0] last_ad;
    assign vec_cmd_ready=resetn && pending==0 && ticks%7<3;
    assign mv_cmd_ready=resetn && pending==0 && ticks%11<4;
    assign attn_cmd_ready=resetn && pending==0 && ticks%13<5;
    // Independent literal oracle: do not import DUT tensor/workspace constants.
    task automatic expected_descriptor;
        base=40'h800000000+656674816+expected_layer*17436672;
        etype=0; eop=0; elen=2560; erows=2560; ea=0; eb=0; ez=0; es=0;
        case(peer_stage)
            0: begin eop=4; ea=ex; eb=base; ez=ew; end
            1: begin etype=1; ea=ew; eb=base+45056; es=base+40960; ez=ew+'h2000; end
            2: begin etype=1; ea=ew; eb=base+1687552; es=base+1683456; ez=ew+'h4000; erows=640; end
            3: begin etype=1; ea=ew; eb=base+2101248; es=base+2097152; ez=ew+'h4800; erows=640; end
            4: begin eop=5; ea=ew+'h2000; ez=ea; end
            5: begin eop=5; ea=ew+'h4000; ez=ea; elen=640; end
            6: begin etype=2; end
            7: begin eop=4; ea=ew+'h6000; eb=base+16384; ez=ew+'h8000; end
            8: begin etype=1; ea=ew+'h8000; eb=base+2514944; es=base+2510848; ez=ew+'ha000; end
            9: begin eop=1; ea=ex; eb=ew+'ha000; ez=ew+'hc000; end
            10: begin eop=4; ea=ew+'hc000; eb=base+8192; ez=ew+'he000; end
            11: begin etype=1; ea=ew+'he000; eb=base+4157440; es=base+4153344; ez=ew+'h10000; erows=6912; end
            12: begin etype=1; ea=ew+'he000; eb=base+8585216; es=base+8581120; ez=ew+'h14000; erows=6912; end
            13: begin eop=3; ea=ew+'h10000; ez=ew+'h18000; elen=6912; end
            14: begin eop=2; ea=ew+'h18000; eb=ew+'h14000; ez=ew+'h1c000; elen=6912; end
            15: begin eop=4; ea=ew+'h1c000; eb=base+24576; ez=ew+'h20000; elen=6912; end
            16: begin etype=1; ea=ew+'h20000; eb=base+13012992; es=base+13008896; ez=ew+'h24000; elen=6912; end
            17: begin eop=1; ea=ew+'hc000; eb=ew+'h24000; ez=ey; end
            default: $fatal(1,"Unexpected stage %0d",peer_stage);
        endcase
    endtask
    function automatic logic [39:0] row(input integer l,kv,h,p);
        row=CACHE+(((l*2+kv)*5+h)*4096+p)*256;
    endfunction
    always @(posedge clk) begin
        ticks++;
        if(ticks>20000000) $fatal(1,"Layer controller timeout");
        if(!resetn) begin
            pending<=0; vec_done<=0; mv_done<=0; attn_done<=0;
            vec_result_errors<=0; mv_result_errors<=0; attn_result_errors<=0;
            held_vec<=0; held_mv<=0; held_attn<=0;
        end else begin
            if(held_vec && (!vec_cmd_valid || vd!==last_vd)) $fatal(1,"Unstable vector descriptor");
            if(held_mv && (!mv_cmd_valid || md!==last_md)) $fatal(1,"Unstable matvec descriptor");
            if(held_attn && (!attn_cmd_valid || ad!==last_ad)) $fatal(1,"Unstable attention descriptor");
            held_vec<=vec_cmd_valid&&!vec_cmd_ready; last_vd<=vd;
            held_mv<=mv_cmd_valid&&!mv_cmd_ready; last_md<=md;
            held_attn<=attn_cmd_valid&&!attn_cmd_ready; last_ad<=ad;
            if((vec_cmd_valid && mv_cmd_valid) || (vec_cmd_valid && attn_cmd_valid) ||
               (mv_cmd_valid && attn_cmd_valid)) $fatal(1,"Overlapping engine commands");
            if(stage_done) begin
                stage_pulses++;
                if(completed_stages!=stage_pulses || peer_stage!=stage_pulses)
                    $fatal(1,"Stage completion before engine completion");
            end
            if(vec_ack) begin
                if(pending && kind==0) $fatal(1,"Early vector ACK");
                vec_done<=0; vec_result_errors<=0;
            end
            if(mv_ack) begin
                if(pending && kind==1) $fatal(1,"Early matvec ACK");
                mv_done<=0; mv_result_errors<=0;
            end
            if(attn_ack) begin
                if(pending && kind==2) $fatal(1,"Early attention ACK");
                attn_done<=0; attn_result_errors<=0;
            end
            if(pending>0) begin
                pending<=pending-1;
                if(pending==1) begin
                    case(kind)
                        0: begin vec_done<=1; vec_result_errors<=fail_pending ? 7'h40 : 0; end
                        1: begin mv_done<=1; mv_result_errors<=fail_pending ? 9'h100 : 0; end
                        2: begin attn_done<=1; attn_result_errors<=fail_pending ? 6'h10 : 0; end
                    endcase
                    if(!fail_pending && (peer_stage!=6 || (kind==2 && issued_head==20))) peer_stage++;
                end
            end
            if(vec_cmd_valid && vec_cmd_ready) begin
                if(pending || vec_done || !busy) $fatal(1,"Vector engine ownership/stale done");
                expected_descriptor();
                if(peer_stage==6) begin
                    if(issued_copy>=10 || issued_head || vec_op!=0 || vec_length!=128 ||
                       vec_a_addr!==(ew+(issued_copy<5 ? 'h4000 : 'h4800)+issued_copy%5*256) ||
                       vec_y_addr!==row(expected_layer,issued_copy/5,issued_copy%5,expected_position))
                        $fatal(1,"Incorrect layer cache copy %0d",issued_copy);
                    fail_pending=issued_copy==fail_copy; issued_copy++;
                end else begin
                    if(etype!=0 || vec_op!=eop || vec_length!=elen || vec_position!=expected_position ||
                       vec_epsilon!==32'h3727c5ac || vec_a_addr!==ea || vec_b_addr!==eb || vec_y_addr!==ez)
                        $fatal(1,"Incorrect vector stage %0d l=%0d p=%0d",peer_stage,expected_layer,expected_position);
                    fail_pending=peer_stage==fail_stage; issued_vec++;
                end
                kind=0; pending<=5+ticks%4;
            end
            if(mv_cmd_valid && mv_cmd_ready) begin
                if(pending || mv_done || !busy) $fatal(1,"Matvec engine ownership/stale done");
                expected_descriptor();
                if(etype!=1 || mv_activation_addr!==ea || mv_weight_addr!==eb || mv_scale_addr!==es ||
                   mv_result_addr!==ez || mv_cols!=elen || mv_rows!=erows || mv_int16 ||
                   !mv_bf16_input || !mv_bf16_output || !mv_scale_from_ddr || mv_shift || mv_weight_scale)
                    $fatal(1,"Incorrect matvec stage %0d l=%0d",peer_stage,expected_layer);
                fail_pending=peer_stage==fail_stage; issued_mv++; kind=1; pending<=5+ticks%5;
            end
            if(attn_cmd_valid && attn_cmd_ready) begin
                if(pending || attn_done || !busy || peer_stage!=6 || issued_copy!=10 || issued_head>=20 ||
                   attn_q_addr!==ew+'h2000+issued_head*256 || attn_y_addr!==ew+'h6000+issued_head*256 ||
                   attn_k_addr!==row(expected_layer,0,issued_head/4,0) ||
                   attn_v_addr!==row(expected_layer,1,issued_head/4,0) ||
                   attn_tokens!=expected_position+1 || attn_position!=expected_position)
                    $fatal(1,"Incorrect attention in layer l=%0d p=%0d h=%0d",expected_layer,expected_position,issued_head);
                fail_pending=issued_head==fail_head; issued_head++; kind=2; pending<=5+ticks%6;
            end
        end
    end
    task automatic reset_all;
        @(negedge clk); resetn=0; cmd_valid=0; ack=0;
        fail_stage=-1; fail_copy=-1; fail_head=-1;
        repeat(3) @(negedge clk); #1; resetn=1;
        @(negedge clk); #1;
        if(busy || done || faulted || !cmd_ready) $fatal(1,"Bad layer reset");
    endtask
    task automatic start(input integer clear,l,p,input logic [39:0] x,y,w);
        @(negedge clk); #1; if(!cmd_ready) $fatal(1,"Layer not ready");
        cmd_clear=clear; cmd_layer=l; cmd_position=p;
        cmd_x_addr=x; cmd_y_addr=y; cmd_workspace_addr=w; cmd_valid=1;
        expected_layer=l; expected_position=p; ex=x; ey=y; ew=w;
        issued_copy=0; issued_head=0; issued_vec=0; issued_mv=0; peer_stage=0; stage_pulses=0;
        @(negedge clk); #1; cmd_valid=0;
        cmd_clear=1; cmd_layer=63; cmd_position=8191;
        cmd_x_addr='1; cmd_y_addr='1; cmd_workspace_addr='1;
    endtask
    task automatic finish(input integer error,stages);
        wait(done); @(negedge clk); #1;
        if(busy || !cmd_ready || errors!==error[5:0] || completed_stages!=stages ||
           pending || vec_done || mv_done || attn_done || stage_pulses!=stages || peer_stage!=stages)
            $fatal(1,"Layer completion mismatch error=%h stages=%0d peer=%0d expected=%0d",errors,completed_stages,peer_stage,stages);
        if(error==0 && stages==18 && (issued_vec!=10 || issued_mv!=7 || issued_copy!=10 || issued_head!=20))
            $fatal(1,"Incomplete layer engine sequence");
        if((error==1 || error==2 || error==32) && (issued_vec || issued_mv || issued_copy || issued_head))
            $fatal(1,"Invalid command issued memory traffic");
        if(vector_errors!==(error==4 ? 7'h40 : 7'd0) || matvec_errors!==(error==8 ? 9'h100 : 9'd0) ||
           multihead_errors!==(error==16 ? (fail_copy>=0 ? 4'd2 : 4'd4) : 4'd0) ||
           cache_errors!==(error==16 && fail_copy>=0 ? 3'd4 : 3'd0) ||
           copy_errors!==(error==16 && fail_copy>=0 ? 7'h40 : 7'd0) ||
           attention_errors!==(error==16 && fail_head>=0 ? 6'h10 : 6'd0))
            $fatal(1,"Lost child error");
        if((error>=4 && !faulted) || (error<4 && faulted)) $fatal(1,"Bad persistent fault state");
        commands++;
        repeat(2) @(negedge clk);
        if(!done || errors!==error[5:0]) $fatal(1,"Status not sticky");
        if(commands%2==0) begin
            ack=1; @(negedge clk); #1; ack=0;
            if(done || errors || vector_errors || matvec_errors || multihead_errors || cache_errors || copy_errors || attention_errors)
                $fatal(1,"ACK failed to clear status");
            if(error>=4 && !faulted) $fatal(1,"ACK cleared faulted context");
        end
    endtask
    task automatic clear_all;
        start(1,63,8191,0,0,0); finish(0,0);
    endtask
    task automatic normal(input integer l,p);
        start(0,l,p,X,p%2 ? X : Y,W); finish(0,18);
    endtask
    task automatic bad_buffers(input logic [39:0] x,y,w);
        start(0,0,0,x,y,w); finish(1,0);
    endtask
    initial begin
        reset_all();
        for(integer p=0;p<5;p++) for(integer l=0;l<30;l++) normal(l,p);
        for(integer p=5;p<4096;p++) normal(29,p);
        start(0,29,4095,X,Y,W); finish(2,0);
        start(0,29,4096,X,Y,W); finish(1,0);
        start(0,0,6,X,Y,W); finish(2,0);
        start(0,30,0,X,Y,W); finish(1,0);
        start(0,63,0,X,Y,W); finish(1,0);
        start(0,0,8191,X,Y,W); finish(1,0);
        clear_all();
        for(integer l=0;l<30;l++) begin start(0,l,1,X,Y,W); finish(2,0); end
        bad_buffers(X+1,Y,W); bad_buffers(X,Y+1,W); bad_buffers(X,Y,W+1);
        bad_buffers(SCRATCH-16,Y,W); bad_buffers(X,SCRATCH-16,W); bad_buffers(X,Y,SCRATCH-16);
        bad_buffers(SCRATCH+'h1000000-5104,Y,W); bad_buffers(X,SCRATCH+'h1000000-5104,W);
        bad_buffers(X,Y,SCRATCH+'h1000000-'h26000+16);
        bad_buffers(40'hfffffffff0,Y,W); bad_buffers(X,40'hfffffffff0,W); bad_buffers(X,Y,40'hfffffffff0);
        bad_buffers(W,Y,W); bad_buffers(X,W,W); bad_buffers(W+'h25ff0,Y,W);
        bad_buffers(X,W+'h25ff0,W); bad_buffers(X,X+16,W); bad_buffers(X,X-16,W);
        // Exact workspace and external vector boundaries, including adjacent spans.
        start(0,0,0,SCRATCH,SCRATCH+5120,SCRATCH+'h1000000-'h26000); finish(0,18);
        start(0,0,1,SCRATCH+'h1000000-5120,SCRATCH+'h1000000-5120,W); finish(0,18);
        start(0,0,2,W+'h26000,W+'h27400,W); finish(0,18);
        for(integer s=0;s<18;s++) if(s!=6) begin
            clear_all(); normal(0,0); fail_stage=s;
            start(0,0,1,X,Y,W);
            finish((s==1 || s==2 || s==3 || s==8 || s==11 || s==12 || s==16) ? 8 : 4,s);
            start(0,0,1,X,Y,W); finish(32,0);
            fail_stage=-1; clear_all(); normal(0,0);
        end
        for(integer n=0;n<10;n++) begin
            clear_all(); normal(29,0); fail_copy=n;
            start(0,29,1,X,Y,W); finish(16,6);
            if(issued_copy!=n+1 || issued_head) $fatal(1,"Cache error did not stop layer");
            start(0,0,0,X,Y,W); finish(32,0);
            fail_copy=-1; clear_all(); normal(29,0);
        end
        for(integer n=0;n<20;n++) begin
            clear_all(); fail_head=n;
            start(0,0,0,X,Y,W); finish(16,6);
            if(issued_copy!=10 || issued_head!=n+1) $fatal(1,"Attention error did not stop layer");
            start(0,0,0,X,Y,W); finish(32,0);
            fail_head=-1; clear_all(); normal(0,0);
        end
        clear_all(); start(0,0,0,X,Y,W);
        wait(pending>0); @(negedge clk); ack=1; cmd_valid=1;
        @(negedge clk); #1; ack=0; cmd_valid=0;
        finish(0,18); normal(0,1);
        // Fabric reset at every stage, plus an attention read after cache commit.
        for(integer s=0;s<19;s++) begin
            clear_all(); start(0,0,0,X,Y,W);
            if(s<18) wait(pending>0 && peer_stage==s);
            else wait(pending>0 && kind==2);
            reset_all(); start(0,0,1,X,Y,W); finish(2,0); normal(0,0);
        end
        $display("PASS: %0d layer commands, all stages/layers/positions, resident descriptors, ownership, errors and reset",commands);
        $finish;
    end
endmodule
