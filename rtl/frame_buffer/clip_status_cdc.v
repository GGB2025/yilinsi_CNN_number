`ifndef CLIP_STATUS_CDC_V
`define CLIP_STATUS_CDC_V
// Coalescing mailbox: payload stays fixed until ACK; latest snapshot is resent.
module clip_status_cdc #(parameter W=28)(input wire src_clk,dst_clk,rst_n,input wire [W-1:0] value,output reg [W-1:0] snapshot);
 reg request,ack;reg [W-1:0] payload,last;
 (* async_reg="true" *)reg [2:0] rs,as_;
 always @(posedge src_clk or negedge rst_n)begin
  if(!rst_n)begin request<=0;as_<=0;payload<=0;last<=0;end
  else begin as_<={as_[1:0],ack};if(request==as_[2] && value!=last)begin payload<=value;last<=value;request<=!request;end end
 end
 always @(posedge dst_clk or negedge rst_n)begin
  if(!rst_n)begin rs<=0;ack<=0;snapshot<=0;end
  else begin rs<={rs[1:0],request};if(rs[2]!=ack)begin snapshot<=payload;ack<=rs[2];end end
 end
endmodule
`endif
