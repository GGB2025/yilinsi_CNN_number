`ifndef DIGIT_MAILBOX_V
`define DIGIT_MAILBOX_V
module digit_mailbox #(parameter W=20)(input wire src_clk,dst_clk,rst_n,input wire [W-1:0] value,output reg [W-1:0] snapshot,output wire settled);
 (* async_reg="true" *)reg [2:0] src_release,dst_release,rs,as_;
 reg request,ack;reg [W-1:0] payload,last;
 always @(posedge src_clk or negedge rst_n)if(!rst_n)src_release<=0;else src_release<={src_release[1:0],1'b1};
 always @(posedge dst_clk or negedge rst_n)if(!rst_n)dst_release<=0;else dst_release<={dst_release[1:0],1'b1};
 assign settled=request==as_[2] && value==last && src_release[2];
 always @(posedge src_clk or negedge src_release[2])begin
  if(!src_release[2])begin request<=0;payload<=0;last<=0;as_<=0;end
  else begin as_<={as_[1:0],ack};if(request==as_[2] && value!=last)begin payload<=value;last<=value;request<=!request;end end
 end
 always @(posedge dst_clk or negedge dst_release[2])begin
  if(!dst_release[2])begin snapshot<=0;ack<=0;rs<=0;end
  else begin rs<={rs[1:0],request};if(rs[2]!=ack)begin snapshot<=payload;ack<=rs[2];end end
 end
endmodule
`endif
