`timescale 1ns/1ps
module tb_nn_digit_pipeline;
 localparam W=400,H=320,MW=19,MH=195;
 reg clk=0;always #5 clk=~clk;
 reg rst_n=0,fs=0,valid=0,ink=0,request=0;reg [1:0] mode=1;reg [10:0] x=0,y=0;
 wire busy,preview,preview_valid;wire [3:0] status,count;wire [39:0] digits;wire [439:0] boxes;wire signed [31:0] margin;
 wire preview_bank,contract_done;reg read_bank=0;reg [4:0] read_x=0,read_y=0;
 tb_preview_store_contract protocol(.clk(clk),.rst_n(rst_n),.passed(contract_done));
 reg mask[0:MW*MH-1];reg [7:0] expected[0:783];integer i,j,f,loads=0;reg complete=0;
 reg [31:0] result[0:5];wire [79:0] confidences;
 wire pfs,pv,pi,pfault;wire [10:0] px_,py_;wire [7:0] gray=ink ? 8'd30:8'd230;
 digit_binarize_preproc #(.WIDTH(W),.HEIGHT(H),.ROI_X0(0),.ROI_X1(W),.ROI_Y0(0),.ROI_Y1(H)) front(
  .clk(clk),.rst_n(rst_n),.in_vs(fs),.in_de(valid),.r(gray),.g(gray),.b(gray),.offset(6'd12),.frame_start(pfs),.out_valid(pv),.digit_ink(pi),.x(px_),.y(py_),.fault(pfault));
 nn_digit_pipeline #(.WIDTH(W),.HEIGHT(H)) dut(.clk(clk),.rst_n(rst_n),.frame_start(pfs),.in_valid(pv),.ink(pi),.preproc_fault(pfault),.display_vsync(fs),.x(px_),.y(py_),.recognition_mode(mode),.request_toggle(request),
  .preview_x(read_x),.preview_y(read_y),.preview_slot(4'd0),.preview_read_bank(read_bank),.preview_bank(preview_bank),.preview_bit(preview),.preview_valid(preview_valid),.busy(busy),.status(status),.count(count),.digits(digits),.boxes(boxes),.confidences(confidences),.latest_margin(margin));
 `include "nn_confidence.vh"
 always @(posedge clk)if(rst_n && dut.state==6)begin
  if(dut.load_index!==loads || (dut.res_bit ? 8'd255:8'd0)!==expected[loads])$fatal(1,"pipeline resizer/CNN input mismatch addr=%0d got=%0d expected=%0d",loads,dut.res_bit,expected[loads]);
  loads=loads+1;
 end
 always @(negedge clk)if(rst_n && !busy && status==2)begin
  if(count!=1 || digits[3:0]!=result[0][3:0] || margin!=result[1] || loads!=784 || confidences[7:0]!=nn_confidence_bcd(margin))$fatal(1,"pipeline result count=%0d digit=%0d margin=%0d loads=%0d confidence=%h",count,digits[3:0],margin,loads,confidences[7:0]);
  if(boxes[10:0]!=result[2] || boxes[21:11]!=result[3] || boxes[32:22]!=result[4] || boxes[43:33]!=result[5])$fatal(1,"CCL bbox mismatch %h",boxes[43:0]);
  complete=1;
 end
 initial begin
  $readmemh("analysis/nn_v2_rtl/resizer/real_02.mem",mask);$readmemh("analysis/nn_v2_rtl/pipeline_expected.mem",expected);$readmemh("analysis/nn_v2_rtl/pipeline_result.mem",result);
  repeat(4)@(negedge clk);rst_n=1;request=1;
  repeat(5)@(negedge clk);
  for(f=0;f<25 && !complete;f=f+1)begin
   valid=0;ink=0;fs=1;@(negedge clk);fs=0;repeat(8)@(negedge clk);
   for(j=0;j<H;j=j+1)begin
    for(i=0;i<W;i=i+1)begin
     valid=1;x=i;y=j;ink=i>=32 && i<32+MW && j>=40 && j<40+MH ? mask[(j-40)*MW+i-32]:1'b0;@(negedge clk);
    end
    valid=0;ink=0;repeat(64)@(negedge clk);
   end
   repeat(4*(W+64))@(negedge clk);
  end
  if(!complete)$fatal(1,"pipeline timeout status=%0d busy=%b state=%0d count=%0d",status,busy,dut.state,count);
  read_bank=preview_bank;
  for(j=0;j<28;j=j+1)for(i=0;i<28;i=i+1)begin
   @(negedge clk);read_x=i;read_y=j;@(posedge clk);#1;
   if(!preview_valid || preview!==expected[j*28+i][7])$fatal(1,"CNN input/preview capture mismatch %0d,%0d",i,j);
  end
  if(!contract_done)$fatal(1,"independent 0/1/3/10 preview contract test incomplete");
  mode=2;repeat(4)@(negedge clk);if(busy || count!=0 || digits[3:0]!=15)$fatal(1,"OFF did not cancel/clear");
  $display("PASS end-to-end CCL: RGB -> previous-frame tiles -> sync morphology -> bbox -> V2 OR/dilate -> all784 CNN bytes and sync preview bits -> digit%0d/margin%0d/BCD%h; 0/1/3/10 slot ownership/VSYNC tests; OFF cancel",result[0],margin,confidences[7:0]);$finish;
 end
