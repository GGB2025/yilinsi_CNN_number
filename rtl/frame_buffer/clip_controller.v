`ifndef CLIP_CONTROLLER_V
`define CLIP_CONTROLLER_V
// A new recording replaces the previous clip. Only frames begun after the request
// qualify. Clip frames are published after image+timestamp DDR write responses.
module clip_controller #(parameter A=32,CLK_HZ=100000000,DURATION_MS=10000,FPS=30,MAX_FRAMES=300,FULL_WORDS=129600,FULL_BASE=0,CLIP_BASE=32'h04000000,SLOT_SHIFT=19)(
 input wire clk,rst_n,command_valid,input wire [3:0] command_id,
 input wire [2:0] playback_options,
 input wire wr_begin,wr_done,wr_error,input wire [31:0] frame_words,input wire [3:0] committed_bank,
 input wire rd_begin,input wire dma_busy,dma_copy_done,dma_copy_error,dma_meta_done,dma_meta_error,
 input wire [13:0] dma_meta_stamp,input wire [8:0] dma_meta_tag,
 output reg copy_start,meta_start,output reg [A-1:0] copy_source,
 output reg [8:0] copy_index,meta_index,output reg [13:0] copy_stamp,
 output reg lease_valid,output reg [3:0] lease_bank,
 output wire clip_enable,clip_compare,output wire [A-1:0] left_addr,right_addr,
 output reg [8:0] saved_count,selected,output reg [3:0] status,record_seconds,
 output wire recording,output reg paused,output reg [1:0] mode);
 localparam MS_TICKS=CLK_HZ/1000,SAMPLE_TICKS=(CLK_HZ+FPS/2)/FPS;
 localparam IDLE=0,ARM=1,REC=2,DRAIN=3;
 reg [1:0] rec_state;reg released,capture_this;reg [31:0] writing_words;
 reg [13:0] record_ms,capture_stamp,play_ms;reg [9:0] second_ms;
 reg [26:0] ms_div,sample_div;reg due;reg [10:0] drain_ms;
 reg started,ended,was_video,next_valid,meta_wait,resume_seek;reg [13:0] next_stamp;
 reg [2:0] options_last;reg [1:0] play_div;reg preserve_time;
 wire reverse_=playback_options[2]===1'b1;
 wire [1:0] speed_=playback_options[1:0]===2'd2 ? 2'd3:playback_options[1:0]===2'd1 ? 2'd1:2'd0;
 wire [2:0] options_={reverse_,speed_};
 wire options_changed=options_!=options_last;
 wire [8:0] following_index=reverse_ ? selected-1'b1:selected+1'b1;
 wire has_following=reverse_ ? selected!=0:selected+1<saved_count;
 assign recording=rec_state!=IDLE;assign clip_enable=mode!=0 && saved_count!=0;assign clip_compare=mode==3;
 wire [8:0] left_index=mode==3 && selected!=0 ? selected-1'b1:selected;
 assign left_addr=CLIP_BASE+(left_index<<SLOT_SHIFT);assign right_addr=CLIP_BASE+(selected<<SLOT_SHIFT);
 wire ms_tick=ms_div==MS_TICKS-1;
 always @(posedge clk or negedge rst_n)begin
  if(!rst_n)begin
   rec_state<=IDLE;released<=1;capture_this<=0;writing_words<=0;record_ms<=0;capture_stamp<=0;play_ms<=0;options_last<=0;play_div<=0;preserve_time<=0;
   second_ms<=0;ms_div<=0;sample_div<=0;due<=0;drain_ms<=0;started<=0;ended<=0;was_video<=0;
   next_valid<=0;meta_wait<=0;resume_seek<=0;next_stamp<=0;copy_start<=0;meta_start<=0;copy_source<=0;copy_index<=0;meta_index<=0;copy_stamp<=0;
   lease_valid<=0;lease_bank<=0;saved_count<=0;selected<=0;status<=0;record_seconds<=0;paused<=1;mode<=0;
  end else begin
   copy_start<=0;meta_start<=0;
   options_last<=options_;
   if(rd_begin && mode==0)released<=1;
   if(wr_begin)begin capture_this<=0;writing_words<=frame_words;end
   if(rec_state==REC || rec_state==DRAIN || (mode==2 && started && !paused))begin
    if(ms_tick)ms_div<=0;else ms_div<=ms_div+1'b1;
   end
   if(rec_state==ARM && released && !dma_busy && wr_begin && frame_words==FULL_WORDS)begin
    rec_state<=REC;ms_div<=0;record_ms<=0;record_seconds<=0;second_ms<=0;
    sample_div<=SAMPLE_TICKS-1;due<=0;capture_this<=1;capture_stamp<=0;
   end
   if(rec_state==REC)begin
    if(sample_div==0)begin due<=1;sample_div<=SAMPLE_TICKS-1;end else sample_div<=sample_div-1'b1;
    if(wr_begin && (due || sample_div==0) && !lease_valid && !dma_busy && saved_count<MAX_FRAMES && frame_words==FULL_WORDS)begin capture_this<=1;capture_stamp<=record_ms;due<=0;end
    if(ms_tick)begin
     record_ms<=record_ms+1'b1;
     if(second_ms==999)begin second_ms<=0;record_seconds<=record_seconds+1'b1;end else second_ms<=second_ms+1'b1;
     if(record_ms==DURATION_MS-1)begin rec_state<=DRAIN;drain_ms<=0;due<=0;capture_this<=wr_begin ? 1'b0:capture_this;end
    end
   end
   if(wr_done && capture_this && recording)begin
    capture_this<=0;
    if(!wr_error && writing_words==FULL_WORDS && saved_count<MAX_FRAMES && !lease_valid && !dma_busy)begin
     lease_valid<=1;lease_bank<=committed_bank;copy_source<=FULL_BASE+({{(A-4){1'b0}},committed_bank}<<22);
     copy_index<=saved_count;copy_stamp<=capture_stamp;copy_start<=1;
    end else begin status<=9;rec_state<=DRAIN;drain_ms<=0;end
   end
   if(dma_copy_done && lease_valid)begin
    lease_valid<=0;
    if(dma_copy_error)begin status<=9;rec_state<=DRAIN;capture_this<=0;end
    else begin saved_count<=saved_count+1'b1;selected<=saved_count;end
   end
   if(rec_state==DRAIN)begin
    if(!lease_valid && !dma_busy && !capture_this)begin rec_state<=IDLE;if(status!=9)status<=saved_count!=0 ? 4'd2:4'd9;end
    else if(ms_tick)begin
     if(drain_ms==999 && !lease_valid && !dma_busy)begin rec_state<=IDLE;capture_this<=0;status<=9;end
     else if(drain_ms!=1023)drain_ms<=drain_ms+1'b1;
    end
   end
   if(mode==2)begin
    if(rd_begin && !started)begin started<=1;ms_div<=0;end
    if(started && !paused && ms_tick)begin
     if(play_div==speed_)begin
      play_div<=0;
      if(reverse_)begin
       if(play_ms==0)begin paused<=1;ended<=1;selected<=0;status<=11;end
       else play_ms<=play_ms-1'b1;
      end else if(play_ms==DURATION_MS-1)begin play_ms<=DURATION_MS;paused<=1;ended<=1;selected<=saved_count-1'b1;status<=11;end
      else play_ms<=play_ms+1'b1;
     end else play_div<=play_div+1'b1;
    end
    if(resume_seek && !meta_wait && !dma_busy)begin meta_index<=selected;meta_start<=1;meta_wait<=1;end
    else if(!resume_seek && !next_valid && !meta_wait && !dma_busy && status!=9 && has_following)begin meta_index<=reverse_ ? selected:following_index;meta_start<=1;meta_wait<=1;end
    if(dma_meta_done)begin
     meta_wait<=0;
     if(dma_meta_error)begin paused<=1;status<=9;resume_seek<=0;end
     else if(resume_seek && dma_meta_tag==selected)begin
      if(!preserve_time)play_ms<=dma_meta_stamp;
      preserve_time<=0;ms_div<=0;started<=0;paused<=0;resume_seek<=0;next_valid<=0;
     end
     else if(!resume_seek && dma_meta_tag==(reverse_ ? selected:following_index))begin next_stamp<=dma_meta_stamp;next_valid<=1;end
    end
    if(started && !paused && !ended && !resume_seek && next_valid &&
       (reverse_ ? play_ms<next_stamp:play_ms>=next_stamp))begin selected<=following_index;next_valid<=0;end
    // Mode changes only affect video. Re-anchor to the selected frame's own
    // timestamp and wait for a completed metadata transaction before resuming.
    if(options_changed && !command_valid)begin
     play_div<=0;next_valid<=0;paused<=1;resume_seek<=1;preserve_time<=1;started<=0;ended<=0;
     if(reverse_ && (selected==0 || ended))begin selected<=saved_count-1'b1;play_ms<=DURATION_MS-1;end
     else if(!reverse_ && ended)begin selected<=0;play_ms<=0;end
     status<=10;
    end
   end else if(dma_meta_done)meta_wait<=0;
   if(command_valid)begin
    case(command_id)
     6:if(!recording)begin
      rec_state<=ARM;mode<=0;released<=!clip_enable;saved_count<=0;selected<=0;status<=1;
      paused<=1;started<=0;ended<=0;record_seconds<=0;record_ms<=0;ms_div<=0;capture_this<=0;resume_seek<=0;next_valid<=0;meta_wait<=0;
     end
     10,13:if(recording)status<=1;
      else if(saved_count==0)status<=3;
      else begin
       mode<=command_id==13 ? 2'd2:2'd1;selected<=command_id==13 && reverse_ ? saved_count-1'b1:9'd0;paused<=command_id!=13;
       play_ms<=command_id==13 && reverse_ ? DURATION_MS-1:0;play_div<=0;preserve_time<=command_id==13 && reverse_;started<=0;ended<=0;resume_seek<=command_id==13 && reverse_;was_video<=command_id==13;next_valid<=0;meta_wait<=0;ms_div<=0;
       status<=command_id==13 ? 4'd10:4'd7;
      end
     0:if(!recording && (mode==2 || (mode==3 && was_video)))begin
      mode<=2;
      if(ended)begin selected<=reverse_ ? saved_count-1'b1:9'd0;play_ms<=reverse_ ? DURATION_MS-1:0;play_div<=0;preserve_time<=reverse_;started<=0;ended<=0;paused<=reverse_;resume_seek<=reverse_;next_valid<=0;meta_wait<=0;status<=10;end
      else if(mode==3)begin paused<=1;resume_seek<=1;preserve_time<=0;next_valid<=0;meta_wait<=0;status<=10;end
      else begin paused<=!paused;status<=paused ? 4'd10:4'd11;end
     end
     7:if(recording)status<=1;
      else if(saved_count<2)status<=4;
      else begin mode<=3;was_video<=mode==2 || (mode==3 && was_video);paused<=1;if(selected==0)selected<=1;status<=8;end
     11:if(saved_count==0)status<=3;
      else if(selected+1<saved_count)begin selected<=selected+1'b1;status<=mode==3 ? 4'd8:4'd7;next_valid<=0;end else status<=6;
     12:if(saved_count==0)status<=3;
      else if(selected>(mode==3 ? 1:0))begin selected<=selected-1'b1;status<=mode==3 ? 4'd8:4'd7;next_valid<=0;end else status<=5;
     1,2,3,9,14,15:begin mode<=0;paused<=1;started<=0;next_valid<=0;resume_seek<=0;end
     default:;
    endcase
   end

  end
 end
endmodule
`endif


