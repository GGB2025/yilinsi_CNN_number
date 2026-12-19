`ifndef TILE12_QUERY_CACHE_V
`define TILE12_QUERY_CACHE_V
// Three overlapping row/column neighbourhoods. Two512x16 dual-clock arrays
// cache only3 tile rows. DDR holds all14400 same-frame metadata bytes.
module tile12_query_cache #(parameter A=32,WIDTH=1920,HEIGHT=1080,BASE=0,META_OFFSET=32'h00200000)(
 input wire clk,rst_n,read_begin,read_valid,input wire [3:0] read_bank,
 input wire query_clk,query_rst_n,input wire [3:0] query_bank,input wire [13:0] query_tile,
 input wire [6:0] query_row,prefetch_row,output wire [31:0] score,output reg score_ready,
 output wire [A-1:0] araddr,output wire [7:0] arlen,output wire arvalid,input wire arready,
 input wire [127:0] rdata,input wire [1:0] rresp,input wire rvalid,rlast,output wire rready);
 localparam COLS=WIDTH/12,ROWS=HEIGHT/12;
 //4==1(mod3): fold seven bits into a small digit sum instead of synthesizing
 //a general constant divider on the140MHz query/ready path.
 function [1:0] row_slot(input [6:0] n);
 reg [3:0] s;
 begin s={2'd0,n[1:0]}+{2'd0,n[3:2]}+{2'd0,n[5:4]}+{3'd0,n[6]};
 row_slot=s>=9 ? s-9:s>=6 ? s-6:s>=3 ? s-3:s;end endfunction
 wire common_rst=rst_n && query_rst_n;
 wire [6:0] wanted;
 tile12_status_cdc #(.W(7)) requests(.src_clk(query_clk),.dst_clk(clk),.rst_n(common_rst),.value(prefetch_row),.snapshot(wanted),.settled());
 reg active,waiting_zero,failed,cancelled;reg [3:0] bank,fetch_bank;
 reg [20:0] tags_low,tags_high;reg [2:0] valid_low,valid_high;
 wire [52:0] published;wire status_settled;
 tile12_status_cdc #(.W(53)) publication(.src_clk(clk),.dst_clk(query_clk),.rst_n(common_rst),.value({active,bank,valid_low,valid_high,tags_low,tags_high}),.snapshot(published),.settled(status_settled));
 reg [3:0] bank0;reg [13:0] tile0;reg [6:0] row0;
 always @(posedge query_clk or negedge query_rst_n)begin
  if(!query_rst_n)begin bank0<=0;tile0<=0;row0<=0;end
  else begin bank0<=query_bank;tile0<=query_tile;row0<=query_row;end
 end
 wire [7:0] col=tile0-row0*COLS;
 wire [1:0] query_slot=row_slot(row0);
 wire [8:0] qa=query_slot*COLS+col;
 reg [15:0] lower[0:511],upper[0:511];reg [15:0] lq,uq;
 assign score={uq,lq};
 wire [6:0] next_query_row=row0==ROWS-1 ? row0:row0+1'b1;
 always @(posedge query_clk)begin
  lq<=lower[qa];uq<=upper[qa];
 end
 always @(posedge query_clk or negedge query_rst_n)begin
  if(!query_rst_n)score_ready<=0;
  else score_ready<=published[52] && published[51:48]==bank0 && row0<ROWS && col<COLS &&
   published[45+query_slot] && published[42+query_slot] &&
   published[21+query_slot*7+:7]==row0 && published[query_slot*7+:7]==next_query_row;
 end
 wire [6:0] target=waiting_zero ? 0:wanted>=ROWS ? ROWS-1:wanted;
 reg choose,extra_last;reg [6:0] chosen_row;integer j;reg [7:0] candidate;
 always @(*)begin
  choose=0;chosen_row=0;extra_last=0;
  for(j=0;j<3;j=j+1)begin
   candidate=target+j;if(candidate>=ROWS)candidate=ROWS-1;
   if(!choose && (!valid_low[(candidate%3)] || tags_low[(candidate%3)*7+:7]!=candidate[6:0]))begin choose=1;chosen_row=candidate[6:0];end
  end
  if(!choose && target+2>=ROWS-1 && (!valid_high[(ROWS-1)%3] || tags_high[((ROWS-1)%3)*7+:7]!=ROWS-1))begin choose=1;chosen_row=ROWS-1;extra_last=1;end
 end
 localparam IDLE=0,PLAN=1,AR=2,DATA=3,LAST=4;
 reg [2:0] state;reg [6:0] fetch_row;reg extra;
 reg [7:0] column;reg [127:0] samples;reg holding,burst_last,row_error;
 reg [3:0] byte_index;reg [7:0] previous,last_byte;
 reg [A-1:0] address;reg [7:0] request_len;reg [8:0] beats_left;
 wire [A-1:0] next_address=BASE+({{(A-4){1'b0}},fetch_bank}<<22)+META_OFFSET+fetch_row*COLS+column;
 wire [8:0] remaining_words=(COLS-column)>>4;
 wire [8:0] room_words=(4096-{1'b0,next_address[11:0]})>>4;
 wire [8:0] planned=remaining_words<room_words ? remaining_words:room_words;
 assign araddr=address;assign arlen=request_len;assign arvalid=state==AR;
 assign rready=state==DATA && (!holding || cancelled || read_begin);
 wire [1:0] upper_slot=extra ? (fetch_row%3):((fetch_row+2)%3);
 wire [8:0] low_addr=(fetch_row%3)*COLS+(state==LAST ? COLS-1:column-1'b1);
 wire [8:0] high_addr=upper_slot*COLS+(state==LAST ? COLS-1:column-1'b1);
 wire [15:0] pair=state==LAST ? {last_byte,last_byte}:{samples[127:120],previous};
 wire store=!cancelled && !read_begin && !row_error && ((state==DATA && holding && column!=0) || state==LAST);
 always @(posedge clk)begin
  if(store && !extra)lower[low_addr]<=pair;
  if(store && (fetch_row!=0 || extra))upper[high_addr]<=pair;
 end
 always @(posedge clk or negedge rst_n)begin
  if(!rst_n)begin active<=0;waiting_zero<=1;failed<=0;cancelled<=0;bank<=0;fetch_bank<=0;tags_low<=0;tags_high<=0;valid_low<=0;valid_high<=0;state<=IDLE;fetch_row<=0;extra<=0;column<=0;samples<=0;holding<=0;burst_last<=0;row_error<=0;byte_index<=0;previous<=0;last_byte<=0;address<=0;request_len<=0;beats_left<=0;end
  else begin
   if(waiting_zero && wanted==0)waiting_zero<=0;
   case(state)
    IDLE:if(!read_begin && active && !failed && choose)begin fetch_bank<=bank;fetch_row<=chosen_row;extra<=extra_last;column<=0;row_error<=0;cancelled<=0;
     if(!extra_last)valid_low[(chosen_row%3)]<=0;
     if(chosen_row!=0 || extra_last)valid_high[extra_last ? (chosen_row%3):((chosen_row+2)%3)]<=0;
     state<=PLAN;end
    PLAN:if(cancelled || read_begin)state<=IDLE;else if(status_settled)begin address<=next_address;request_len<=planned-1'b1;beats_left<=planned;state<=AR;end
    AR:if(arready)begin state<=DATA;holding<=0;burst_last<=0;end
    DATA:if(cancelled || read_begin)begin
      holding<=0;if(burst_last || (rvalid && rready && rlast))state<=IDLE;
     end else begin
      if(rvalid && rready)begin samples<=rdata;holding<=1;byte_index<=0;beats_left<=beats_left-1'b1;burst_last<=rlast;
       if(rresp!=0 || rlast!=(beats_left==1))row_error<=1;
      end
      if(holding)begin
       previous<=samples[127:120];last_byte<=samples[127:120];samples<=samples<<8;column<=column+1'b1;byte_index<=byte_index+1'b1;
       if(byte_index==15)begin holding<=0;
        if(burst_last)begin
         if(row_error)begin failed<=1;state<=IDLE;end
         else if(column==COLS-1)state<=LAST;else state<=PLAN;
        end
       end
      end
     end
    LAST:begin
     if(!cancelled && !read_begin && !row_error)begin
      if(!extra)begin tags_low[(fetch_row%3)*7+:7]<=fetch_row;valid_low[(fetch_row%3)]<=1;end
      if(fetch_row!=0 || extra)begin tags_high[upper_slot*7+:7]<=fetch_row;valid_high[upper_slot]<=1;end
     end
     state<=IDLE;
    end
   endcase
   if(read_begin)begin active<=read_valid;bank<=read_bank;valid_low<=0;valid_high<=0;failed<=0;waiting_zero<=1;if(state!=IDLE)cancelled<=1;end
  end
 end
endmodule
module tile12_status_cdc #(parameter W=28)(input wire src_clk,dst_clk,rst_n,input wire [W-1:0] value,output reg [W-1:0] snapshot,output wire settled);
 (* async_reg="true" *)reg [2:0] src_release,dst_release;
 always @(posedge src_clk or negedge rst_n)if(!rst_n)src_release<=0;else src_release<={src_release[1:0],1'b1};
 always @(posedge dst_clk or negedge rst_n)if(!rst_n)dst_release<=0;else dst_release<={dst_release[1:0],1'b1};
 wire src_reset_n=src_release[2],dst_reset_n=dst_release[2];
 reg request,ack;reg [W-1:0] payload,last;
 (* async_reg="true" *)reg [2:0] rs,as_;
 assign settled=request==as_[2] && value==last;
 always @(posedge src_clk or negedge src_reset_n)begin
  if(!src_reset_n)begin request<=0;as_<=0;payload<=0;last<=0;end
  else begin as_<={as_[1:0],ack};if(request==as_[2] && value!=last)begin payload<=value;last<=value;request<=!request;end end
 end
 always @(posedge dst_clk or negedge dst_reset_n)begin
  if(!dst_reset_n)begin rs<=0;ack<=0;snapshot<=0;end
  else begin rs<={rs[1:0],request};if(rs[2]!=ack)begin snapshot<=payload;ack<=rs[2];end end
 end
endmodule
`endif
