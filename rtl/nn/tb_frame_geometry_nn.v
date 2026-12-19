`timescale 1ns/1ps
module tb_frame_geometry_nn;
 reg clk=0;always #5 clk=~clk;
 reg rst_n=0,vs=1,de=0;wire [23:0] count;wire stable,negative;wire [31:0] length;
 integer f,x,y;
 frame_info_det #(.I_VID_WIDTH(32),.AXI_DDR_WIDTH(128),.FIXED_FRAME_PIXELS(0)) dut(
  .clk(clk),.rst_n(rst_n),.i_vs(vs),.i_hs(1'b1),.i_de(de),.frame_cnt_o(count),.frame_stable(stable),.negtive_sync(negative),.ddr_frame_len(length));
 task frame(input integer short_);
  integer yy,xx;
  begin
   vs=1;repeat(8)@(negedge clk);vs=0;repeat(8)@(negedge clk);
   for(yy=0;yy<(short_ ? 7:8);yy=yy+1)begin
    for(xx=0;xx<32;xx=xx+1)begin de=1;@(negedge clk);end
    de=0;repeat(8)@(negedge clk);
   end
   vs=1;repeat(12)@(negedge clk);
  end
 endtask
 initial begin
  repeat(4)@(negedge clk);rst_n=1;
  for(f=0;f<5;f=f+1)frame(0);
  if(count!=256 || length!=64 || !stable)$fatal(1,"native measured geometry count=%0d words=%0d stable=%b",count,length,stable);
  frame(1);if(stable)$fatal(1,"short frame not invalidated");
  for(f=0;f<5;f=f+1)frame(0);
  if(!stable || length!=64)$fatal(1,"native geometry did not recover");
  $display("PASS frame-buffer SMALL_TILES=0 geometry: 3 stable frames, measured RAW32/AXI128 length, short-frame rejection/recovery");$finish;
 end
endmodule
