// One raster-clock register, matching the original RGB/HS/VS/DE latency.
// Per-box labels only: pure red 5x7 font at 4x scale on a black background.
module digit_osd_overlay #(parameter WIDTH=1920,HEIGHT=1080,MAX_DIGITS=10,
 parameter ROI_X0=WIDTH/8,ROI_X1=WIDTH*7/8,ROI_Y0=HEIGHT/8,ROI_Y1=HEIGHT*7/8)(
 input wire clk,rst_n,in_hs,in_vs,in_de,input wire [7:0] in_r,in_g,in_b,
 input wire preview_enable,preview_valid,preview_bit,
 input wire [3:0] count,input wire [MAX_DIGITS*4-1:0] digits,
 input wire [MAX_DIGITS*44-1:0] boxes,input wire [MAX_DIGITS*8-1:0] confidences,
 output wire [4:0] preview_x,preview_y,
 output reg out_hs,out_vs,out_de,output reg [7:0] out_r,out_g,out_b
);
 `include "nn_glyph.vh"
 localparam LABEL_W=120,LABEL_H=28;
 reg vs_d;reg [10:0] x,y;
 reg [3:0] snap_count;reg [MAX_DIGITS*4-1:0] snap_digits;
 reg [MAX_DIGITS*44-1:0] snap_boxes;reg [MAX_DIGITS*8-1:0] snap_conf;
 wire [10:0] label_x[0:MAX_DIGITS-1],label_y[0:MAX_DIGITS-1];
 function [10:0] place_x(input [43:0] box_);
  begin place_x=box_[10:0]>WIDTH-LABEL_W ? WIDTH-LABEL_W:box_[10:0];end
 endfunction
 for(genvar label=0;label<MAX_DIGITS;label=label+1)begin: label_position_register
  reg [10:0] left_,top_;
  always @(posedge clk or negedge rst_n)begin
   if(!rst_n)begin left_<=0;top_<=0;end
   else if(in_vs && !vs_d)begin left_<=place_x(boxes[label*44 +:44]);top_<=place_y(boxes[label*44 +:44]);end
  end
  assign label_x[label]=left_;assign label_y[label]=top_;
 end
 function [10:0] place_y(input [43:0] box_);
  reg [11:0] below;
  begin
   below={1'b0,box_[43:33]}+12'd4;
   place_y=box_[32:22]>=ROI_Y0+LABEL_H+4 ? box_[32:22]-LABEL_H-4:
     below+LABEL_H>HEIGHT ? HEIGHT-LABEL_H:below[10:0];
  end
 endfunction
 wire in_preview=x>=WIDTH-128 && x<WIDTH-16 && y>=16 && y<128;
 assign preview_x=in_preview ? (x-(WIDTH-128))>>2:5'd0;
 assign preview_y=in_preview ? (y-11'd16)>>2:5'd0;
 reg [23:0] pixel;reg [43:0] bb;reg [3:0] dig;reg [7:0] conf,character;
 reg [4:0] glyph;reg hit;reg [10:0] dx,dy,glyph_dx;reg [2:0] gx,gy;integer i,j;
 always @*begin
  pixel={in_r,in_g,in_b};bb=0;dig=15;conf=8'hff;character=32;glyph=0;hit=0;dx=0;dy=0;glyph_dx=0;gx=0;gy=0;
  if(((x==ROI_X0 || x==ROI_X1-1) && y>=ROI_Y0 && y<ROI_Y1) ||
     ((y==ROI_Y0 || y==ROI_Y1-1) && x>=ROI_X0 && x<ROI_X1))pixel=24'h00c8e8;
  for(i=0;i<MAX_DIGITS;i=i+1)if(i<snap_count)begin
   bb=snap_boxes[i*44 +:44];
   if((((x==bb[10:0] || x==bb[21:11]) && y>=bb[32:22] && y<=bb[43:33])) ||
      ((y==bb[32:22] || y==bb[43:33]) && x>=bb[10:0] && x<=bb[21:11]))pixel=24'hff0000;
   if(x>=label_x[i] && x<label_x[i]+LABEL_W && y>=label_y[i] && y<label_y[i]+LABEL_H)begin
    hit=1;dx=x-label_x[i];dy=y-label_y[i];dig=snap_digits[i*4 +:4];conf=snap_conf[i*8 +:8];
   end
  end
  if(hit)begin
   pixel=24'h000000;gy=dy[4:2];
   if(dx<24)begin character=dig<=9 && conf!=8'hff ? 8'd48+{4'd0,dig}:8'd45;glyph_dx=dx;end
   else if(dx<48)begin character=32;glyph_dx=dx-11'd24;end
   else if(dx<72)begin character=conf!=8'hff ? 8'd48+{4'd0,conf[7:4]}:8'd45;glyph_dx=dx-11'd48;end
   else if(dx<96)begin character=conf!=8'hff ? 8'd48+{4'd0,conf[3:0]}:8'd45;glyph_dx=dx-11'd72;end
   else begin character=37;glyph_dx=dx-11'd96;end
   gx=glyph_dx[4:2];glyph=nn_glyph(character,gy);
   if(gx<5 && glyph[4-gx])pixel=24'hff0000;
  end
  if(preview_enable)begin
   if(x>=WIDTH-130 && x<WIDTH-14 && y>=14 && y<130)pixel=24'h00c8e8;
   if(in_preview)pixel=preview_valid && preview_bit ? 24'hffffff:24'h000000;
  end
 end
 always @(posedge clk or negedge rst_n)begin
  if(!rst_n)begin
   x<=0;y<=0;vs_d<=0;out_hs<=0;out_vs<=0;out_de<=0;out_r<=0;out_g<=0;out_b<=0;
   snap_count<=0;snap_digits<=0;snap_boxes<=0;snap_conf<=0;
  end else begin
   vs_d<=in_vs;
   if(in_vs && !vs_d)begin
    x<=0;y<=0;snap_count<=count;snap_digits<=digits;snap_boxes<=boxes;snap_conf<=confidences;
   end else if(in_de)begin if(x==WIDTH-1)begin x<=0;y<=y+1'b1;end else x<=x+1'b1;end
   out_hs<=in_hs;out_vs<=in_vs;out_de<=in_de;{out_r,out_g,out_b}<=in_de ? pixel:24'd0;
  end
 end
endmodule