endmodule

// Supplement the real CNN path above with exhaustive buffer protocol traffic;
// no CCL/CNN force/stubs. This is the same store used by the actual pipeline.
module tb_preview_store_contract(input wire clk,rst_n,output reg passed=0);
 reg vs=0,vs_d=0,we=0,put=0,wb=0,rb=0;reg [3:0] ws=0,rs=0,packet_count=0,front_count=0,next_count=0;
 reg [9:0] wi=0;reg [4:0] rx=0,ry=0;wire ready,bank,bit_;
 integer epoch=0,packet_epoch=0,front_epoch=0,next_epoch=0,which,s,p,old_count,old_epoch;
 nn_preview_store store(.clk(clk),.rst_n(rst_n),.display_vsync(vs),.write_enable(we),.write_slot(ws),.write_index(wi),.write_bit(wb),.publish(put),
  .writable(ready),.published_bank(bank),.read_bank(rb),.read_slot(rs),.read_x(rx),.read_y(ry),.read_bit(bit_));
 function pattern(input integer e,slot,x,y);
  begin pattern=((x*3+y*5+slot*7+e*11)%17)<8;end
 endfunction
 always @(posedge clk)if(rst_n)begin
  vs_d<=vs;
  if(put && ready)begin packet_count<=next_count;packet_epoch<=next_epoch;end
  if(vs && !vs_d)begin rb<=bank;front_count<=packet_count;front_epoch<=packet_epoch;end
 end
 task check_front(input integer n,e);
  integer k,a,b;
  begin
   if(front_count!=n || front_epoch!=e)$fatal(1,"preview metadata not atomic");
   for(k=0;k<n;k=k+1)for(b=0;b<28;b=b+1)for(a=0;a<28;a=a+1)begin
    @(negedge clk);rs=k;rx=a;ry=b;@(posedge clk);#1;
    if(bit_!==pattern(e,k,a,b))$fatal(1,"preview store slot=%0d xy=%0d,%0d epoch=%0d",k,a,b,e);
   end
  end
 endtask
 initial begin
  wait(rst_n);repeat(3)@(negedge clk);
  for(which=0;which<5;which=which+1)begin
   next_count=which==0 ? 0:which==1 ? 1:which==2 ? 3:which==3 ? 10:0;next_epoch=which+1;
   old_count=front_count;old_epoch=front_epoch;
   if(!ready)$fatal(1,"store did not release previous bank");
   for(s=0;s<next_count;s=s+1)for(p=0;p<784;p=p+1)begin
    @(negedge clk);we=1;ws=s;wi=p;wb=pattern(next_epoch,s,p%28,p/28);
   end
   @(negedge clk);we=0;
   check_front(old_count,old_epoch); // background writes may not touch front
   @(negedge clk);put=1;if(which==2)vs=1; // publish on SAME edge as VS
   @(negedge clk);put=0;vs=0;
   if(ready)$fatal(1,"published buffer was immediately reusable");
   check_front(old_count,old_epoch);
   // Deliberately attempt an illegal post-publication write; hardware blocks it.
   @(negedge clk);we=1;ws=0;wi=0;wb=~pattern(next_epoch,0,0,0);repeat(4)@(negedge clk);we=0;
   if(ready)$fatal(1,"bank released without a new VSYNC");
   @(negedge clk);vs=1;@(negedge clk);vs=0;repeat(2)@(negedge clk);
   if(!ready)$fatal(1,"bank not released after display snapshot");
   check_front(next_count,next_epoch);
  end
  passed=1;$display("PASS preview store 0/1/3/10/0: every pixel, independent slots, prior front retained, write backpressure, simultaneous VS/publish and atomic bank/count epoch");
 end
endmodule
