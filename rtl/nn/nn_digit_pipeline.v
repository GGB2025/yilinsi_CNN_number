// Keep this dependency durable when Efinity rewrites the project source list.
`include "nn_preview_store.v"
// Live stream: locate on one frame, crop each stable box on a subsequent frame,
// run the reusable CNN, then publish the complete multi-digit result atomically.
module nn_digit_pipeline #(parameter WIDTH=1920,HEIGHT=1080,MAX_DIGITS=10)(
 input wire clk,rst_n,frame_start,in_valid,ink,preproc_fault,display_vsync,
 input wire [10:0] x,y,input wire [1:0] recognition_mode,input wire request_toggle,
 input wire [4:0] preview_x,preview_y,
 input wire [3:0] preview_slot,input wire preview_read_bank,
 output wire preview_bit,preview_valid,preview_bank,
 output reg busy,output reg [3:0] status,count,
 output reg [MAX_DIGITS*4-1:0] digits,output reg [MAX_DIGITS*44-1:0] boxes,
 output reg [MAX_DIGITS*8-1:0] confidences,
 output reg signed [31:0] latest_margin
);
 `include "nn_confidence.vh"
 localparam IDLE=0,CCL_START=1,CCL_WAIT=2,READ_BOX=3,RESIZE_START=4,RESIZE_WAIT=5,
  LOAD=6,LOAD_DONE=7,CNN_START=8,CNN_WAIT=9,VOTE_START=10,VOTE_WAIT=11,FINISH=12,WAIT_PRESENT=13;
 reg [3:0] state,box_index,work_count;
 reg last_request,ccl_start,res_start,acc_start,vote_update,vote_clear,any_accepted;
 reg [43:0] work_box;reg [MAX_DIGITS*44-1:0] work_boxes;reg [MAX_DIGITS*4-1:0] work_digits;
 reg [MAX_DIGITS*8-1:0] work_confidences;
 wire local_rst_n=rst_n && recognition_mode!=2 && !preproc_fault;
 wire ccl_done,ccl_overflow;wire [3:0] ccl_count;wire [43:0] ccl_box;
 wire [6:0] store_ra,store_wa;wire store_we;wire [15:0] store_data;
 reg [15:0] scratch[0:127],store_q;
 always @(posedge clk)begin store_q<=scratch[store_ra];if(store_we)scratch[store_wa]<=store_data;end
 digit_regions #(.WIDTH(WIDTH),.HEIGHT(HEIGHT),.MAX_DIGITS(MAX_DIGITS)) regions(
  .clk(clk),.rst_n(local_rst_n),.start(ccl_start),.frame_start(frame_start),.in_valid(in_valid),.ink(ink),.x(x),.y(y),.full_frame(1'b1),
  .store_q(store_q),.store_ra(store_ra),.store_wa(store_wa),.store_we(store_we),.store_data(store_data),
  .done(ccl_done),.overflow(ccl_overflow),.count(ccl_count),.read_index(box_index),.read_box(ccl_box));
 reg [9:0] load_index;reg [4:0] load_x,load_y;
 wire res_busy,res_done,res_valid,res_bit;
 box_to_28x28_resizer #(.WIDTH(WIDTH),.HEIGHT(HEIGHT)) resizer(
  .clk(clk),.rst_n(local_rst_n),.start(res_start),.frame_start(frame_start),.in_valid(in_valid),.ink(ink),.extra_dilate(1'b1),.x(x),.y(y),.box(work_box),
  .read_x(load_x),.read_y(load_y),.preview_x(5'd0),.preview_y(5'd0),.read_bit(res_bit),.preview_bit(),.busy(res_busy),.done(res_done),.valid(res_valid));
 wire preview_writable;
 wire preview_publish=state==FINISH || recognition_mode==2 || preproc_fault ||
  (state==CCL_WAIT && ccl_done && (ccl_overflow || ccl_count==0)) ||
  (state==RESIZE_WAIT && res_done && !res_valid);
 nn_preview_store previews(.clk(clk),.rst_n(rst_n),.display_vsync(display_vsync),
  .write_enable(state==LOAD && local_rst_n),.write_slot(box_index),.write_index(load_index),.write_bit(res_bit),
  .publish(preview_publish),.writable(preview_writable),.published_bank(preview_bank),
  .read_bank(preview_read_bank),.read_slot(preview_slot),.read_x(preview_x),.read_y(preview_y),.read_bit(preview_bit));
 assign preview_valid=count!=0;
 wire acc_busy,acc_done,raw_accepted;wire [3:0] raw_digit;wire signed [31:0] raw_margin;
 nn_digit_accel accelerator(.clk(clk),.rst_n(local_rst_n),.load_we(state==LOAD),.load_addr(load_index),.load_data(res_bit ? 8'd255:8'd0),.start(acc_start),
  .busy(acc_busy),.done(acc_done),.accepted(raw_accepted),.digit(raw_digit),.margin(raw_margin),.logits(),.trace_valid(),.trace_layer(),.trace_addr(),.trace_data());
 wire vote_done,vote_accepted;wire [3:0] voted_digit;
 nn_digit_vote #(.MAX_DIGITS(MAX_DIGITS)) voter(.clk(clk),.rst_n(local_rst_n),.clear(vote_clear),.update(vote_update),.bypass(recognition_mode==1),.slot(box_index),
  .raw_digit(raw_digit),.raw_accepted(raw_accepted),.box(work_box),.done(vote_done),.accepted(vote_accepted),.digit(voted_digit));
 always @(posedge clk or negedge rst_n)begin
  if(!rst_n)begin
   state<=IDLE;box_index<=0;work_count<=0;last_request<=0;ccl_start<=0;res_start<=0;acc_start<=0;vote_update<=0;vote_clear<=0;any_accepted<=0;
   work_box<=0;work_boxes<=0;work_digits<={MAX_DIGITS{4'hf}};work_confidences<={MAX_DIGITS{8'hff}};confidences<={MAX_DIGITS{8'hff}};load_index<=0;load_x<=0;load_y<=0;busy<=0;status<=0;count<=0;digits<={MAX_DIGITS{4'hf}};boxes<=0;latest_margin<=0;
  end else begin
   ccl_start<=0;res_start<=0;acc_start<=0;vote_update<=0;vote_clear<=0;
   if(recognition_mode==2 || preproc_fault)begin
    state<=WAIT_PRESENT;busy<=0;status<=preproc_fault ? 4'd5:4'd0;count<=0;digits<={MAX_DIGITS{4'hf}};confidences<={MAX_DIGITS{8'hff}};boxes<=0;last_request<=request_toggle;
   end else case(state)
    IDLE:if(preview_writable && (recognition_mode==0 || request_toggle!=last_request))begin
     busy<=1;status<=1;last_request<=request_toggle;work_boxes<=0;work_digits<={MAX_DIGITS{4'hf}};work_confidences<={MAX_DIGITS{8'hff}};any_accepted<=0;box_index<=0;state<=CCL_START;
    end
    CCL_START:begin ccl_start<=1;state<=CCL_WAIT;end
    CCL_WAIT:if(ccl_done)begin
     work_count<=ccl_count;
     if(ccl_overflow)begin busy<=0;status<=4;count<=0;digits<={MAX_DIGITS{4'hf}};boxes<=0;confidences<={MAX_DIGITS{8'hff}};state<=WAIT_PRESENT;vote_clear<=1;end
     else if(ccl_count==0)begin busy<=0;status<=3;count<=0;digits<={MAX_DIGITS{4'hf}};boxes<=0;confidences<={MAX_DIGITS{8'hff}};state<=WAIT_PRESENT;vote_clear<=1;end
     else state<=READ_BOX;
    end
    READ_BOX:begin work_box<=ccl_box;work_boxes[box_index*44 +:44]<=ccl_box;state<=RESIZE_START;end
    RESIZE_START:begin res_start<=1;state<=RESIZE_WAIT;end
    RESIZE_WAIT:if(res_done)begin
     if(!res_valid)begin busy<=0;status<=5;count<=0;digits<={MAX_DIGITS{4'hf}};boxes<=0;confidences<={MAX_DIGITS{8'hff}};state<=WAIT_PRESENT;end
     else begin load_index<=0;load_x<=0;load_y<=0;state<=LOAD;end
    end
    LOAD:if(load_index==783)state<=LOAD_DONE;
    else begin load_index<=load_index+1'b1;if(load_x==27)begin load_x<=0;load_y<=load_y+1'b1;end else load_x<=load_x+1'b1;end
    LOAD_DONE:state<=CNN_START;
    CNN_START:begin acc_start<=1;state<=CNN_WAIT;end
    CNN_WAIT:if(acc_done)begin latest_margin<=raw_margin;state<=VOTE_START;end
    VOTE_START:begin vote_update<=1;state<=VOTE_WAIT;end
    VOTE_WAIT:if(vote_done)begin
     work_digits[box_index*4 +:4]<=vote_accepted ? voted_digit:4'hf;
     work_confidences[box_index*8 +:8]<=vote_accepted && raw_accepted && voted_digit==raw_digit ? nn_confidence_bcd(raw_margin):8'hff;
     if(vote_accepted)any_accepted<=1;
     if(box_index+1'b1>=work_count)state<=FINISH;else begin box_index<=box_index+1'b1;state<=READ_BOX;end
    end
    FINISH:begin boxes<=work_boxes;digits<=work_digits;confidences<=work_confidences;count<=work_count;status<=any_accepted ? 4'd2:4'd6;busy<=0;state<=WAIT_PRESENT;end
    WAIT_PRESENT:if(preview_writable)state<=IDLE;
    default:begin busy<=0;state<=IDLE;end
   endcase
  end
 end
endmodule
