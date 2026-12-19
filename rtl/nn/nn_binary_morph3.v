// Centered 3x3 binary morphology, constant-zero image borders.
// Two line RAMs; right/bottom zero padding is emitted during blanking.
module nn_binary_morph3 #(parameter WIDTH=1920,HEIGHT=1080,ERODE=0)(
 input wire clk,rst_n,in_valid,in_bit,input wire [10:0] in_x,in_y,
 output reg out_valid,out_bit,output reg [10:0] out_x,out_y,output reg fault
);
 (* ram_style="block" *) reg line1[0:WIDTH-1],line2[0:WIDTH-1];
 reg line1_q,line2_q;
 reg flushing;reg [10:0] fx;reg [2:0] gap;
 reg right_pending;reg [10:0] right_y;
 wire bottom=flushing && gap==0;
 wire step=in_valid || right_pending || bottom;
 wire [11:0] sx=in_valid ? {1'b0,in_x}:right_pending ? WIDTH:{1'b0,fx};
 wire [11:0] sy=in_valid ? {1'b0,in_y}:right_pending ? {1'b0,right_y}:HEIGHT;
 wire bit0=in_valid ? in_bit:1'b0;
 reg p_valid,p_bit;reg [11:0] px,py;
 wire top=px==WIDTH ? 1'b0:(py[0] ? line2_q:line1_q);
 wire middle=px==WIDTH ? 1'b0:(py[0] ? line1_q:line2_q);
 reg t1,t2,m1,m2,b1,b2;
 wire ta=py<2 ? 1'b0:top,ma=py<1 ? 1'b0:middle;
 wire lt=px==0 ? 1'b0:t1,llt=px<2 ? 1'b0:t2;
 wire lm=px==0 ? 1'b0:m1,llm=px<2 ? 1'b0:m2;
 wire lb=px==0 ? 1'b0:b1,llb=px<2 ? 1'b0:b2;
 wire value=ERODE ? (ta&lt&llt&ma&lm&llm&p_bit&lb&llb):(ta|lt|llt|ma|lm|llm|p_bit|lb|llb);
 wire [10:0] ra=sx<WIDTH ? sx[10:0]:11'd0;
 always @(posedge clk)line1_q<=line1[ra];
 always @(posedge clk)line2_q<=line2[ra];
 always @(posedge clk)if(step && sx<WIDTH && !sy[0])line1[ra]<=bit0;
 always @(posedge clk)if(step && sx<WIDTH && sy[0])line2[ra]<=bit0;
 always @(posedge clk or negedge rst_n)begin
  if(!rst_n)begin flushing<=0;fx<=0;gap<=0;right_pending<=0;right_y<=0;p_valid<=0;p_bit<=0;px<=0;py<=0;t1<=0;t2<=0;m1<=0;m2<=0;b1<=0;b2<=0;out_valid<=0;out_bit<=0;out_x<=0;out_y<=0;fault<=0;end
  else begin
   out_valid<=0;p_valid<=step;
   if(in_valid && (flushing || right_pending))fault<=1;
   if(step)begin px<=sx;py<=sy;p_bit<=bit0;end
   if(in_valid && in_x==WIDTH-1)begin right_pending<=1;right_y<=in_y;end
   else if(right_pending)right_pending<=0;
   if(in_valid && in_x==WIDTH-1 && in_y==HEIGHT-1)begin flushing<=1;fx<=0;gap<=4;end
   else if(flushing)begin
    if(gap!=0)gap<=gap-1'b1;
    else if(fx==WIDTH)begin flushing<=0;fx<=0;end
    else fx<=fx+1'b1;
   end
   if(p_valid)begin
    t2<=lt;t1<=ta;m2<=lm;m1<=ma;b2<=lb;b1<=p_bit;
    if(px>=1 && py>=1 && px<=WIDTH && py<=HEIGHT)begin
     out_valid<=1;out_bit<=value;out_x<=px[10:0]-1'b1;out_y<=py[10:0]-1'b1;
    end
   end
  end
 end
endmodule
