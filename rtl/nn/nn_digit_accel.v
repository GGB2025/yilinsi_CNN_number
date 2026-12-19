`timescale 1ns/1ps
`include "nn_quant_params.vh"
// One signed 9x8 MAC and one 32x10 requant multiplier, reused over all layers.
// Synchronous ROM/RAM reads; fused pooling avoids storing full convolution maps.
module nn_digit_accel #(
 parameter WEIGHT_DIR="rtl/nn/weights/",
 parameter signed [31:0] MARGIN_THRESHOLD=`NN_MARGIN_THRESHOLD
)(
 input wire clk,rst_n,load_we,start,
 input wire [9:0] load_addr,input wire [7:0] load_data,
 output reg busy,done,accepted,output reg [3:0] digit,
 output reg signed [31:0] margin,output reg [319:0] logits,
 output reg trace_valid,output reg [3:0] trace_layer,
 output reg [13:0] trace_addr,output reg signed [31:0] trace_data
);
 (* ram_style="block" *) reg [7:0] feature_a[0:2351],feature_b[0:2351];
 (* ram_style="block" *) reg signed [7:0] c1w[0:`NN_CONV1_WEIGHTS-1],c2w[0:`NN_CONV2_WEIGHTS-1],c3w[0:`NN_CONV3_WEIGHTS-1],fcw[0:`NN_FC_WEIGHTS-1];
 (* ram_style="block" *) reg signed [31:0] c1b[0:11],c2b[0:23],c3b[0:23],fcb[0:9];
 (* ram_style="block" *) reg [31:0] c1m[0:11],c2m[0:23],c3m[0:23],c1s[0:11],c2s[0:23],c3s[0:23];
 initial begin
  $readmemh({WEIGHT_DIR,"conv1_w.mem"},c1w);$readmemh({WEIGHT_DIR,"conv2_w.mem"},c2w);$readmemh({WEIGHT_DIR,"conv3_w.mem"},c3w);$readmemh({WEIGHT_DIR,"fc_w.mem"},fcw);
  $readmemh({WEIGHT_DIR,"conv1_b.mem"},c1b);$readmemh({WEIGHT_DIR,"conv2_b.mem"},c2b);$readmemh({WEIGHT_DIR,"conv3_b.mem"},c3b);$readmemh({WEIGHT_DIR,"fc_b.mem"},fcb);
  $readmemh({WEIGHT_DIR,"conv1_M.mem"},c1m);$readmemh({WEIGHT_DIR,"conv2_M.mem"},c2m);$readmemh({WEIGHT_DIR,"conv3_M.mem"},c3m);
  $readmemh({WEIGHT_DIR,"conv1_shift.mem"},c1s);$readmemh({WEIGHT_DIR,"conv2_shift.mem"},c2s);$readmemh({WEIGHT_DIR,"conv3_shift.mem"},c3s);
 end
 localparam IDLE=0,BIAS_READ=1,BIAS_USE=2,MAC_READ=3,MAC_EXEC=4,ACC_TRACE=5,
  SCALE=6,CLIP_TRACE=7,POOL_WRITE=8,ADVANCE=9,LAYER_NEXT=10,
  FLAT_READ=11,FLAT_TRACE=12,FC_BIAS_READ=13,FC_BIAS_USE=14,
  FC_READ=15,FC_MAC=16,FC_WRITE=17,RESULT=18;
 reg [4:0] state;
 reg [1:0] layer,kx,ky;
 reg [4:0] oc,ci,px,py;
 reg [7:0] kernel_index,flat_index;
 reg [12:0] weight_base,weight_addr;
 reg [13:0] pixel_index;
 reg [11:0] pool_index;
 reg [7:0] quantized,left,upper_left,upper;
 reg [7:0] a_q,b_q;reg signed [7:0] c1w_q,c2w_q,c3w_q,fcw_q;
 reg signed [31:0] c1b_q,c2b_q,c3b_q,fcb_q;reg padding_q;
 (* ram_style="block" *) reg [7:0] previous_row[0:27];
 reg [7:0] previous_q;
 reg [31:0] c1m_q,c2m_q,c3m_q,c1s_q,c2s_q,c3s_q;
 reg signed [31:0] acc,product,best1,best2;
 wire signed [31:0] bias_q=state==FC_BIAS_USE ? fcb_q:layer==1 ? c1b_q:layer==2 ? c2b_q:c3b_q;
 wire [7:0] activation_q=state==MAC_EXEC ? (padding_q ? 8'd0:layer==2 ? b_q:a_q):b_q;
 wire signed [7:0] weight_q=state==FC_MAC ? fcw_q:layer==1 ? c1w_q:layer==2 ? c2w_q:c3w_q;
 reg [8:0] multiplier_q;
 reg [4:0] shift_q;
 reg [3:0] best_digit;
 wire [4:0] in_channels=layer==1 ? 5'd1:layer==2 ? 5'd12:5'd24;
 wire [4:0] out_channels=layer==1 ? 5'd12:5'd24;
 wire [4:0] side=layer==1 ? 5'd28:layer==2 ? 5'd14:5'd7;
 wire [7:0] kernel_length=layer==1 ? 8'd9:layer==2 ? 8'd108:8'd216;
 wire signed [16:0] mac_product=$signed({1'b0,activation_q})*$signed(weight_q);
 wire signed [31:0] mac_extended={{15{mac_product[16]}},mac_product};
 wire signed [31:0] shifted=product >>> shift_q;
 wire [7:0] clipped=shifted<0 ? 8'd0:shifted>255 ? 8'd255:shifted[7:0];
 wire [7:0] top_max=upper>upper_left ? upper:upper_left;
 wire [7:0] bottom_max=quantized>left ? quantized:left;
 wire [7:0] pooled=top_max>bottom_max ? top_max:bottom_max;
 wire [3:0] acc_stage=layer==1 ? 4'd0:layer==2 ? 4'd3:4'd6;
 integer sx,sy,input_address;
 always @* begin
  sx={27'd0,px}+{30'd0,kx}-1;sy={27'd0,py}+{30'd0,ky}-1;
  if(layer==1)input_address=(sy<<5)-(sy<<2)+sx;
  else if(layer==2)input_address=({27'd0,ci}<<7)+({27'd0,ci}<<6)+({27'd0,ci}<<2)+(sy<<4)-(sy<<1)+sx;
  else input_address=({27'd0,ci}<<5)+({27'd0,ci}<<4)+{27'd0,ci}+(sy<<3)-sy+sx;
 end
 // Canonical simple dual-port templates: exactly one muxed write address,
 // one independent read address and an unconditional clocked read per bank.
 wire pool_we=state==POOL_WRITE && px[0] && py[0];
 wire host_we=load_we && !busy && load_addr<784;
 wire a_we=host_we || (pool_we && layer==2);
 wire [11:0] a_wa=host_we ? {2'd0,load_addr}:pool_index;
 wire [7:0] a_wd=host_we ? load_data:pooled;
 wire [11:0] conv_ra=sx<0 || sy<0 || sx>=side || sy>=side ? 12'd0:input_address[11:0];
 wire [11:0] b_ra=(state==FC_READ || state==FLAT_READ) ? {4'd0,flat_index}:conv_ra;
 always @(posedge clk)if(a_we)feature_a[a_wa]<=a_wd;
 always @(posedge clk)a_q<=feature_a[conv_ra];
 always @(posedge clk)if(pool_we && layer!=2)feature_b[pool_index]<=pooled;
 always @(posedge clk)b_q<=feature_b[b_ra];
 always @(posedge clk)c1w_q<=c1w[layer==1 ? weight_addr:13'd0];
 always @(posedge clk)c2w_q<=c2w[layer==2 ? weight_addr:13'd0];
 always @(posedge clk)c3w_q<=c3w[layer==3 ? weight_addr:13'd0];
 always @(posedge clk)fcw_q<=fcw[state==FC_READ ? weight_addr:13'd0];
 always @(posedge clk)begin
  c1b_q<=c1b[oc<12 ? oc:5'd0];c2b_q<=c2b[oc];c3b_q<=c3b[oc];fcb_q<=fcb[oc<10 ? oc:5'd0];
  c1m_q<=c1m[oc<12 ? oc:5'd0];c2m_q<=c2m[oc];c3m_q<=c3m[oc];
  c1s_q<=c1s[oc<12 ? oc:5'd0];c2s_q<=c2s[oc];c3s_q<=c3s[oc];
 end
 always @(posedge clk)if(state==POOL_WRITE)previous_row[px]<=quantized;
 always @(posedge clk)previous_q<=previous_row[px];
 always @(posedge clk or negedge rst_n)begin
  if(!rst_n)begin
   state<=IDLE;busy<=0;done<=0;accepted<=0;digit<=15;margin<=0;logits<=0;
   trace_valid<=0;trace_layer<=0;trace_addr<=0;trace_data<=0;
   layer<=1;kx<=0;ky<=0;oc<=0;ci<=0;px<=0;py<=0;kernel_index<=0;flat_index<=0;
   weight_base<=0;weight_addr<=0;pixel_index<=0;pool_index<=0;
   quantized<=0;left<=0;upper_left<=0;upper<=0;acc<=0;product<=0;padding_q<=0;
   multiplier_q<=0;shift_q<=0;best1<=32'sh80000000;best2<=32'sh80000000;best_digit<=0;
  end else begin
   done<=0;trace_valid<=0;
   case(state)
    IDLE:if(start)begin busy<=1;accepted<=0;layer<=1;oc<=0;ci<=0;px<=0;py<=0;weight_base<=0;pool_index<=0;pixel_index<=0;logits<=0;state<=BIAS_READ;end
    BIAS_READ:begin
     state<=BIAS_USE;
    end
    BIAS_USE:begin
     if(layer==1)begin multiplier_q<=c1m_q[8:0];shift_q<=c1s_q[4:0];end
     else if(layer==2)begin multiplier_q<=c2m_q[8:0];shift_q<=c2s_q[4:0];end
     else begin multiplier_q<=c3m_q[8:0];shift_q<=c3s_q[4:0];end
     acc<=bias_q;kx<=0;ky<=0;ci<=0;kernel_index<=0;weight_addr<=weight_base;state<=MAC_READ;
    end
    MAC_READ:begin
     padding_q<=sx<0 || sy<0 || sx>=side || sy>=side;
     state<=MAC_EXEC;
    end
    MAC_EXEC:begin
     acc<=acc+mac_extended;
     if(kernel_index==kernel_length-1'b1)state<=ACC_TRACE;
     else begin
      kernel_index<=kernel_index+1'b1;weight_addr<=weight_addr+1'b1;
      if(kx==2)begin kx<=0;if(ky==2)begin ky<=0;ci<=ci+1'b1;end else ky<=ky+1'b1;end else kx<=kx+1'b1;
      state<=MAC_READ;
     end
    end
    ACC_TRACE:begin trace_valid<=1;trace_layer<=acc_stage;trace_addr<=pixel_index;trace_data<=acc;state<=SCALE;end
    SCALE:begin product<=acc*$signed({1'b0,multiplier_q});upper<=previous_q;state<=CLIP_TRACE;end
    CLIP_TRACE:begin
     quantized<=clipped;trace_valid<=1;trace_layer<=acc_stage+1'b1;trace_addr<=pixel_index;trace_data<={24'd0,clipped};state<=POOL_WRITE;
    end
    POOL_WRITE:begin
     upper_left<=upper;left<=quantized;
     if(px[0] && py[0])begin trace_valid<=1;trace_layer<=acc_stage+2'd2;trace_addr<={2'd0,pool_index};trace_data<={24'd0,pooled};pool_index<=pool_index+1'b1;end
     state<=ADVANCE;
    end
    ADVANCE:begin
     pixel_index<=pixel_index+1'b1;
     if(px==side-1'b1)begin
      px<=0;if(py==side-1'b1)begin
       py<=0;if(oc==out_channels-1'b1)state<=LAYER_NEXT;
       else begin oc<=oc+1'b1;weight_base<=weight_base+{5'd0,kernel_length};state<=BIAS_READ;end
      end else begin py<=py+1'b1;state<=BIAS_READ;end
     end else begin px<=px+1'b1;state<=BIAS_READ;end
    end
    LAYER_NEXT:begin
     oc<=0;px<=0;py<=0;weight_base<=0;pixel_index<=0;pool_index<=0;
     if(layer==3)begin flat_index<=0;state<=FLAT_READ;end else begin layer<=layer+1'b1;state<=BIAS_READ;end
    end
    FLAT_READ:state<=FLAT_TRACE;
    FLAT_TRACE:begin
     trace_valid<=1;trace_layer<=9;trace_addr<={6'd0,flat_index};trace_data<={24'd0,activation_q};
     if(flat_index==215)begin oc<=0;weight_base<=0;best1<=32'sh80000000;best2<=32'sh80000000;state<=FC_BIAS_READ;end
     else begin flat_index<=flat_index+1'b1;state<=FLAT_READ;end
    end
    FC_BIAS_READ:state<=FC_BIAS_USE;
    FC_BIAS_USE:begin acc<=bias_q;flat_index<=0;weight_addr<=weight_base;state<=FC_READ;end
    FC_READ:state<=FC_MAC;
    FC_MAC:begin
     acc<=acc+mac_extended;
     if(flat_index==215)state<=FC_WRITE;
     else begin flat_index<=flat_index+1'b1;weight_addr<=weight_addr+1'b1;state<=FC_READ;end
    end
    FC_WRITE:begin
     logits[oc*32 +:32]<=acc;trace_valid<=1;trace_layer<=10;trace_addr<={9'd0,oc};trace_data<=acc;
     if(acc>best1)begin best2<=best1;best1<=acc;best_digit<=oc[3:0];end else if(acc>best2)best2<=acc;
     if(oc==9)state<=RESULT;else begin oc<=oc+1'b1;weight_base<=weight_base+13'd216;state<=FC_BIAS_READ;end
    end
    RESULT:begin digit<=best_digit;margin<=best1-best2;accepted<=(best1-best2)>=MARGIN_THRESHOLD;done<=1;busy<=0;state<=IDLE;end
    default:begin busy<=0;state<=IDLE;end
   endcase
  end
 end
endmodule
