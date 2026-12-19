// Exact unsigned floor(n/d) for the resizer's 0<=n<65536, 1<=d<=2048,
// using Q24 reciprocal ROM plus one correction (n/2^24 <1).
// A SINGLE registered 32x25 multiplier is time-shared for n*recip and q*d.
module nn_reciprocal(input wire clk,rst_n,start,input wire [31:0] numerator,input wire [11:0] denominator,
 output reg done,output wire busy,output reg [31:0] quotient);
 (* ram_style="block" *) reg [24:0] rom[0:2048];initial $readmemh("rtl/nn/reciprocal_q24.mem",rom);
 reg [24:0] rom_q;
 always @(posedge clk)rom_q<=rom[denominator<=2048 ? denominator:12'd0];
 reg [2:0] state;reg [31:0] n,q,a;reg [11:0] d;reg [24:0] b;reg [56:0] product;
 assign busy=state!=0;
 always @(posedge clk or negedge rst_n)begin
  if(!rst_n)begin state<=0;n<=0;d<=0;q<=0;a<=0;b<=0;product<=0;done<=0;quotient<=0;end
  else begin
   done<=0;
   case(state)
    0:if(start)begin n<=numerator;d<=denominator;a<=numerator;state<=5;end
    5:begin b<=rom_q;state<=1;end
    1:begin product<=a*b;state<=2;end
    2:begin q<=product[55:24];a<=product[55:24];b<={13'd0,d};state<=3;end
    3:begin product<=a*b;state<=4;end
    4:begin quotient<=d==0 || d>2048 ? 32'd0:product[31:0]+{20'd0,d}<=n ? q+1'b1:q;done<=1;state<=0;end
    default:state<=0;
   endcase
  end
 end
endmodule
