`ifndef FRAME_WRITE_COMMIT_V
`define FRAME_WRITE_COMMIT_V
// Publish a completed frame only after the last W beat AND all B responses.
module frame_write_commit(
 input wire clk,rst_n,frame_begin,
 input wire aw_accept,last_frame_beat,b_accept,
 output reg frame_done
);
reg [15:0] outstanding;
reg last_sent,reported;
always @(posedge clk or negedge rst_n) begin
 if(!rst_n) begin outstanding<=0;last_sent<=0;reported<=0;frame_done<=0;end
 else begin
  frame_done<=0;
  case({aw_accept,b_accept})
   2'b10: outstanding<=outstanding+1'b1;
   2'b01: if(outstanding!=0) outstanding<=outstanding-1'b1;
   default: outstanding<=outstanding;
  endcase
  if(frame_begin) begin last_sent<=0;reported<=0;end
  else begin
   if(last_frame_beat) last_sent<=1;
   if(last_sent && outstanding==0 && !reported) begin
    frame_done<=1;reported<=1;
   end
  end
 end
end
endmodule
`endif
