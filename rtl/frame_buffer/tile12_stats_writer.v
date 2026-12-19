`ifndef TILE12_STATS_WRITER_V
`define TILE12_STATS_WRITER_V
// Two RAW8 pixels per clock. Same-CFA differences and a robust green bright
// envelope per12x12 tile. Bytes live in the native bank's unused DDR padding.
module tile12_stats_writer #(parameter A=32,WIDTH=1920,HEIGHT=1080,BASE=0,META_OFFSET=32'h00200000)(
 input wire clk,rst_n,frame_begin,frame_abort,input wire [3:0] write_bank,
 input wire beat_valid,input wire [127:0] data,output wire input_ready,
 output reg done,error,output wire busy,
 output wire [A-1:0] awaddr,output wire [7:0] awlen,output wire awvalid,input wire awready,
 output wire [127:0] wdata,output wire wvalid,wlast,input wire wready,
 input wire bvalid,input wire [1:0] bresp,output wire bready);
 localparam COLS=WIDTH/12,ROWS=HEIGHT/12;
 reg active,aborted,working,complete;reg [2:0] phase,pair_x;reg [3:0] line_y;reg [7:0] col;reg [6:0] band;reg [3:0] bank;
 reg [127:0] samples;reg [15:0] prior;reg [7:0] g1,g2,row_bg,left_median;
 reg [11:0] row_sum;reg [48:0] partial_q;
 reg [19:0] partial[0:511];reg [19:0] partial_read;
 reg partial_pending;reg [8:0] partial_write_address;reg [48:0] partial_write;
 wire [8:0] partial_address=col*3;
 wire [7:0] a=samples[127:120],b=samples[119:112];
 wire [7:0] da=a>=prior[15:8] ? a-prior[15:8]:prior[15:8]-a;
 wire [7:0] db=b>=prior[7:0] ? b-prior[7:0]:prior[7:0]-b;
 wire [5:0] dsum={1'b0,(da>31 ? 5'd31:da[4:0])}+{1'b0,(db>31 ? 5'd31:db[4:0])};
 wire [12:0] row_total={1'b0,row_sum}+(pair_x==0 ? 0:dsum);
 wire [12:0] total=(line_y==0 ? 13'd0:{1'b0,partial_q[11:0]})+row_total;
 wire [7:0] green=line_y[0] ? b:a;
 function [7:0] median3(input [7:0] a,b,c);
 reg [7:0] lo,hi;begin lo=a<b ? a:b;hi=a>b ? a:b;median3=c<lo ? lo:c>hi ? hi:c;end endfunction
 wire [7:0] mid=median3(green,g1,g2);
 wire [7:0] current_bg=pair_x<2 ? row_bg:(row_bg>mid ? row_bg:mid);
 wire [7:0] min_level=mid<left_median ? mid:left_median;
 wire signed [12:0] row_gradient=({2'd0,min_level}*3>={2'd0,current_bg}) ? $signed({5'd0,mid})-$signed({5'd0,left_median}):13'sd0;
 wire signed [12:0] x_total=(line_y==0 ? 13'sd0:$signed(partial_q[24:12]))+row_gradient;
 wire [7:0] old_b0=partial_q[32:25],old_b1=partial_q[40:33],old_top=partial_q[48:41];
 wire [7:0] b0=(line_y==0 || line_y==9) ? current_bg:old_b0;
 wire [7:0] b1=(line_y==1 || line_y==10) ? current_bg:old_b1;
 wire [7:0] top=line_y==2 ? median3(old_b0,old_b1,current_bg):old_top;
 wire [7:0] bottom=median3(old_b0,old_b1,current_bg);
 wire [7:0] min_y=bottom<old_top ? bottom:old_top,max_y=bottom>old_top ? bottom:old_top;
 wire [7:0] dy=({2'd0,min_y}*3>={2'd0,max_y}) ? max_y-min_y:0;
 wire [12:0] abs_x=x_total<0 ? -x_total:x_total;
 wire [13:0] plane_sum={1'b0,abs_x}+{3'd0,dy,3'd0};
 reg end0,end1;reg [13:0] plane0;reg [10:0] plane1;reg [3:0] noise0,noise1;
 wire [10:0] plane_sobel=plane1;
 wire [7:0] plane_bins=(plane_sobel+4)>>3;
 wire [3:0] noise=total[12:7]>15 ? 4'd15:total[10:7];
 wire [3:0] shadow=plane_bins>15 ? 4'd15:plane_bins[3:0];
 wire partial_we=working && !aborted && !frame_abort && ((pair_x==5 && line_y!=11) || (partial_pending && (pair_x==0 || pair_x==1)));
 wire [8:0] partial_wa=pair_x==5 ? partial_address:partial_write_address+(pair_x==0 ? 9'd1:9'd2);
 wire [48:0] partial_next={top,b1,b0,x_total,total[11:0]};
 wire [19:0] partial_wd=pair_x==5 ? partial_next[19:0]:pair_x==0 ? partial_write[39:20]:{11'd0,partial_write[48:40]};
 wire [7:0] tile_byte={shadow,noise1};
 reg [7:0] wp,rp;reg [8:0] count;
 reg [3:0] byte_pack_n;
 wire tile_end=working && !aborted && !frame_abort && pair_x==5 && line_y==11;
 wire push=end1 && !aborted && !frame_abort;
 always @(posedge clk or negedge rst_n)begin
  if(!rst_n)begin partial_pending<=0;partial_write_address<=0;partial_write<=0;end
  else if(frame_begin || frame_abort)partial_pending<=0;
  else if(working)begin
   if(pair_x==1)partial_pending<=0;
   if(pair_x==5 && line_y!=11)begin partial_pending<=1;partial_write_address<=partial_address;partial_write<=partial_next;end
  end
 end
 always @(posedge clk or negedge rst_n)begin
  if(!rst_n)begin end0<=0;end1<=0;plane0<=0;plane1<=0;noise0<=0;noise1<=0;end
  else if(frame_begin || frame_abort)begin end0<=0;end1<=0;end
  else begin end0<=tile_end;end1<=end0;plane0<=plane_sum;plane1<=plane0/14'd9;noise0<=noise;noise1<=noise0;end
 end
 // Byte-wide queue maps to one RAM10; assemble each AXI word serially.
 reg [7:0] fifo[0:255];reg [7:0] fifo_q;reg [4:0] read_index;
 reg [2:0] state;reg [127:0] payload;reg [13:0] word_index;
 always @(posedge clk)begin
  if(push)fifo[wp]<=tile_byte;
  if(state==4)fifo_q<=fifo[rp+read_index[3:0]];
 end
 wire pop=state==3 && bvalid;
 assign input_ready=active && !complete && !aborted && (!working || phase==7) && count<224;
 assign busy=active;assign awaddr=BASE+({{(A-4){1'b0}},bank}<<22)+META_OFFSET+({{(A-14){1'b0}},word_index}<<4);
 assign awlen=0;assign awvalid=state==1;assign wdata=payload;assign wvalid=state==2;assign wlast=1;assign bready=state==3;
 always @(posedge clk)begin
  if(working && pair_x<3)partial_read<=partial[partial_address+pair_x];
  if(working && pair_x==1)partial_q[19:0]<=partial_read;
  if(working && pair_x==2)partial_q[39:20]<=partial_read;
  if(working && pair_x==3)partial_q[48:40]<=partial_read[8:0];
  if(partial_we)partial[partial_wa]<=partial_wd;
 end
 always @(posedge clk or negedge rst_n)begin
  if(!rst_n)begin active<=0;aborted<=0;working<=0;complete<=0;phase<=0;pair_x<=0;line_y<=0;col<=0;band<=0;bank<=0;samples<=0;prior<=0;g1<=0;g2<=0;row_bg<=0;left_median<=0;row_sum<=0;wp<=0;rp<=0;count<=0;byte_pack_n<=0;state<=0;read_index<=0;payload<=0;word_index<=0;done<=0;error<=0;end
  else begin
   done<=0;
   if(working && !aborted)begin
    samples<=samples<<16;phase<=phase+1'b1;if(phase==7)working<=0;
    prior<=samples[127:112];g2<=g1;g1<=green;if(pair_x==2)left_median<=mid;
    if(pair_x==5)begin
     pair_x<=0;row_sum<=0;row_bg<=0;g1<=0;g2<=0;
     if(col==COLS-1)begin col<=0;if(line_y==11)begin line_y<=0;band<=band+1'b1;if(band==ROWS-1)complete<=1;end else line_y<=line_y+1'b1;end else col<=col+1'b1;
    end else begin pair_x<=pair_x+1'b1;row_sum<=row_total[11:0];row_bg<=current_bg;end
   end
   if(end1 && !aborted && !frame_abort)begin byte_pack_n<=byte_pack_n+1'b1;end
   if(beat_valid && input_ready)begin samples<=data;phase<=0;working<=1;end
   if(push)wp<=wp+1'b1;
   if(pop)begin rp<=rp+8'd16;word_index<=word_index+1'b1;if(bresp!=0)error<=1;end
   case({push,pop})2'b10:count<=count+1'b1;2'b01:count<=count-9'd16;2'b11:count<=count-9'd15;default:;endcase
   case(state)
    0:if(count>=16)begin read_index<=0;state<=4;end
    4:begin if(read_index!=0)payload<={payload[119:0],fifo_q};if(read_index==16)state<=1;else read_index<=read_index+1'b1;end
    1:if(awready)state<=2;
    2:if(wready)state<=3;
    3:if(bvalid)state<=0;
   endcase
   if(active && complete && !working && !end0 && !end1 && count==0 && state==0)begin done<=1;active<=0;if(byte_pack_n!=0)error<=1;end
   if(frame_abort)begin count<=(pop ? count-9'd16:count)&9'h1f0;aborted<=1;complete<=1;working<=0;byte_pack_n<=0;error<=1;end
   if(frame_begin)begin active<=1;aborted<=0;working<=0;complete<=0;phase<=0;pair_x<=0;line_y<=0;col<=0;band<=0;bank<=write_bank;prior<=0;g1<=0;g2<=0;row_bg<=0;left_median<=0;row_sum<=0;wp<=0;rp<=0;count<=0;byte_pack_n<=0;state<=0;word_index<=0;error<=0;end
  end
 end
endmodule
`endif

