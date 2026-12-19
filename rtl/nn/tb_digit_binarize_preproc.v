`timescale 1ns/1ps
module tb_digit_binarize_preproc;
 localparam W=80,H=74,HB=64;
 reg clk=0;always #5 clk=~clk;
 reg rst_n=0,vs=0,de=0;reg [23:0] rgb=0;reg [5:0] offset=12;
 wire fs,valid,bit_,fault;wire [10:0] x,y;
 reg [23:0] pixels[0:W*H*3-1];reg expected[0:W*H*3-1];
 integer i,j,k,f,seen=0;
 wire fs_roi,valid_roi,bit_roi,fault_roi;wire [10:0] x_roi,y_roi;
 reg expected_roi[0:64*62*3-1];integer seen_roi=0;
 digit_binarize_preproc #(.WIDTH(W),.HEIGHT(H),.ROI_X0(8),.ROI_X1(72),.ROI_Y0(6),.ROI_Y1(68)) roi_dut(
  .clk(clk),.rst_n(rst_n),.in_vs(vs),.in_de(de),.r(rgb[23:16]),.g(rgb[15:8]),.b(rgb[7:0]),.offset(offset),
  .frame_start(fs_roi),.out_valid(valid_roi),.digit_ink(bit_roi),.x(x_roi),.y(y_roi),.fault(fault_roi));
 always @(posedge clk)if(rst_n && valid_roi)begin
  if(x_roi!==8+(seen_roi%(64*62))%64 || y_roi!==6+(seen_roi%(64*62))/64 || bit_roi!==expected_roi[seen_roi])$fatal(1,"offset ROI mismatch at %0d %0d,%0d",seen_roi,x_roi,y_roi);
  if(fs_roi!==((seen_roi%(64*62))==0))$fatal(1,"ROI frame_start mismatch");
  seen_roi=seen_roi+1;
 end
 digit_binarize_preproc #(.WIDTH(W),.HEIGHT(H),.ROI_X0(0),.ROI_X1(W),.ROI_Y0(0),.ROI_Y1(H)) dut(
  .clk(clk),.rst_n(rst_n),.in_vs(vs),.in_de(de),.r(rgb[23:16]),.g(rgb[15:8]),.b(rgb[7:0]),.offset(offset),
  .frame_start(fs),.out_valid(valid),.digit_ink(bit_),.x(x),.y(y),.fault(fault));
 always @(posedge clk)if(rst_n && valid)begin
  if(x!==(seen%(W*H))%W || y!==(seen%(W*H))/W)$fatal(1,"preproc coordinate got %0d,%0d at %0d",x,y,seen);
  if(bit_!==expected[seen])$fatal(1,"preproc bit mismatch frame=%0d x=%0d y=%0d got=%b exp=%b",seen/(W*H),x,y,bit_,expected[seen]);
  seen=seen+1;
 end
 initial begin
  $readmemh("analysis/nn_v2_rtl/preproc_rgb.mem",pixels);$readmemh("analysis/nn_v2_rtl/preproc_expected.mem",expected);
  $readmemh("analysis/nn_v2_rtl/preproc_roi_expected.mem",expected_roi);
  repeat(4)@(negedge clk);rst_n=1;
  for(f=0;f<3;f=f+1)begin
   vs=1;offset=f==0 ? 12:f==1 ? 8:16;repeat(4*(W+HB))@(negedge clk);
   vs=0;repeat(18*(W+HB))@(negedge clk);
   for(j=0;j<H;j=j+1)begin
    for(i=0;i<W;i=i+1)begin de=1;rgb=pixels[f*W*H+j*W+i];@(negedge clk);end
    de=0;repeat(HB)@(negedge clk);
   end
   repeat(20*(W+HB))@(negedge clk);
  end
  repeat(80*(W+HB))@(negedge clk);
  if(seen!=3*W*H || fault || seen_roi!=3*64*62 || fault_roi)$fatal(1,"preproc incomplete/fault seen=%0d/%0d fault=%b/%b",seen,seen_roi,fault,fault_roi);
  $display("PASS preproc 3/3 frames, %0d+%0d pixels exact: RGB gray, previous-frame32 means + exact bilinear, partial edge tiles, offset ROI/global coords, first-frame default, close+dilate, frame threshold atomic",seen,seen_roi);$finish;
 end
endmodule
