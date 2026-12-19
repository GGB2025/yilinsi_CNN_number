`ifndef REPLAY_BANK_MANAGER_V
`define REPLAY_BANK_MANAGER_V
// Sixteen 4-MiB regions: eight pinned snapshots and spare live/read regions.
// All ownership changes run in the AXI clock domain. Only committed full frames
// become visible. Both active reader banks stay protected until the next launch.
module replay_bank_manager #(
 parameter SNAPSHOTS=1,ADDR_WIDTH=32, START_ADDR=0, BANK_SHIFT=22,
 parameter FRAME_WORDS=129600,LEASE_SUPPORT=0
)(
 input wire clk,rst_n,command_valid,
 input wire [3:0] command_id,
 input wire wr_begin,wr_done,wr_error,
 input wire [31:0] frame_words,
 input wire rd_begin,
 input wire motion_read,hold_frame,hold_refresh,
 output wire motion_reference_valid,hold_valid,
 input wire copy_lease_valid,reader_bypass,input wire [3:0] copy_lease_bank,output wire [3:0] committed_bank,
 output wire [ADDR_WIDTH-1:0] wr_addr,rd_left_addr,rd_right_addr,
 output wire rd_compare,rd_valid,rd_temporal,
 output wire [ADDR_WIDTH-1:0] rd_previous_addr,rd_older_addr,
 output reg [1:0] view_mode,
 output reg [3:0] saved_count,status,
 output reg [2:0] selected,
 output reg capture_busy
);
 
 reg [3:0] history[0:7];
 reg [2:0] oldest;
 reg [3:0] wr_target,writing_bank,latest_bank,reading_left,reading_right;
 assign committed_bank=writing_bank;
 reg reading_valid,reading_compare,latest_valid;
 reg [3:0] live_previous,live_older,reading_previous,reading_older;
 reg previous_valid,older_valid,reading_temporal,denoise_live;
 reg held_valid,refresh_last;reg [3:0] held_bank;
 wire hold_=hold_frame===1'b1;
 wire refresh_=hold_refresh===1'b1;
 assign hold_valid=hold_ && held_valid;
 assign motion_reference_valid=latest_valid && previous_valid;
 reg [31:0] writing_words;
 reg capture_for_analysis;
 wire [2:0] selected_slot=oldest+selected;
 wire [2:0] previous_slot=oldest+selected-3'd1;
 wire [3:0] selected_bank=history[selected_slot];
 wire [3:0] previous_bank=history[previous_slot];
 wire [3:0] target_left=hold_ && held_valid ? held_bank:(view_mode==0 || saved_count==0) ? latest_bank :
                          (view_mode==2 && selected!=0) ? previous_bank : selected_bank;
 wire [3:0] target_right=(view_mode==2 && selected!=0) ? selected_bank:target_left;
 assign wr_addr=START_ADDR+({{(ADDR_WIDTH-4){1'b0}},wr_target}<<BANK_SHIFT);
 assign rd_left_addr=START_ADDR+({{(ADDR_WIDTH-4){1'b0}},target_left}<<BANK_SHIFT);
 assign rd_right_addr=START_ADDR+({{(ADDR_WIDTH-4){1'b0}},target_right}<<BANK_SHIFT);
 assign rd_previous_addr=START_ADDR+({{(ADDR_WIDTH-4){1'b0}},live_previous}<<BANK_SHIFT);
 assign rd_older_addr=START_ADDR+({{(ADDR_WIDTH-4){1'b0}},(older_valid ? live_older:live_previous)}<<BANK_SHIFT);
 assign rd_temporal=view_mode==0 && latest_valid && previous_valid && denoise_live;
 assign rd_compare=view_mode==2 && saved_count>=2 && selected!=0;
 assign rd_valid=view_mode==0 ? latest_valid : saved_count!=0;
 reg [15:0] protected_mask;
 reg [3:0] free_bank;
 reg free_found;
 integer i;
 always @(*) begin
   protected_mask=16'b0;
   if(LEASE_SUPPORT && copy_lease_valid)protected_mask[copy_lease_bank]=1;
   protected_mask[writing_bank]=1;
   protected_mask[wr_target]=1;
   if(latest_valid) protected_mask[latest_bank]=1;
   if(previous_valid) protected_mask[live_previous]=1;
   if(older_valid) protected_mask[live_older]=1;
   if(hold_ && held_valid)protected_mask[held_bank]=1;
   if(reading_valid) begin
     protected_mask[reading_left]=1;
     if(reading_compare) protected_mask[reading_right]=1;
     if(reading_temporal) begin
       protected_mask[reading_previous]=1;protected_mask[reading_older]=1;
     end
   end
   if(rd_valid) begin protected_mask[target_left]=1;protected_mask[target_right]=1;end
   for(integer k=0;k<8;k=k+1)
     if(k<saved_count) protected_mask[history[(oldest+k)&7]]=1;
   free_bank=0;free_found=0;
   for(integer k=0;k<16;k=k+1)
     if(!protected_mask[k] && !free_found) begin free_bank=k;free_found=1;end
 end
 always @(posedge clk or negedge rst_n) begin
   if(!rst_n) begin
     oldest<=0;saved_count<=0;selected<=0;capture_busy<=0;status<=0;view_mode<=0;
     wr_target<=0;writing_bank<=0;latest_bank<=1;reading_left<=1;reading_right<=1;
     reading_valid<=0;reading_compare<=0;latest_valid<=0;writing_words<=0;
     live_previous<=1;live_older<=1;reading_previous<=1;reading_older<=1;
     previous_valid<=0;older_valid<=0;reading_temporal<=0;denoise_live<=0;capture_for_analysis<=0;
     held_valid<=0;held_bank<=0;refresh_last<=0;
     for(i=0;i<8;i=i+1) history[i]<=0;
   end else begin
     refresh_last<=refresh_;
     if(!hold_ || refresh_!=refresh_last)held_valid<=0;
     if(hold_ && rd_begin && (!held_valid || refresh_!=refresh_last) && latest_valid)begin held_bank<=latest_bank;held_valid<=1;end
     if(rd_begin) begin
       reading_left<=target_left;reading_right<=target_right;
       reading_valid<=rd_valid && !(LEASE_SUPPORT && reader_bypass);reading_compare<=rd_compare;
       reading_temporal<=rd_temporal || ((motion_read===1'b1) && previous_valid);reading_previous<=live_previous;
       reading_older<=older_valid ? live_older:live_previous;
     end
     if(wr_begin) begin writing_bank<=wr_target;writing_words<=frame_words;end
     if(wr_done) begin
       if(!wr_error && writing_words==FRAME_WORDS) begin
         live_older<=live_previous;older_valid<=previous_valid;
         live_previous<=latest_bank;previous_valid<=latest_valid;
         latest_bank<=writing_bank;latest_valid<=1;
         if(capture_busy) begin
           if(saved_count<8) begin
             history[(oldest+saved_count)&7]<=writing_bank;
             selected<=saved_count[2:0];saved_count<=saved_count+1'b1;
           end else begin
             history[oldest]<=writing_bank;oldest<=oldest+1'b1;selected<=7;
           end
           capture_busy<=0;status<=2;
           if(capture_for_analysis)view_mode<=1;capture_for_analysis<=0;
         end
       end else if(capture_busy) begin capture_busy<=0;status<=9;capture_for_analysis<=0;end
       if(free_found) wr_target<=free_bank;
       else begin status<=9;capture_busy<=0;end
     end
     // Completion wins over a simultaneous UI request; normal key presses are
     // many milliseconds apart. A new capture request stays armed for next frame.
     if(command_valid) begin
       case(command_id)
         1,14: begin view_mode<=0;denoise_live<=0;capture_for_analysis<=0;end
         2,3,9: begin view_mode<=0;denoise_live<=1;capture_for_analysis<=0;end
         8,13: if(view_mode==1 && saved_count!=0 && !capture_busy)begin status<=7;denoise_live<=0;end
               else if(!capture_busy)begin capture_busy<=1;status<=1;view_mode<=0;denoise_live<=0;capture_for_analysis<=1;end
         6: if(!capture_busy) begin capture_busy<=1;status<=1;view_mode<=0;denoise_live<=0;capture_for_analysis<=0;end
         10: if(saved_count!=0) begin view_mode<=1;selected<=saved_count-1'b1;status<=7;end
             else status<=3;
         7: if(saved_count>=2) begin
                view_mode<=2;if(selected==0) selected<=1;status<=8;
             end else status<=4;
         11: if(saved_count==0) status<=3;
             else if(selected+1<saved_count) begin selected<=selected+1'b1;status<=7;end
             else status<=6;
         12: if(saved_count==0) status<=3;
             else if(selected>(view_mode==2 ? 1:0)) begin selected<=selected-1'b1;status<=7;end
             else status<=5;
         default:;
       endcase
     end
     //The current menu stores photos/video in clip slots. With OCR enabled,
     //retire the unused native eight-snapshot/temporal-view state explicitly.
     if(!SNAPSHOTS)begin view_mode<=0;capture_busy<=0;saved_count<=0;status<=0;selected<=0;oldest<=0;denoise_live<=0;capture_for_analysis<=0;end
   end
 end
endmodule
`endif

