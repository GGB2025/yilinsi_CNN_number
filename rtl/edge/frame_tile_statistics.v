`ifndef FRAME_TILE_STATISTICS_V
`define FRAME_TILE_STATISTICS_V
// Statistics travel with the committed DDR bank, never with the previous
// displayed frame. RAW differences compare the same Bayer colour (x,x-2).
// Each 80x45 region stores a robust noise/texture score, not a gray cutoff.
module frame_tile_statistics #(parameter WIDTH=1920,HEIGHT=1080,TW=80,TH=45)(
 input wire clk,rst_n,frame_begin,beat_valid,input wire [3:0] write_bank,
 input wire [127:0] data,
 input wire query_clk,input wire [3:0] query_bank,input wire [9:0] query_tile,
 output wire [3:0] score,
 output reg update_valid,output reg [13:0] update_address,output reg [3:0] update_score
);
 localparam COLS=WIDTH/TW,ROWS=HEIGHT/TH,WORDS=TW/16;
 reg [2:0] word_x;reg [4:0] col,band;reg [5:0] line_y;reg [3:0] bank;
 reg [15:0] previous_pair;
 wire [7:0] p[0:15];wire [7:0] delta[0:15];
 reg [4:0] clipped[0:15];reg [5:0] sums8[0:7];reg [6:0] sums4[0:3];reg [7:0] sums2[0:1];reg [8:0] word_sum;
 reg [4:0] val;reg [23:0] tag[0:4];
 wire [23:0] input_tag={bank,band,line_y,col,word_x,1'b0};
 genvar k;
 generate for(k=0;k<16;k=k+1)begin: diffs
  assign p[k]=data[127-k*8-:8];
  wire [7:0] prev=k==0 ? previous_pair[15:8]:k==1 ? previous_pair[7:0]:p[k-2];
  assign delta[k]=(word_x==0 && k<2) ? 0:p[k]>=prev ? p[k]-prev:prev-p[k];
 end endgenerate
 integer i;
 always @(posedge clk)begin
  for(i=0;i<16;i=i+1)clipped[i]<=delta[i]>31 ? 31:delta[i][4:0];
  for(i=0;i<8;i=i+1)sums8[i]<={1'b0,clipped[2*i]}+clipped[2*i+1];
  for(i=0;i<4;i=i+1)sums4[i]<={1'b0,sums8[2*i]}+sums8[2*i+1];
  for(i=0;i<2;i=i+1)sums2[i]<={1'b0,sums4[2*i]}+sums4[2*i+1];
  word_sum<={1'b0,sums2[0]}+sums2[1];
  tag[0]<=input_tag;for(i=1;i<5;i=i+1)tag[i]<=tag[i-1];
 end
 always @(posedge clk or negedge rst_n)begin
  if(!rst_n)begin word_x<=0;col<=0;band<=0;line_y<=0;bank<=0;previous_pair<=0;val<=0;end
  else begin
   val<={val[3:0],beat_valid};
   if(frame_begin)begin word_x<=0;col<=0;band<=0;line_y<=0;bank<=write_bank;end
   else if(beat_valid)begin
    previous_pair<=data[15:0];
    if(word_x==WORDS-1)begin
     word_x<=0;
     if(col==COLS-1)begin
      col<=0;if(line_y==TH-1)begin line_y<=0;band<=band+1'b1;end else line_y<=line_y+1'b1;
     end else col<=col+1'b1;
    end else word_x<=word_x+1'b1;
   end
  end
 end
 wire [2:0] wx=tag[4][3:1];wire [4:0] cx=tag[4][8:4];wire [5:0] ly=tag[4][14:9];
 wire [4:0] by=tag[4][19:15];wire [3:0] bk=tag[4][23:20];
 reg [11:0] row_sum;reg [19:0] partial[0:COLS-1];reg [19:0] partial_q;
 wire [12:0] row_total=(wx==0 ? 13'd0:{1'b0,row_sum})+word_sum;
 wire [19:0] total=(ly==0 ? 20'd0:partial_q)+row_total;
 // Quantised score ~= 0.879 * mean(min(abs(CFA[x]-CFA[x-2]),31)).
 wire [3:0] quantized=|total[19:16] ? 15:total[15:12];
 reg commit;reg [13:0] write_address;reg [3:0] write_score;
 always @(posedge clk)begin
  if(val[4] && wx==WORDS-2)partial_q<=partial[cx];
  if(val[4] && wx==WORDS-1 && ly!=TH-1)partial[cx]<=total;
 end
 always @(posedge clk or negedge rst_n)begin
  if(!rst_n)begin row_sum<=0;commit<=0;write_address<=0;write_score<=0;update_valid<=0;update_address<=0;update_score<=0;end
  else begin
   commit<=val[4] && wx==WORDS-1 && ly==TH-1;
   if(val[4])row_sum<=row_total[11:0];
   if(val[4] && wx==WORDS-1 && ly==TH-1)begin
    write_address<=bk*(COLS*ROWS)+by*COLS+cx;write_score<=quantized;
   end
   update_valid<=commit;update_address<=write_address;update_score<=write_score;
  end
 end
 // Five 2048x4 banks instead of padding a 9216-word array to 16384.
 localparam MEM_WORDS=16*COLS*ROWS,NB=(MEM_WORDS+2047)/2048;
 wire [13:0] read_address=query_bank*(COLS*ROWS)+query_tile;
 wire [3:0] q[0:NB-1];reg [2:0] read_region;
 always @(posedge query_clk)read_region<=read_address>>11;
 generate for(k=0;k<NB;k=k+1)begin: table_bank
  reg [3:0] memory[0:2047];reg [3:0] qr;
  always @(posedge clk)if(commit && (write_address>>11)==k)memory[write_address[10:0]]<=write_score;
  always @(posedge query_clk)qr<=memory[read_address[10:0]];
  assign q[k]=qr;
 end endgenerate
 assign score=q[read_region];
endmodule
`endif
