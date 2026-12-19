// Independent 1920x1080 menu raster, RGB888 x2 at the proven panel clock.
module menu_video #(
 parameter H_ACTIVE=1920,V_ACTIVE=1080,MAX_DIGITS=10,
 parameter H_SYNC=4,H_BACK=88,H_FRONT=120,V_SYNC=2,V_BACK=20,V_FRONT=20
)(
 input wire clk,rst_n,input wire [2:0] cursor,input wire [1:0] recognition_mode,
 input wire [5:0] threshold_offset,input wire preview_enable,
 input wire [3:0] status,count,input wire [MAX_DIGITS*4-1:0] digits,input wire busy,
 output reg hs,vs,de,output reg [47:0] rgb_pair
);
 `include "nn_glyph.vh"
 localparam H_TOTAL=(H_ACTIVE+H_SYNC+H_BACK+H_FRONT)/2,H_START=(H_SYNC+H_BACK)/2;
 localparam V_TOTAL=V_ACTIVE+V_SYNC+V_BACK+V_FRONT;
 reg [11:0] hc,vc;
 reg [2:0] show_cursor;reg [1:0] show_mode;reg [5:0] show_offset;reg show_preview,show_busy;
 reg [3:0] show_status,show_count;reg [MAX_DIGITS*4-1:0] show_digits;
 wire active=hc>=H_START && hc<H_START+H_ACTIVE/2 && vc>=V_SYNC+V_BACK && vc<V_SYNC+V_BACK+V_ACTIVE;
 wire [11:0] px=(hc-H_START)<<1,py=vc-(V_SYNC+V_BACK);
 reg [3:0] row;reg row_active;reg [11:0] text_y;
 reg [255:0] text;reg [7:0] ch;reg [23:0] color;
 wire [5:0] char_index=(px-12'd160)>>6;
 wire [2:0] font_x=(px-12'd160)>>3,font_y=(py-text_y)>>3;
 reg [4:0] glyph;integer i;
 always @*begin
  row=0;row_active=0;text_y=64;text="HANDWRITTEN DIGITS              ";color=24'h10243a;
  for(i=0;i<7;i=i+1)if(py>=200+i*100 && py<280+i*100)begin row=i;row_active=1;text_y=200+i*100;end
  if(row_active)begin
   color=row<5 && row[2:0]==show_cursor ? 24'h137f91:24'h192a42;
   case(row)
    0:text=show_mode==0 ? "MODE: CONTINUOUS AUTO           ":show_mode==1 ? "MODE: KEY SINGLE                ":"MODE: OFF                       ";
    1:text="THRESHOLD + :                   ";
    2:text="THRESHOLD - :                   ";
    3:text=show_preview ? "INPUT PREVIEW: ON               ":"INPUT PREVIEW: OFF              ";
    4:text="RUN SINGLE SCAN                 ";
    5:begin
     if(show_mode==2)text="STATUS: OFF                     ";
     else if(show_busy)text="STATUS: SCANNING                ";
     else case(show_status)
      2:text="STATUS: READY                   ";3:text="STATUS: NO DIGIT                ";
      4:text="STATUS: REGION OVERFLOW         ";5:text="STATUS: PREPROCESS ERROR        ";
      6:text="STATUS: UNCONFIRMED             ";default:text="STATUS: WAITING                 ";
     endcase
    end
    6:text="RESULTS:                        ";
    default:text="                                ";
   endcase
  end else if(py>=960 && py<1016)begin text_y=960;text="SW2 SELECT / SW3 CHANGE         ";end
  ch=text[255-char_index*8 -:8];
  if(row_active && (row==1 || row==2))begin
   if(char_index==14)ch=show_offset>=20 ? "2":show_offset>=10 ? "1":"0";
   if(char_index==15)ch=8'd48+(show_offset>=20 ? show_offset-6'd20:show_offset>=10 ? show_offset-6'd10:show_offset);
  end
  if(row_active && row==6 && char_index>=9 && char_index<9+MAX_DIGITS)begin
   if(char_index-9<show_count)ch=show_digits[(char_index-9)*4 +:4]<=9 ? 8'd48+{4'd0,show_digits[(char_index-9)*4 +:4]}:"-";
   else ch=" ";
  end
  glyph=nn_glyph(ch,font_y);
  if(px>=160 && px<1824 && (row_active || (py>=64 && py<120) || (py>=960 && py<1016)) &&
     py>=text_y && py<text_y+56 && font_x<5 && glyph[4-font_x])color=24'hffffff;
  if(px<128 || px>=1792)color=24'h0b1220;
 end
 reg hs_d,vs_d,de_d;reg [23:0] color_d;
 always @(posedge clk or negedge rst_n)begin
  if(!rst_n)begin hc<=0;vc<=0;show_cursor<=0;show_mode<=0;show_offset<=12;show_preview<=1;show_busy<=0;show_status<=0;show_count<=0;show_digits<=0;hs_d<=0;vs_d<=0;de_d<=0;color_d<=0;hs<=0;vs<=0;de<=0;rgb_pair<=0;end
  else begin
   if(hc==H_TOTAL-1)begin hc<=0;vc<=vc==V_TOTAL-1 ? 12'd0:vc+1'b1;end else hc<=hc+1'b1;
   if(hc==0 && vc==0)begin show_cursor<=cursor;show_mode<=recognition_mode;show_offset<=threshold_offset;show_preview<=preview_enable;show_busy<=busy;show_status<=status;show_count<=count;show_digits<=digits;end
   hs_d<=hc<H_SYNC/2;vs_d<=vc<V_SYNC;de_d<=active;color_d<=color;
   hs<=hs_d;vs<=vs_d;de<=de_d;rgb_pair<=de_d ? {color_d,color_d}:48'd0;
  end
 end
endmodule
