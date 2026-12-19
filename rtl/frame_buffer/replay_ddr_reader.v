`ifndef REPLAY_DDR_READER_V
`define REPLAY_DDR_READER_V
// RAW8 DDR reader. Compare reads each entire row of A then B, retaining Bayer
// pairs 0/1,4/5,8/9,12/13 of every 16-byte word. Two 64-bit results are packed
// back into 128 bits. The existing 2-pixel debayer/raster sees 960+960 pixels.
// One AXI burst outstanding; every request respects 4-KiB and row boundaries.
module replay_ddr_reader #(
 parameter AXI_ADDR_WIDTH=32,RD_FIFO_DEPTH=1024,BURST_LEN=127,
 parameter IMAGE_WIDTH=1920,IMAGE_HEIGHT=1080,ASPECT_SUPPORT=0,CLIP_SUPPORT=0
)(
 input wire axi_clk,rst_n,start,rd_fifo_rst_p,
 input wire [AXI_ADDR_WIDTH-1:0] left_addr,right_addr,
 input wire compare_enable,frame_valid,temporal_enable,
 input wire motion_enable,motion_reference_valid,hold_enable,
 output reg read_motion_layout,read_hold_layout,
 input wire clip_enable,clip_compare,
 input wire split_view,output reg [3:0] read_bank,output reg read_split_layout,
 input wire [AXI_ADDR_WIDTH-1:0] previous_addr,older_addr,
 output wire frame_begin,
 input wire rd_fifo_rdclk,rd_fifo_rden,
 output wire rd_fifo_rdvalid,rd_fifo_rdempty,
 output wire [127:0] rd_fifo_rddata,
 output wire [5:0] arid,
 output wire [AXI_ADDR_WIDTH-1:0] araddr,
 output wire [7:0] arlen,
 output wire [2:0] arsize,arprot,
 output wire [1:0] arburst,
 output wire arlock,arvalid,arapcmd,arqos,
 output wire [3:0] arcache,
 input wire arready,
 input wire [127:0] rdata,
 input wire rlast,rvalid,
 output wire rready,
 input wire [1:0] rresp,
 output reg read_error
);
 localparam FRAME_WORDS=IMAGE_WIDTH*IMAGE_HEIGHT/16;
 localparam ROW_WORDS=IMAGE_WIDTH/16;
 localparam REMAIN_BITS=(FRAME_WORDS<2) ? 1:$clog2(FRAME_WORDS+1);
 localparam ROW_BITS=(IMAGE_HEIGHT<2) ? 1:$clog2(IMAGE_HEIGHT+1);
 localparam USED_WIDTH=$clog2(RD_FIFO_DEPTH);
 (* async_reg="true" *) reg [2:0] start_sync;
 reg pending,discard;
 reg [3:0] state;
 reg clip_active,clip_pair;reg [1:0] clip_segment;wire use_clip=CLIP_SUPPORT && clip_enable;
 reg compare_active,valid_active,right_side,half_valid,aspect_active;
 wire accepted_r=rvalid && rready;
 reg temporal_active,temporal_bad;
 reg [AXI_ADDR_WIDTH-1:0] base_previous,base_older,chunk_offset;
 localparam CACHE_BITS=(BURST_LEN<1) ? 1:$clog2(BURST_LEN+1);
 localparam REPEAT_ROW_FITS=(ROW_WORDS%2==0) && (ROW_WORDS/2<=(1<<CACHE_BITS));
 reg [CACHE_BITS-1:0] history_index,current_index;
 // One shared history RAM: upper address bit selects previous / older frame.
 // Two historical reads are time-multiplexed before accepting each current beat.
 // Packing both frames into one 256x128 RAM costs 7 RAM10 blocks, versus14
 // for two separately mapped shallow 128x128 memories on this device.
 (* ram_style="block" *) reg [127:0] history_cache[0:(1<<(CACHE_BITS+1))-1];
 reg [127:0] history_pixel,previous_pixel;
 reg [1:0] cache_phase;
 // The upper history bank is unused by spatial-only binning. Cache one
 // completed left row there and replay it for an identical right panel.
 // This halves native same-frame split DDR traffic without adding RAM.
 reg same_frame;
 reg motion_active,motion_reference;
 reg [7:0] half_motion;
 reg [CACHE_BITS-1:0] repeat_index;
 wire repeat_row=state==9 || state==10;
 wire [CACHE_BITS:0] cache_read_address=repeat_row ? {1'b1,repeat_index}:{cache_phase!=0,current_index};
 // History is sampled at the same RAW8 Bayer coordinate. Never mix CFA phases.
 // Current weight 1/2, each previous frame 1/4. Changes >12 codes bypass the
 // average to keep moving objects responsive. Saved-frame reads bypass this.
 function [7:0] temporal_sample;
   input [7:0] c,p,o;
   reg [7:0] dp,do_;
   reg [9:0] sum;
   begin
     dp=(c>=p) ? c-p:p-c;do_=(c>=o) ? c-o:o-c;
     sum={1'b0,c,1'b0}+{2'b0,p}+{2'b0,o}+10'd2;
     temporal_sample=(dp<=12 && do_<=12) ? sum[9:2]:c;
   end
 endfunction
 wire [127:0] smoothed,spatial;
 reg [63:0] half_word;
 reg [127:0] fifo_data;
 reg history_write_motion;
 reg [127:0] history_motion_data;
 wire [63:0] reduced;
 genvar lane;
 generate for(lane=0;lane<16;lane=lane+1) begin: temporal_lanes
   assign smoothed[lane*8+:8]=temporal_sample(rdata[lane*8+:8],previous_pixel[lane*8+:8],history_pixel[lane*8+:8]);
   wire [8:0] spatial_sum={1'b0,rdata[lane*8+:8]}+{1'b0,previous_pixel[lane*8+:8]}+9'd1;
   assign spatial[lane*8+:8]=spatial_sum[8:1];
 end endgenerate
 // Synchronous single-read-port memory. Phase0 requests previous, phase1
 // saves previous and requests older, phase2 accepts R using both valid words.
 // While RVALID bubbles or FIFO is full, phase2 keeps both words unchanged.
 wire cache_row_write=state==3 && accepted_r && same_frame && !right_side && half_valid && !discard && !rd_fifo_rst_p;
 wire history_write=((state==5 || state==7) && accepted_r) || cache_row_write;
 wire [CACHE_BITS:0] history_write_address=cache_row_write ? {1'b1,repeat_index}:{state==7,history_index};
 reg history_write_pending;
 reg [CACHE_BITS:0] history_write_address_r;
 // A single indexed write statement infers one physical RAM write port.
 always @(posedge axi_clk) begin
   // fifo_data already registers either the incoming historical beat or the
   // packed display beat. Reuse it instead of adding a second 128-bit mux.
   if(history_write_pending)history_cache[history_write_address_r]<=history_write_motion ? history_motion_data:fifo_data;
   history_write_pending<=rst_n && history_write;
   if(history_write)history_write_address_r<=history_write_address;
   history_pixel<=history_cache[cache_read_address];
 end
 reg [AXI_ADDR_WIDTH-1:0] base_left,base_right,row_offset,address;
 reg [REMAIN_BITS-1:0] remaining;
 reg [ROW_BITS-1:0] row;
 wire picture_row=row>=IMAGE_HEIGHT/4 && row<3*IMAGE_HEIGHT/4;
 wire spatial_active=aspect_active && picture_row && !motion_active;
 reg [8:0] request_beats;
 reg fifo_write;
 wire [USED_WIDTH:0] fifo_used;
 wire fifo_full;
 wire launch=state==0 && pending && !rd_fifo_rst_p;
 assign frame_begin=launch;
 wire new_period=start_sync[1:0]==2'b01;

 function [63:0] bin_horizontal;
  input [127:0] word_;
  reg [8:0] a,b;integer n;
  begin
   for(n=0;n<4;n=n+1)begin
    a={1'b0,word_[127-n*32-:8]}+{1'b0,word_[111-n*32-:8]}+9'd1;
    b={1'b0,word_[119-n*32-:8]}+{1'b0,word_[103-n*32-:8]}+9'd1;
    bin_horizontal[63-n*16-:16]={a[8:1],b[8:1]};
   end
  end
 endfunction
 wire [63:0] motion_current=bin_horizontal(rdata),motion_previous=bin_horizontal(previous_pixel);
 wire [7:0] motion_bits;
 generate for(genvar m=0;m<8;m=m+1)begin: motion_difference
  wire [7:0] c=motion_current[m*8+:8],p=motion_previous[m*8+:8];
  wire [7:0] delta=c>p ? c-p:p-c;
  assign motion_bits[m]=motion_reference && delta>=24;
 end endgenerate
 assign reduced=motion_active ? motion_current:aspect_active ? bin_horizontal(spatial):{rdata[127:112],rdata[95:80],rdata[63:48],rdata[31:16]};
 wire [15:0] packed_motion={half_motion,motion_bits};
 wire [127:0] expanded_motion;
 generate for(genvar m=0;m<16;m=m+1)begin: expand_motion
  assign expanded_motion[m*8+:8]={8{packed_motion[m]}};
 end endgenerate
 always @(posedge axi_clk)begin
  history_write_motion<=cache_row_write && motion_active;
  if(cache_row_write && motion_active)history_motion_data<=expanded_motion;
 end
 function [AXI_ADDR_WIDTH-1:0] source_offset;
  input [12:0] output_row;
  reg [12:0] relative_row,source_row;
  begin
   relative_row=output_row-IMAGE_HEIGHT/4;
   source_row={relative_row[11:1],2'b00}+relative_row[0];
   source_offset=source_row*IMAGE_WIDTH;
  end
 endfunction
 reg [AXI_ADDR_WIDTH-1:0] spatial_address;
 wire [AXI_ADDR_WIDTH-1:0] next_spatial_address=address+2*IMAGE_WIDTH;
 // AXI ARLEN represents at most 256 beats; whole-frame counters need only
 // FRAME_WORDS, rather than a 32-bit address-sized datapath.
 reg [8:0] planned_beats;
 always @(*) begin
   planned_beats=BURST_LEN+1;
   if(planned_beats>remaining) planned_beats=remaining;
   if(planned_beats>((4096-{1'b0,address[11:0]})>>4))
     planned_beats=(4096-{1'b0,address[11:0]})>>4;
   if(spatial_active && planned_beats>((4096-{1'b0,next_spatial_address[11:0]})>>4))
     planned_beats=(4096-{1'b0,next_spatial_address[11:0]})>>4;
 end
 assign arid=0;
 assign araddr=(state==4 || state==5) ? (spatial_active ? spatial_address:base_previous+chunk_offset) :
               (state==6 || state==7) ? base_older+chunk_offset : address;
 assign arlen=request_beats-1'b1;
 assign arsize=3'd4;assign arburst=2'b01;assign arlock=0;
 assign arvalid=state==2 || state==4 || state==6;assign arapcmd=0;assign arqos=0;
 assign arcache=4'd3;assign arprot=3'd2;
 assign rready=(state==3 && !fifo_full && (!(temporal_active || spatial_active || motion_active) || cache_phase==2)) || state==5 || state==7;
 DC_FIFO #(.FIFO_MODE("Normal"),.DATA_WIDTH(128),.FIFO_DEPTH(RD_FIFO_DEPTH)) u_fifo(
   .Reset(!rst_n || rd_fifo_rst_p),.WrClk(axi_clk),.WrEn(fifo_write && !rd_fifo_rst_p),
   .WrDNum(fifo_used),.WrFull(fifo_full),.WrData(fifo_data),
   .RdClk(rd_fifo_rdclk),.RdEn(rd_fifo_rden),.RdDNum(),
   .RdEmpty(rd_fifo_rdempty),.RdData(rd_fifo_rddata),.DataVal(rd_fifo_rdvalid));
 always @(posedge axi_clk or negedge rst_n) begin
   if(!rst_n) begin
     start_sync<=0;pending<=0;discard<=0;state<=0;read_error<=0;
     clip_active<=0;clip_pair<=0;clip_segment<=0;compare_active<=0;valid_active<=0;right_side<=0;half_valid<=0;
     aspect_active<=0;read_bank<=0;read_split_layout<=0;spatial_address<=0;
     base_left<=0;base_right<=0;row_offset<=0;address<=0;remaining<=0;row<=0;
     request_beats<=0;half_word<=0;fifo_write<=0;fifo_data<=0;
     temporal_active<=0;temporal_bad<=0;base_previous<=0;base_older<=0;chunk_offset<=0;
     history_index<=0;current_index<=0;cache_phase<=0;previous_pixel<=0;same_frame<=0;repeat_index<=0;
     motion_active<=0;motion_reference<=0;half_motion<=0;read_motion_layout<=0;read_hold_layout<=0;
   end else begin
     start_sync<={start_sync[1:0],start};fifo_write<=0;
     if(state==3 && (temporal_active || spatial_active || motion_active)) begin
       if(cache_phase==0) cache_phase<=1;
       else if(cache_phase==1) begin previous_pixel<=history_pixel;cache_phase<=2;end
       else if(accepted_r) cache_phase<=0;
     end
     if(new_period) pending<=1;
     // Drain a late AXI response instead of dropping an accepted transaction.
     if(rd_fifo_rst_p) begin discard<=1;half_valid<=0;end
     if(launch) begin
       pending<=0;discard<=0;half_valid<=0;
       clip_active<=use_clip;clip_pair<=clip_compare;clip_segment<=0;
       compare_active<=!use_clip && (compare_enable || (ASPECT_SUPPORT && split_view));valid_active<=frame_valid;
       aspect_active<=!use_clip && ASPECT_SUPPORT && (compare_enable || split_view);
       motion_active<=!use_clip && ASPECT_SUPPORT && split_view && (motion_enable===1'b1);
       motion_reference<=motion_reference_valid===1'b1;
       read_motion_layout<=!use_clip && ASPECT_SUPPORT && split_view && (motion_enable===1'b1);
       read_hold_layout<=!use_clip && (hold_enable===1'b1) && frame_valid;
       same_frame<=REPEAT_ROW_FITS && !use_clip && ASPECT_SUPPORT && (compare_enable || split_view) && left_addr==right_addr;
       repeat_index<=0;
       read_split_layout<=use_clip ? clip_compare:ASPECT_SUPPORT && (compare_enable || split_view);read_bank<=left_addr[25:22];
       temporal_active<=!use_clip && temporal_enable && !compare_enable && !(ASPECT_SUPPORT && split_view) && frame_valid;
       base_previous<=previous_addr;base_older<=older_addr;temporal_bad<=0;
       base_left<=left_addr;base_right<=right_addr;row_offset<=0;row<=0;right_side<=0;
       address<=left_addr;
       remaining<=use_clip ? ROW_WORDS:(compare_enable || (ASPECT_SUPPORT && split_view)) ? ROW_WORDS:FRAME_WORDS;
       state<=1;read_error<=0;
     end else case(state)
       0:;
       1: if(discard || rd_fifo_rst_p) state<=0;
          else if(clip_active)begin
           if(!valid_active || !picture_row || (!clip_pair && clip_segment!=1))begin
            if(fifo_used<RD_FIFO_DEPTH-4)begin
             fifo_write<=1;fifo_data<=0;
             if(remaining==1)state<=8;else remaining<=remaining-1'b1;
            end
           end else if(fifo_used<RD_FIFO_DEPTH-(BURST_LEN+1)-4)begin request_beats<=planned_beats[8:0];state<=2;end
          end
          else if(!valid_active || (aspect_active && !picture_row)) begin
            if(fifo_used<RD_FIFO_DEPTH-4) begin
              fifo_write<=1;fifo_data<=0;
              if(remaining==1)begin
               if(aspect_active && row<IMAGE_HEIGHT-1)begin
                row<=row+1'b1;row_offset<=source_offset(row+1'b1);
                address<=base_left+source_offset(row+1'b1);remaining<=ROW_WORDS;right_side<=0;
               end else state<=0;
              end else remaining<=remaining-1'b1;
            end
          end else if(fifo_used<RD_FIFO_DEPTH-(BURST_LEN+1)-4) begin
            request_beats<=planned_beats[8:0];
            chunk_offset<=address-base_left;history_index<=0;current_index<=0;cache_phase<=0;temporal_bad<=0;
            spatial_address<=address+2*IMAGE_WIDTH;
            state<=(temporal_active || spatial_active || motion_active) ? 4:2;
          end
       2: if(arready) begin
            address<=address+(request_beats<<4);
            remaining<=remaining-request_beats;state<=3;
          end
       // Read two historical chunks, then the corresponding current chunk.
       // Even a cancelled frame must drain an already offered AXI transaction.
       4: if(arready) state<=5;
       5: if(accepted_r) begin
            fifo_data<=rdata;
            if(rresp!=0) begin temporal_bad<=1;read_error<=1;end
            history_index<=history_index+1'b1;
            if(rlast) begin
              history_index<=0;
              state<=(discard || rd_fifo_rst_p) ? 0:(spatial_active || motion_active) ? 2:6;
            end
          end
       6: if(arready) state<=7;
       7: if(accepted_r) begin
            fifo_data<=rdata;
            if(rresp!=0) begin temporal_bad<=1;read_error<=1;end
            history_index<=history_index+1'b1;
            if(rlast) state<=(discard || rd_fifo_rst_p) ? 0:2;
          end
       3: if(accepted_r) begin
            current_index<=current_index+1'b1;
            if(rresp!=0) read_error<=1;
            if(!discard && !rd_fifo_rst_p) begin
              if(clip_active)begin fifo_data<=rdata;fifo_write<=1;end
              else if(compare_active) begin
                if(!half_valid) begin half_word<=reduced;half_motion<=motion_bits;half_valid<=1;end
                else begin
                  fifo_data<={half_word,reduced};fifo_write<=1;half_valid<=0;
                  if(same_frame && !right_side)repeat_index<=repeat_index+1'b1;
                end
              end else begin
                fifo_data<=(temporal_active && !temporal_bad) ? smoothed:rdata;fifo_write<=1;
              end
            end
            if(rlast) begin
              if(discard || rd_fifo_rst_p) state<=0;
              else if(remaining!=0) state<=1;
              else if(clip_active)state<=8;
              else if(compare_active && !right_side) begin
                if(same_frame)begin right_side<=1;repeat_index<=0;state<=9;end
                else begin address<=base_right+row_offset;remaining<=ROW_WORDS;right_side<=1;state<=1;end
              end else if(compare_active && row<IMAGE_HEIGHT-1) begin
                row<=row+1'b1;row_offset<=aspect_active ? source_offset(row+1'b1):row_offset+IMAGE_WIDTH;
                address<=base_left+(aspect_active ? source_offset(row+1'b1):row_offset+IMAGE_WIDTH);
                remaining<=ROW_WORDS;right_side<=0;state<=1;
              end else state<=0;
            end
          end
       // Compact clip: centered native960x540, or two native frames side by side.
       8:if(discard || rd_fifo_rst_p)state<=0;
        else if(!valid_active || !picture_row || clip_segment==2)begin
         if(row==IMAGE_HEIGHT-1)state<=0;
         else begin
          row<=row+1'b1;state<=1;
          if(valid_active && row+1>=IMAGE_HEIGHT/4 && row+1<3*IMAGE_HEIGHT/4)begin
           clip_segment<=clip_pair ? 1:0;remaining<=clip_pair ? ROW_WORDS/2:ROW_WORDS/4;
           address<=base_left+(row+1-IMAGE_HEIGHT/4)*(IMAGE_WIDTH/2);
          end else begin clip_segment<=0;remaining<=ROW_WORDS;end
         end
        end else if(clip_segment==0)begin
         clip_segment<=1;remaining<=ROW_WORDS/2;address<=base_left+(row-IMAGE_HEIGHT/4)*(IMAGE_WIDTH/2);state<=1;
        end else begin
         clip_segment<=2;remaining<=clip_pair ? ROW_WORDS/2:ROW_WORDS/4;
         address<=base_right+(row-IMAGE_HEIGHT/4)*(IMAGE_WIDTH/2);state<=1;
        end
       // One synchronous RAM prefetch clock, then emit the cached row.
       // The four-word reserve covers the registered FIFO write in flight.
       9:if(discard || rd_fifo_rst_p)state<=0;
         else if(fifo_used<RD_FIFO_DEPTH-4)state<=10;
       10:if(discard || rd_fifo_rst_p)state<=0;
          else if(fifo_used<RD_FIFO_DEPTH-4)begin
            fifo_data<=history_pixel;fifo_write<=1;
            if(repeat_index==ROW_WORDS/2-1)begin
              repeat_index<=0;right_side<=0;
              if(row<IMAGE_HEIGHT-1)begin
                row<=row+1'b1;row_offset<=source_offset(row+1'b1);
                address<=base_left+source_offset(row+1'b1);remaining<=ROW_WORDS;state<=1;
              end else state<=0;
            end else begin repeat_index<=repeat_index+1'b1;state<=9;end
          end
       default:state<=0;
     endcase
   end
 end
endmodule
`endif

