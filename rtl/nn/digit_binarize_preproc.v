// 32x32 ROI tiles. Previous-frame exact means, center-based bilinear smoothing.
// Four parity-interleaved sync RAMs provide four neighbors with one read each.
// The first frame uses DEFAULT_BG. No grayscale line history or DSPs.
// RGB gray=(R+2G+B)>>2, gray+C<bg, zero-border CLOSE then DILATE in the ROI.
module digit_binarize_preproc #(
 parameter WIDTH=1920,HEIGHT=1080,
 parameter ROI_X0=WIDTH/8,ROI_X1=WIDTH*7/8,ROI_Y0=HEIGHT/8,ROI_Y1=HEIGHT*7/8,
 parameter DEFAULT_BG=160
)(
 input wire clk,rst_n,in_vs,in_de,input wire [7:0] r,g,b,input wire [5:0] offset,
 output wire frame_start,out_valid,digit_ink,output wire [10:0] x,y,output wire fault
);
 localparam RW=ROI_X1-ROI_X0,RH=ROI_Y1-ROI_Y0;
 localparam NX=(RW+31)/32,NY=(RH+31)/32,HX=(NX+1)/2,HY=(NY+1)/2,NB=HX*HY;
 localparam AW=NB>1 ? $clog2(NB*2):1,CW=NX>1 ? $clog2(NX):1;
 localparam LAST_W=RW-(NX-1)*32,LAST_H=RH-(NY-1)*32;
 wire [9:0] gray_sum={2'd0,r}+{1'd0,g,1'b0}+{2'd0,b};
 wire [7:0] gray=gray_sum[9:2];
 reg vs_d;reg [10:0] raw_x,raw_y;reg [5:0] active_offset;
 wire [10:0] rx=raw_x-ROI_X0,ry=raw_y-ROI_Y0;
 wire sample=in_de && raw_x>=ROI_X0 && raw_x<ROI_X1 && raw_y>=ROI_Y0 && raw_y<ROI_Y1;
 wire [CW-1:0] col=rx>>5;
 wire end_col=rx[4:0]==31 || rx==RW-1;
 wire end_row=ry[4:0]==31 || ry==RH-1;
 reg read_bank,history_valid,frame_complete,input_fault;
 function [AW-1:0] bank_index(input [10:0] row_,col_);
  reg [AW-1:0] result_;integer k;
  begin result_=col_>>1;for(k=0;k<11;k=k+1)if((HX>>k)&1)result_=result_+((row_>>1)<<k);bank_index=result_;end
 endfunction
 wire [10:0] ix=(rx+11'd16)>>5,iy=(ry+11'd16)>>5;
 wire [10:0] xl=ix==0 ? 11'd0:ix-1'b1,xr=ix>=NX ? NX-1:ix;
 wire [10:0] yt=iy==0 ? 11'd0:iy-1'b1,yb=iy>=NY ? NY-1:iy;
 wire [10:0] even_x=!xl[0] ? xl:xr,odd_x=xl[0] ? xl:xr;
 wire [10:0] even_y=!yt[0] ? yt:yb,odd_y=yt[0] ? yt:yb;
 reg bg_we;reg [AW-1:0] bg_wa;reg [7:0] bg_wd;reg [1:0] bg_select;
 wire [31:0] neighbors;
 for(genvar bank=0;bank<4;bank=bank+1)begin: background_bank
  (* ram_style="block" *) reg [7:0] means[0:(1<<AW)-1];reg [7:0] q;
  wire [AW-1:0] ra=bank_index(bank<2 ? even_y:odd_y,bank%2==0 ? even_x:odd_x)+(read_bank ? NB:0);
  always @(posedge clk)q<=means[ra];
  always @(posedge clk)if(bg_we && bg_select==bank)means[bg_wa]<=bg_wd;
  assign neighbors[bank*8 +:8]=q;
 end
 // A segment sum in a register; one synchronous column sum per 32 rows.
 (* ram_style="block" *) reg [17:0] column_sums[0:(1<<CW)-1];
 reg [17:0] column_q;reg [13:0] row_sum;
 wire [13:0] row_total=rx[4:0]==0 ? {6'd0,gray}:row_sum+{6'd0,gray};
 wire [17:0] tile_total=(ry[4:0]==0 ? 18'd0:column_q)+{4'd0,row_total};
 always @(posedge clk)column_q<=column_sums[col];
 always @(posedge clk)if(sample && end_col)column_sums[col]<=tile_total;
 // Exact mean including partial edge tiles. Eight compare/subtract steps;
 // no divider or multiplier/DSP. At least LAST_W clocks between tiles.
 wire [12:0] tile_area=rx>=((NX-1)*32) ?
  (ry>=((NY-1)*32) ? LAST_W*LAST_H:LAST_W*32):
  (ry>=((NY-1)*32) ? 32*LAST_H:1024);
 reg div_busy,div_last;reg [2:0] div_bit;reg [20:0] remainder;
 reg [12:0] area;reg [7:0] mean_value;reg [AW-1:0] mean_address;
 reg [1:0] mean_select;
 wire [20:0] trial={8'd0,area}<<div_bit;
 wire take_bit=remainder>=trial;
 wire [7:0] mean_next=mean_value | (take_bit ? (8'd1<<div_bit):8'd0);
 // Bilinear products are explicit shift/add, not '*' operators. Preserve the
 // full horizontal fractions; floor only once after the vertical interpolation.
 function [12:0] mul8x5(input [7:0] a,input [4:0] b_);
  reg [12:0] z;integer k;
  begin z=0;for(k=0;k<5;k=k+1)if(b_[k])z=z+({5'd0,a}<<k);mul8x5=z;end
 endfunction
 function [17:0] mul13x5(input [12:0] a,input [4:0] b_);
  reg [17:0] z;integer k;
  begin z=0;for(k=0;k<5;k=k+1)if(b_[k])z=z+({5'd0,a}<<k);mul13x5=z;end
 endfunction
 reg v1,v2,binary_valid,binary_bit;reg [7:0] g1,g2;reg [10:0] x1,y1,x2,y2,bx,by;
 reg [4:0] fx1,fy1,fy2;reg lx1,rx1,ty1,by1;reg [12:0] top2,bottom2;
 wire [7:0] p00=neighbors[{ty1,lx1}*8 +:8],p01=neighbors[{ty1,rx1}*8 +:8];
 wire [7:0] p10=neighbors[{by1,lx1}*8 +:8],p11=neighbors[{by1,rx1}*8 +:8];
 wire [17:0] smoothed={top2,5'd0}-mul13x5(top2,fy2)+mul13x5(bottom2,fy2);
 wire [8:0] background=history_valid ? {1'b0,smoothed[17:10]}:DEFAULT_BG;
 always @(posedge clk or negedge rst_n)begin
  if(!rst_n)begin
   vs_d<=0;raw_x<=0;raw_y<=0;active_offset<=12;read_bank<=0;history_valid<=0;frame_complete<=0;input_fault<=0;
   row_sum<=0;div_busy<=0;div_last<=0;div_bit<=0;remainder<=0;area<=0;mean_value<=0;mean_address<=0;
   bg_we<=0;bg_wa<=0;bg_wd<=0;bg_select<=0;mean_select<=0;v1<=0;v2<=0;g1<=0;g2<=0;x1<=0;y1<=0;x2<=0;y2<=0;binary_valid<=0;binary_bit<=0;bx<=0;by<=0;
   fx1<=0;fy1<=0;fy2<=0;lx1<=0;rx1<=0;ty1<=0;by1<=0;top2<=0;bottom2<=0;
  end else begin
   vs_d<=in_vs;bg_we<=0;v1<=sample;v2<=v1;binary_valid<=v2;
   if(in_vs && !vs_d)begin
    raw_x<=0;raw_y<=0;active_offset<=offset>=4 && offset<=24 ? offset:6'd12;
    if(frame_complete)begin read_bank<=~read_bank;history_valid<=1;end
    frame_complete<=0;if(div_busy)input_fault<=1;
   end else if(in_de)begin
    if(raw_x==WIDTH-1)begin raw_x<=0;raw_y<=raw_y+1'b1;end else raw_x<=raw_x+1'b1;
   end
   if(sample)begin
    g1<=gray;x1<=rx;y1<=ry;row_sum<=row_total;
    fx1<=rx[4:0]+5'd16;fy1<=ry[4:0]+5'd16;lx1<=xl[0];rx1<=xr[0];ty1<=yt[0];by1<=yb[0];
    if(end_col && end_row)begin
     if(div_busy)input_fault<=1;
     div_busy<=1;div_bit<=7;remainder<={3'd0,tile_total};area<=tile_area;mean_value<=0;
     mean_address<=bank_index(ry>>5,rx>>5)+(!read_bank ? NB:0);mean_select<={ry[5],rx[5]};div_last<=rx==RW-1 && ry==RH-1;
    end
   end
   if(div_busy)begin
    if(take_bit)remainder<=remainder-trial;
    mean_value<=mean_next;
    if(div_bit==0)begin
     div_busy<=0;bg_we<=1;bg_wa<=mean_address;bg_wd<=mean_next;bg_select<=mean_select;
     if(div_last)frame_complete<=1;
    end else div_bit<=div_bit-1'b1;
   end
   if(v1)begin
    g2<=g1;x2<=x1;y2<=y1;fy2<=fy1;
    top2<={p00,5'd0}-mul8x5(p00,fx1)+mul8x5(p01,fx1);
    bottom2<={p10,5'd0}-mul8x5(p10,fx1)+mul8x5(p11,fx1);
   end
   if(v2)begin bx<=x2;by<=y2;binary_bit<=({1'b0,g2}+{3'd0,active_offset})<background;end
  end
 end
 wire vd,ve,b_d,b_e,fd,fe,ff;wire [10:0] xd,yd,xe,ye,xf,yf;
 nn_binary_morph3 #(.WIDTH(RW),.HEIGHT(RH)) dilate_close(.clk(clk),.rst_n(rst_n),.in_valid(binary_valid),.in_bit(binary_bit),.in_x(bx),.in_y(by),.out_valid(vd),.out_bit(b_d),.out_x(xd),.out_y(yd),.fault(fd));
 nn_binary_morph3 #(.WIDTH(RW),.HEIGHT(RH),.ERODE(1)) erode_close(.clk(clk),.rst_n(rst_n),.in_valid(vd),.in_bit(b_d),.in_x(xd),.in_y(yd),.out_valid(ve),.out_bit(b_e),.out_x(xe),.out_y(ye),.fault(fe));
 nn_binary_morph3 #(.WIDTH(RW),.HEIGHT(RH)) dilate_final(.clk(clk),.rst_n(rst_n),.in_valid(ve),.in_bit(b_e),.in_x(xe),.in_y(ye),.out_valid(out_valid),.out_bit(digit_ink),.out_x(xf),.out_y(yf),.fault(ff));
 assign x=xf+ROI_X0;assign y=yf+ROI_Y0;
 assign frame_start=out_valid && xf==0 && yf==0;
 assign fault=input_fault || fd || fe || ff;
endmodule
