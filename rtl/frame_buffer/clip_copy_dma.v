`ifndef CLIP_COPY_DMA_V
`define CLIP_COPY_DMA_V
// Read committed 1080p RAW8, retain Bayer pairs/rows0,1,4,5,... and store960x540.
// Four 128-bit logic words buffer each8-beat source burst: no additional BRAM.
// Per-frame timestamp is in the DDR slot padding, committed after all image B replies.
module clip_copy_dma #(parameter A=32,W=1920,H=1080,CLIP_BASE=32'h04000000,SLOT_SHIFT=19)(
 input wire clk,rst_n,copy_start,input wire [A-1:0] source_addr,input wire [8:0] copy_index,
 input wire [13:0] copy_stamp,input wire meta_start,input wire [8:0] meta_index,
 output wire busy,output reg copy_done,copy_error,meta_done,meta_error,output reg [13:0] meta_stamp,
 output reg [8:0] meta_tag,
 output wire [A-1:0] araddr,awaddr,output wire [7:0] arlen,awlen,
 output wire arvalid,awvalid,input wire arready,awready,
 input wire [127:0] rdata,input wire [1:0] rresp,input wire rvalid,rlast,output wire rready,
 output wire [127:0] wdata,output wire wvalid,wlast,input wire wready,
 input wire [1:0] bresp,input wire bvalid,output wire bready);
 localparam CW=W/2,CH=H/2,FRAME_BYTES=CW*CH,ROW_WORDS=W/16;
 localparam IDLE=0,PLAN=1,AR=2,R=3,AW=4,WD=5,B=6,HAW=7,HWD=8,HB=9,MAR=10,MR=11,END_BAD=12;
 reg [3:0] state;reg [A-1:0] src,dst;reg [11:0] row,word_col;
 reg [3:0] beats;reg [3:0] ri;reg [2:0] wi;
 reg bottom;reg [13:0] stamp;reg [8:0] seq;reg error;
 (* syn_ram_style="register" *)reg [127:0] buffer[0:3];reg [63:0] half;
 assign busy=state!=IDLE;
 wire [11:0] source_row={row[10:1],2'b00}+row[0];
 wire [A-1:0] row_addr=src+source_row*W+(word_col<<4);
 wire [31:0] room4k=(4096-{1'b0,row_addr[11:0]})>>4;
 wire [A-1:0] lower_row_addr=row_addr+2*W;
 wire [31:0] room_bottom=(4096-{1'b0,lower_row_addr[11:0]})>>4;
 wire [11:0] left=ROW_WORDS-word_col;
 wire [31:0] room_destination=(4096-{1'b0,dst[11:0]})>>3;
 function [3:0] chunk_size(input [11:0] words,input [31:0] top_room,bottom_room,dest_room);
 reg [31:0] n;begin n=8;if(words<n)n=words;if(top_room<n)n=top_room;if(bottom_room<n)n=bottom_room;if(dest_room<n)n=dest_room;chunk_size=n[3:0];end endfunction
 wire [3:0] planned=chunk_size(left,room4k,room_bottom,room_destination);

 function [63:0] reduce_raw(input [127:0] p);
 integer k;reg [8:0] a,b;begin for(k=0;k<4;k=k+1)begin
 a={1'b0,p[127-k*32-:8]}+{1'b0,p[111-k*32-:8]}+9'd1;
 b={1'b0,p[119-k*32-:8]}+{1'b0,p[103-k*32-:8]}+9'd1;
 reduce_raw[63-k*16-:16]={a[8:1],b[8:1]};end end endfunction
 function [127:0] average_rows(input [127:0] a,b);
 integer k;reg [8:0] s;begin for(k=0;k<16;k=k+1)begin s={1'b0,a[k*8+:8]}+{1'b0,b[k*8+:8]}+9'd1;average_rows[k*8+:8]=s[8:1];end end endfunction
 assign araddr=state==MAR || state==MR ? CLIP_BASE+(seq<<SLOT_SHIFT)+FRAME_BYTES:row_addr+(bottom ? 2*W:0);
 assign arlen=state==MAR || state==MR ? 8'd0:beats-1'b1;
 assign arvalid=state==AR || state==MAR;assign rready=state==R || state==MR;
 assign awaddr=(state==HAW || state==HWD || state==HB) ? CLIP_BASE+(seq<<SLOT_SHIFT)+FRAME_BYTES:dst;
 assign awlen=(state==HAW || state==HWD || state==HB) ? 8'd0:(beats>>1)-1'b1;
 assign awvalid=state==AW || state==HAW;
 assign wvalid=state==WD || state==HWD;
 assign wlast=state==HWD || wi==((beats>>1)-1'b1);
 assign wdata=state==HWD ? {32'h56494431,41'd0,seq,32'd10000,stamp}:buffer[wi[1:0]];
 // Header fields: magic[127:96], index[54:46], duration[45:14], timestamp[13:0].
 assign bready=state==B || state==HB;
 always @(posedge clk or negedge rst_n)begin
  if(!rst_n)begin state<=IDLE;src<=0;dst<=0;row<=0;word_col<=0;beats<=0;ri<=0;wi<=0;stamp<=0;seq<=0;error<=0;bottom<=0;half<=0;copy_done<=0;copy_error<=0;meta_done<=0;meta_error<=0;meta_stamp<=0;meta_tag<=0;end
  else begin
   copy_done<=0;meta_done<=0;
   case(state)
    IDLE:if(copy_start)begin src<=source_addr;seq<=copy_index;stamp<=copy_stamp;dst<=CLIP_BASE+(copy_index<<SLOT_SHIFT);row<=0;word_col<=0;error<=0;copy_error<=0;state<=PLAN;end
     else if(meta_start)begin seq<=meta_index;meta_tag<=meta_index;meta_error<=0;state<=MAR;end
    PLAN:begin beats<=planned;ri<=0;wi<=0;bottom<=0;state<=AR;end
    AR:if(arready)state<=R;
    R:if(rvalid && rready)begin
     if(rresp!=0)error<=1;
     if(!ri[0])half<=reduce_raw(rdata);else buffer[ri[2:1]]<=bottom ? average_rows(buffer[ri[2:1]],{half,reduce_raw(rdata)}):{half,reduce_raw(rdata)};
     ri<=ri+1'b1;
     if(rlast)begin
      if(ri!=beats-1'b1 || rresp!=0 || error)state<=END_BAD;else if(!bottom)begin bottom<=1;ri<=0;state<=AR;end else state<=AW;
     end
    end
    AW:if(awready)begin wi<=0;state<=WD;end
    WD:if(wready)begin if(wlast)state<=B;else wi<=wi+1'b1;end
    B:if(bvalid)begin
     if(bresp!=0)state<=END_BAD;
     else begin
      dst<=dst+((beats>>1)<<4);
      if(word_col+beats==ROW_WORDS)begin
       if(row==CH-1)state<=HAW;else begin row<=row+1'b1;word_col<=0;state<=PLAN;end
      end else begin word_col<=word_col+beats;state<=PLAN;end
     end
    end
    HAW:if(awready)state<=HWD;
    HWD:if(wready)state<=HB;
    HB:if(bvalid)begin copy_done<=1;copy_error<=bresp!=0;state<=IDLE;end
    MAR:if(arready)state<=MR;
    MR:if(rvalid)begin
     meta_stamp<=rdata[13:0];meta_error<=rresp!=0 || !rlast || rdata[127:96]!=32'h56494431 || rdata[54:46]!=seq || rdata[13:0]>=10000;
     if(rlast)begin meta_done<=1;state<=IDLE;end
    end
    END_BAD:begin copy_done<=1;copy_error<=1;state<=IDLE;end
    default:state<=IDLE;
   endcase
  end
 end
endmodule
`endif

