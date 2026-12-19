`ifndef REPLAY_COMMAND_CDC_V
`define REPLAY_COMMAND_CDC_V
// Toggle/ack mailbox. Payload remains stable until the receiving clock acks.
module replay_command_cdc(
 input wire src_clk,dst_clk,src_rst_n,dst_rst_n,src_valid,
 input wire [3:0] src_id,
 output wire src_ready,
 output reg dst_valid,
 output reg [3:0] dst_id
);
 reg request,ack;
 reg [3:0] payload;
 (* async_reg="true" *) reg [2:0] request_sync,ack_sync;
 assign src_ready=request==ack_sync[2];
 always @(posedge src_clk or negedge src_rst_n) begin
   if(!src_rst_n) begin request<=0;payload<=0;ack_sync<=0;end
   else begin
     ack_sync<={ack_sync[1:0],ack};
     if(src_valid && src_ready) begin payload<=src_id;request<=~request;end
   end
 end
 always @(posedge dst_clk or negedge dst_rst_n) begin
   if(!dst_rst_n) begin request_sync<=0;ack<=0;dst_valid<=0;dst_id<=0;end
   else begin
     request_sync<={request_sync[1:0],request};dst_valid<=0;
     if(request_sync[2]!=ack) begin dst_id<=payload;dst_valid<=1;ack<=request_sync[2];end
   end
 end
endmodule
`endif
