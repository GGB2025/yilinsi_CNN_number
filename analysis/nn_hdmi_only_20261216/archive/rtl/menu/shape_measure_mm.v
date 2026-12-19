`ifndef SHAPE_MEASURE_MM_V
`define SHAPE_MEASURE_MM_V
// Calibrated planar measurements in tenths of mm / tenths of square mm.
// Shared exact integer multiplier/divider; pi=355/113. Inputs stay in pixels.
module shape_measure_mm #(parameter REF_MM=25,REF_PX=444)(
 input wire clk,rst_n,start,input wire [11:0] radius_px,length_px,width_px,
 output reg busy,done,
 output reg [23:0] radius_mm10,circle_area_mm10,circle_perimeter_mm10,
 output reg [23:0] length_mm10,width_mm10,rectangle_area_mm10,rectangle_perimeter_mm10
);
 localparam [47:0] LINE_FACTOR=48'd10*REF_MM;
 localparam [47:0] CIRCLE_AREA_FACTOR=48'd355*10*REF_MM*REF_MM;
 localparam [47:0] CIRCLE_PERIM_FACTOR=48'd710*10*REF_MM;
 localparam [47:0] RECT_AREA_FACTOR=48'd10*REF_MM*REF_MM;
 localparam [31:0] LINE_DIVISOR=REF_PX;
 localparam [31:0] CIRCLE_AREA_DIVISOR=64'd113*REF_PX*REF_PX;
 localparam [31:0] CIRCLE_PERIM_DIVISOR=64'd113*REF_PX;
 localparam [31:0] RECT_AREA_DIVISOR=64'd1*REF_PX*REF_PX;
 localparam IDLE=0,LOAD=1,MULTIPLY=2,DIV_INIT=3,DIVIDE=4,SAVE=5;
 reg [2:0] state,metric;reg [5:0] count;
 reg [11:0] r,l,w;
 wire [23:0] radius_squared=r*r,rectangle_product=l*w;
 reg [23:0] operand,quotient;
 reg [47:0] product,multiplicand,dividend;
 reg [31:0] divisor,remainder;
 wire [47:0] next_product=product+(operand[0] ? multiplicand:48'd0);
 wire [32:0] trial={remainder,dividend[47]};
 wire quotient_bit=trial>={1'b0,divisor};
 wire [32:0] reduced=quotient_bit ? trial-{1'b0,divisor}:trial;
 always @(posedge clk or negedge rst_n)begin
  if(!rst_n)begin
   state<=IDLE;metric<=0;count<=0;busy<=0;done<=0;r<=0;l<=0;w<=0;
   operand<=0;quotient<=0;product<=0;multiplicand<=0;dividend<=0;divisor<=1;remainder<=0;
   radius_mm10<=0;circle_area_mm10<=0;circle_perimeter_mm10<=0;
   length_mm10<=0;width_mm10<=0;rectangle_area_mm10<=0;rectangle_perimeter_mm10<=0;
  end else begin
   done<=0;
   case(state)
    IDLE:if(start)begin r<=radius_px;l<=length_px;w<=width_px;metric<=0;busy<=1;state<=LOAD;end
    LOAD:begin
     product<=0;count<=0;state<=MULTIPLY;
     case(metric)
      0:begin operand<={12'd0,r};multiplicand<=LINE_FACTOR;divisor<=LINE_DIVISOR;end
      1:begin operand<=radius_squared;multiplicand<=CIRCLE_AREA_FACTOR;divisor<=CIRCLE_AREA_DIVISOR;end
      2:begin operand<={12'd0,r};multiplicand<=CIRCLE_PERIM_FACTOR;divisor<=CIRCLE_PERIM_DIVISOR;end
      3:begin operand<={12'd0,l};multiplicand<=LINE_FACTOR;divisor<=LINE_DIVISOR;end
      4:begin operand<={12'd0,w};multiplicand<=LINE_FACTOR;divisor<=LINE_DIVISOR;end
      5:begin operand<=rectangle_product;multiplicand<=RECT_AREA_FACTOR;divisor<=RECT_AREA_DIVISOR;end
      default:begin operand<=({12'd0,l}+{12'd0,w})<<1;multiplicand<=LINE_FACTOR;divisor<=LINE_DIVISOR;end
     endcase
    end
    MULTIPLY:begin
     product<=next_product;operand<=operand>>1;multiplicand<=multiplicand<<1;
     if(count==23)state<=DIV_INIT;else count<=count+1'b1;
    end
    DIV_INIT:begin dividend<=product+{17'd0,divisor[31:1]};quotient<=0;remainder<=0;count<=47;state<=DIVIDE;end
    DIVIDE:begin
     dividend<=dividend<<1;remainder<=reduced[31:0];quotient<={quotient[22:0],quotient_bit};
     if(count==0)state<=SAVE;else count<=count-1'b1;
    end
    SAVE:begin
     case(metric)
      0:radius_mm10<=quotient;1:circle_area_mm10<=quotient;2:circle_perimeter_mm10<=quotient;
      3:length_mm10<=quotient;4:width_mm10<=quotient;5:rectangle_area_mm10<=quotient;
      default:rectangle_perimeter_mm10<=quotient;
     endcase
     if(metric==6)begin busy<=0;done<=1;state<=IDLE;end
     else begin metric<=metric+1'b1;state<=LOAD;end
    end
    default:begin busy<=0;state<=IDLE;end
   endcase
  end
 end
endmodule
`endif
