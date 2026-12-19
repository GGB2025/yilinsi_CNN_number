`ifndef DIGIT_REGIONS_V
`define DIGIT_REGIONS_V
// Label horizontal runs with 8-connectivity, then read each live root once.
 // The result is an index list into the existing label bounds, in reading order.
module digit_regions #(parameter WIDTH=1920,HEIGHT=1080,MAX_DIGITS=10)(
 input wire clk,rst_n,start,frame_start,in_valid,ink,input wire [10:0] x,y,
 input wire full_frame,input wire [15:0] store_q,
 output wire [6:0] store_ra,store_wa,output wire store_we,output wire [15:0] store_data,
 output reg done,overflow,output wire [3:0] count,
 input wire [3:0] read_index,output wire [43:0] read_box);
 localparam IDLE=0,ARM=1,NEXT=2,READ_L=3,READ_R=4,COMPARE=5,MERGE=6,
            WRITE_L=7,WRITE_R=8,ALLOC=9,FIND_SLOT=10,MERGE_COMMIT=11,
            COLLECT=12,COLLECT_TEST=13,COLLECT_SAVE=14,SORT_BEGIN=15,SORT_LEFT=16,
            SORT_RIGHT=17,SORT_ORDER=18,SORT_SWAP=19,SORT_ADVANCE=20,FINISH=21,UPDATE_ROOT=22,
            CHECK_SLOT=23,COMMIT_SLOT=24;
 reg [4:0] state;
 reg scanning,finished,run_active;
 reg [10:0] first_x,last_x,run_y;
 wire sample=scanning && !frame_start && in_valid && ink;
 wire close_run=scanning && run_active &&
                (frame_start || !in_valid || !ink || y!=run_y || x>{1'b0,last_x}+12'd1);
 wire [32:0] queue[0:7];
 reg [2:0] wp,rp;
 wire [32:0] queue_head=queue[rp];
 reg [3:0] queued;
 wire pop=state==NEXT && queued!=0;
 wire push=close_run && (queued<8 || pop);

 reg [10:0] a,b,row_y,previous_y;
 reg have_row,bank,use_previous;
 reg [5:0] written,previous_count,scan_pos,left_cursor;
 reg [10:0] old_left;
 reg [3:0] old_label,root,slot,merge_source;
 wire [3:0] alias_of[0:15];
 wire [10:0] label_row[0:15];
 reg [15:0] used,allocated;
 reg have_root,discard_run;

 assign store_ra={~bank,scan_pos[4:0],state==READ_R};
 assign store_wa={bank,written[4:0],state==WRITE_R};
 assign store_we=(state==WRITE_L || state==WRITE_R) && written<32 && !discard_run;
 assign store_data=state==WRITE_L ? {1'b0,root,a}:{5'd0,b};
 wire [3:0] other_root=alias_of[old_label];
 wire [3:0] order[0:15];
 reg [4:0] qualified_count;
 localparam [3:0] OUTPUT_CAPACITY=MAX_DIGITS;
 assign count=qualified_count>OUTPUT_CAPACITY ? OUTPUT_CAPACITY:qualified_count[3:0];
 reg [3:0] sort_pair,sort_limit,first_label,second_label;
 reg [43:0] first_box,second_box;
 reg [21:0] first_area,max_area;reg measure_max;
 reg keep_candidate,reuse_slot;
 wire [3:0] read_slot=(state==FIND_SLOT || state==COLLECT) ? slot:
  state==SORT_LEFT ? order[sort_pair]:
  state==SORT_RIGHT ? order[sort_pair+4'd1]:
  state==IDLE ? order[read_index]:root;
 wire [43:0] bounds[0:15];
 wire [21:0] areas[0:15];
 wire [43:0] current_bounds=bounds[read_slot],merge_bounds=bounds[other_root];
 assign read_box=current_bounds;

 function is_glyph(input [43:0] box,input full_);
  reg [11:0] w,h,min_height;
  begin
   w={1'b0,box[21:11]}-{1'b0,box[10:0]}+1'b1;
   h={1'b0,box[43:33]}-{1'b0,box[32:22]}+1'b1;
   min_height=(WIDTH<HEIGHT ? WIDTH:HEIGHT)/16;
   // Label-blind geometry: include horizontal thin strokes, reject extreme
   // aspect ratios/frame shadows; no class-conditioned orientation rules.
   is_glyph=w>=2 && h>=2 && (w>h ? w:h)>=min_height &&
    w*5<=WIDTH*4 && h*5<=HEIGHT*4 && {6'd0,w}<={h,6'd0} && {6'd0,h}<={w,6'd0} &&
    box[10:0]!=0 && box[32:22]!=0 && box[21:11]!=WIDTH-1 && box[43:33]!=HEIGHT-1;
  end
 endfunction
 // Preserve qualified completed roots for output. Reuse aliases and
 // completed specks after both row buffers have stopped referring to them.
 wire can_reuse=!allocated[slot] ||
  (!used[slot] && {1'b0,label_row[slot]}+12'd1<row_y) ||
  (used[slot] && {1'b0,first_box[43:33]}+12'd1<row_y && !is_glyph(first_box,full_frame));
 wire new_root=state==COMMIT_SLOT && reuse_slot;
 wire merge_root=state==MERGE_COMMIT;
 wire add_run=state==UPDATE_ROOT;
 wire [3:0] write_slot=new_root ? slot:root;
 reg [43:0] pending_bounds;
 wire [43:0] write_bounds=new_root ? {row_y,row_y,b,a}:pending_bounds;

 wire [11:0] overlap_start=first_box[32:22]>second_box[32:22] ? first_box[32:22]:second_box[32:22];
 wire [11:0] overlap_end=first_box[43:33]<second_box[43:33] ? first_box[43:33]:second_box[43:33];
 wire [11:0] first_height={1'b0,first_box[43:33]}-{1'b0,first_box[32:22]}+1'b1;
 wire [11:0] second_height={1'b0,second_box[43:33]}-{1'b0,second_box[32:22]}+1'b1;
 wire same_row=overlap_end>=overlap_start &&
  ({1'b0,overlap_end}-{1'b0,overlap_start}+13'd1)*2>=(first_height<second_height ? first_height:second_height);
 wire swap_pair=same_row ? first_box[10:0]>second_box[10:0]:first_box[32:22]>second_box[32:22];
 integer i;
 for(genvar k=0;k<16;k=k+1)begin: label_bank
  reg [43:0] box;
  reg [21:0] area;
  reg [3:0] alias_reg,order_reg;reg [10:0] row_reg;
  // These tiny multi-access control tables are discrete registers, not RAM.
  always @(posedge clk)begin
   if(state==MERGE_COMMIT && allocated[k] && alias_reg==merge_source)alias_reg<=root;
   else if(state==COMMIT_SLOT && reuse_slot && slot==k)alias_reg<=slot;
   if(state==WRITE_R && !discard_run && written<32 && root==k)row_reg<=row_y;
   if(state==COLLECT_SAVE && !measure_max && keep_candidate &&
      (({1'b0,first_area}<<1)+{1'b0,first_area})>={1'b0,max_area} && qualified_count[3:0]==k)order_reg<=slot;
   else if(state==SORT_SWAP)begin
    if(sort_pair==k)order_reg<=second_label;
    else if(sort_pair+4'd1==k)order_reg<=first_label;
   end
  end
  assign alias_of[k]=alias_reg;assign order[k]=order_reg;assign label_row[k]=row_reg;
  always @(posedge clk)if((new_root || merge_root || add_run) && write_slot==k)box<=write_bounds;
  always @(posedge clk)if(write_slot==k)begin
   if(new_root)area<={11'd0,b}-{11'd0,a}+22'd1;
   else if(merge_root)area<=areas[root]+areas[merge_source];
   else if(add_run)area<=areas[root]+{11'd0,b}-{11'd0,a}+22'd1;
  end
  assign bounds[k]=box;
  assign areas[k]=area;
 end
 for(genvar q=0;q<8;q=q+1)begin: run_queue_register
  reg [32:0] value;
  always @(posedge clk)if(push && wp==q)value<={run_y,last_x,first_x};
  assign queue[q]=value;
 end

 always @(posedge clk or negedge rst_n)begin
  if(!rst_n)begin
   state<=IDLE;scanning<=0;finished<=0;run_active<=0;first_x<=0;last_x<=0;run_y<=0;
   wp<=0;rp<=0;queued<=0;done<=0;overflow<=0;qualified_count<=0;
   a<=0;b<=0;row_y<=0;previous_y<=0;have_row<=0;bank<=0;use_previous<=0;
   written<=0;previous_count<=0;scan_pos<=0;left_cursor<=0;old_left<=0;old_label<=0;
   root<=0;slot<=0;merge_source<=0;allocated<=0;used<=0;have_root<=0;discard_run<=0;
   pending_bounds<=0;sort_pair<=0;sort_limit<=0;first_label<=0;second_label<=0;
   first_box<=0;second_box<=0;keep_candidate<=0;reuse_slot<=0;
   first_area<=0;max_area<=0;measure_max<=1;
  end else begin
   done<=0;
   if(push)wp<=wp+1'b1;
   if(pop)rp<=rp+1'b1;
   case({push,pop})
    2'b10:queued<=queued+1'b1;
    2'b01:queued<=queued-1'b1;
    default:;
   endcase
   if(scanning)begin
    if(close_run)begin run_active<=0;if(!push)overflow<=1;end
    if(sample)begin
     if(!run_active || close_run)begin first_x<=x;run_y<=y;end
     last_x<=x;run_active<=1;
    end
    if(frame_start)begin scanning<=0;finished<=1;end
   end
   case(state)
    IDLE:if(start)state<=ARM;
    ARM:if(frame_start)begin
     scanning<=1;finished<=0;run_active<=0;queued<=0;wp<=0;rp<=0;
     overflow<=0;qualified_count<=0;used<=0;allocated<=0;
     max_area<=0;measure_max<=1;
     have_row<=0;written<=0;previous_count<=0;left_cursor<=0;state<=NEXT;
    end
    NEXT:if(pop)begin
     {row_y,b,a}<=queue[rp];have_root<=0;discard_run<=0;
     if(!have_row || queue_head[32:22]!=previous_y)begin
      use_previous<=have_row && queue_head[32:22]=={1'b0,previous_y}+12'd1;
      previous_count<=written;written<=0;bank<=~bank;left_cursor<=0;scan_pos<=0;
      have_row<=1;previous_y<=queue_head[32:22];
      state<=have_row && written!=0 && queue_head[32:22]=={1'b0,previous_y}+12'd1 ? READ_L:ALLOC;
     end else begin
      scan_pos<=left_cursor;
      state<=use_previous && left_cursor<previous_count ? READ_L:ALLOC;
     end
    end else if(finished)begin slot<=0;state<=COLLECT;end
    READ_L:state<=READ_R;
    READ_R:begin {old_label,old_left}<=store_q[14:0];state<=COMPARE;end
    COMPARE:begin
     if({1'b0,old_left}>{1'b0,b}+12'd1)state<=ALLOC;
     else if({1'b0,store_q[10:0]}+12'd1<{1'b0,a})begin
      left_cursor<=scan_pos+1'b1;
      if(scan_pos+1'b1>=previous_count)state<=ALLOC;
      else begin scan_pos<=scan_pos+1'b1;state<=READ_L;end
     end else state<=MERGE;
    end
    MERGE:begin
     if(have_root && other_root!=root)begin
      merge_source<=other_root;
      pending_bounds<={
       current_bounds[43:33]>merge_bounds[43:33] ? current_bounds[43:33]:merge_bounds[43:33],
       current_bounds[32:22]<merge_bounds[32:22] ? current_bounds[32:22]:merge_bounds[32:22],
       current_bounds[21:11]>merge_bounds[21:11] ? current_bounds[21:11]:merge_bounds[21:11],
       current_bounds[10:0]<merge_bounds[10:0] ? current_bounds[10:0]:merge_bounds[10:0]};
      state<=MERGE_COMMIT;
     end else begin
      root<=other_root;have_root<=1;
      if(scan_pos+1'b1>=previous_count)state<=ALLOC;
      else begin scan_pos<=scan_pos+1'b1;state<=READ_L;end
     end
    end
    MERGE_COMMIT:begin
     used[merge_source]<=0;
     if(scan_pos+1'b1>=previous_count)state<=ALLOC;
     else begin scan_pos<=scan_pos+1'b1;state<=READ_L;end
    end
    ALLOC:if(have_root)begin
     pending_bounds<={row_y,current_bounds[32:22],
       b>current_bounds[21:11] ? b:current_bounds[21:11],
       a<current_bounds[10:0] ? a:current_bounds[10:0]};
     state<=UPDATE_ROOT;
    end else begin slot<=0;state<=FIND_SLOT;end
    UPDATE_ROOT:state<=WRITE_L;
    // Keep the sort/read address mux outside the label-bank write enable path.
    FIND_SLOT:begin first_box<=current_bounds;state<=CHECK_SLOT;end
    CHECK_SLOT:begin reuse_slot<=can_reuse;state<=COMMIT_SLOT;end
    COMMIT_SLOT:if(reuse_slot)begin
     root<=slot;used[slot]<=1;allocated[slot]<=1;
     state<=WRITE_L;
    end else if(slot==15)begin discard_run<=1;overflow<=1;state<=WRITE_L;end
    else begin slot<=slot+1'b1;state<=FIND_SLOT;end
    WRITE_L:state<=WRITE_R;
    WRITE_R:begin
     if(!discard_run)begin
      if(written<32)begin written<=written+1'b1;end
      else overflow<=1;
     end
     state<=NEXT;
    end
    COLLECT:begin first_box<=current_bounds;first_area<=areas[read_slot];state<=COLLECT_TEST;end
    COLLECT_TEST:begin
     keep_candidate<=used[slot] && is_glyph(first_box,full_frame) && first_area>=(WIDTH*HEIGHT/20000>100 ? WIDTH*HEIGHT/20000:100);
     if(measure_max && used[slot] && is_glyph(first_box,full_frame) && first_area>max_area)max_area<=first_area;
     state<=COLLECT_SAVE;
    end
    COLLECT_SAVE:begin
     if(!measure_max && keep_candidate && (({1'b0,first_area}<<1)+{1'b0,first_area})>={1'b0,max_area})begin
      qualified_count<=qualified_count+1'b1;
     end
     if(slot==15)begin
      if(measure_max)begin measure_max<=0;slot<=0;state<=COLLECT;end else state<=SORT_BEGIN;
     end else begin slot<=slot+1'b1;state<=COLLECT;end
    end
    SORT_BEGIN:if(qualified_count<2)state<=FINISH;
    else begin sort_pair<=0;sort_limit<=qualified_count[3:0]-1'b1;state<=SORT_LEFT;end
    SORT_LEFT:begin
     first_box<=current_bounds;first_label<=order[sort_pair];state<=SORT_RIGHT;
    end
    SORT_RIGHT:begin
     second_box<=current_bounds;second_label<=order[sort_pair+4'd1];state<=SORT_ORDER;
    end
    SORT_ORDER:state<=swap_pair ? SORT_SWAP:SORT_ADVANCE;
    SORT_SWAP:begin
     state<=SORT_ADVANCE;
    end
    SORT_ADVANCE:begin
     if(sort_pair+4'd1<sort_limit)begin sort_pair<=sort_pair+1'b1;state<=SORT_LEFT;end
     else if(sort_limit>1)begin sort_pair<=0;sort_limit<=sort_limit-1'b1;state<=SORT_LEFT;end
     else state<=FINISH;
    end
    FINISH:begin done<=1;if(qualified_count>MAX_DIGITS)overflow<=1;state<=IDLE;end
    default:state<=IDLE;
   endcase
  end
 end
endmodule
`endif
