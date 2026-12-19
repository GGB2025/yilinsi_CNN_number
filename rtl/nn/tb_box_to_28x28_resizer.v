`timescale 1ns/1ps
module tb_box_to_28x28_resizer;
 reg clk=0;always #5 clk=~clk;
 reg rst_n=0,start=0,fs=0,valid=0,ink=0;reg [10:0] x=0,y=0;reg [43:0] box=0;
 reg [4:0] rx=0,ry=0;wire bit_,pbit,busy,done,ready;
 reg mask[0:1048575];reg [7:0] expected[0:783];
 integer f,r,w,h,i,j,k,n,cycles;string name,mask_path,golden_path;
 box_to_28x28_resizer #(.WIDTH(2048),.HEIGHT(2048)) dut(.clk(clk),.rst_n(rst_n),.start(start),.frame_start(fs),.in_valid(valid),.ink(ink),.extra_dilate(1'b1),
  .x(x),.y(y),.box(box),.read_x(rx),.read_y(ry),.preview_x(rx),.preview_y(ry),.read_bit(bit_),.preview_bit(pbit),.busy(busy),.done(done),.valid(ready));
 always @(negedge clk)if(rst_n && ready && dut.write_valid)$fatal(1,"resizer asserted ready before pipeline drained");
 initial begin
  repeat(4)@(negedge clk);rst_n=1;
  f=$fopen("analysis/nn_v2_rtl/resizer/cases.txt","r");if(!f)$fatal(1,"prepare resizer fixtures first");
  for(n=0;n<30;n=n+1)begin
   r=$fscanf(f,"%s %d %d %s %s",name,w,h,mask_path,golden_path);if(r!=5)$fatal(1,"case parse %0d",n);
   $readmemh(mask_path,mask,0,w*h-1);$readmemh(golden_path,expected);
   box={h[10:0],11'd1,w[10:0],11'd1};start=1;@(negedge clk);start=0;
   cycles=0;while(dut.state!=9 && cycles<2000)begin @(negedge clk);cycles=cycles+1;end
   if(cycles>=2000)$fatal(1,"resizer setup timeout %s",name);
   fs=1;@(negedge clk);fs=0;
   for(j=1;j<=h;j=j+1)for(i=1;i<=w;i=i+1)begin valid=1;x=i;y=j;ink=mask[(j-1)*w+i-1];@(negedge clk);end
   valid=0;ink=0;repeat(2)@(negedge clk);
   if(!ready || busy)$fatal(1,"resizer incomplete %s",name);
   for(j=0;j<28;j=j+1)for(i=0;i<28;i=i+1)begin
    rx=i;ry=j;#1;if(bit_!==expected[j*28+i][7] || pbit!==bit_)$fatal(1,"resizer BIT mismatch %s xy=%0d,%0d got=%b expected=%0h",name,i,j,bit_,expected[j*28+i]);
   end
   @(negedge clk);$display("PASS resizer %02d/30 %s %0dx%0d radius=%0d canvas exact",n+1,name,w,h,dut.radius);
  end
  $fclose(f);$display("PASS SUMMARY resizer 30/30; all 23520 canvas bits exact");$finish;
 end
endmodule
