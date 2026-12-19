`ifndef NN_PREVIEW_STORE_V
`define NN_PREVIEW_STORE_V
// Two 10-slot banks, exactly 784 bits per slot, padded to 16384 x 1.
// Compact addressing uses shifts/adds only (784=512+256+16, 28=32-4).
// Canonical 1-write + independent synchronous-read SDP; no RAM reset/muxed Q.
// A published bank cannot be reused until the display's next rising VSYNC.
module nn_preview_store(
 input wire clk,rst_n,display_vsync,
 input wire write_enable,input wire [3:0] write_slot,
 input wire [9:0] write_index,input wire write_bit,publish,
 output reg writable,output reg published_bank,
 input wire read_bank,input wire [3:0] read_slot,
 input wire [4:0] read_x,read_y,output reg read_bit
);
 (* ram_style="block" *) reg pixels[0:16383];
 reg write_bank,pending,vs_d;
 function [13:0] slot_offset(input [3:0] slot);
  begin slot_offset=({10'd0,slot}<<9)+({10'd0,slot}<<8)+({10'd0,slot}<<4);end
 endfunction
 wire [13:0] wa=(write_bank ? 14'd7840:14'd0)+slot_offset(write_slot)+{4'd0,write_index};
 wire [13:0] row_offset=({9'd0,read_y}<<5)-({9'd0,read_y}<<2);
 wire [13:0] ra=read_slot<10 && read_x<28 && read_y<28 ?
  (read_bank ? 14'd7840:14'd0)+slot_offset(read_slot)+row_offset+{9'd0,read_x}:14'd0;
 always @(posedge clk)if(rst_n && writable && write_enable && write_slot<10 && write_index<784)pixels[wa]<=write_bit;
 always @(posedge clk)read_bit<=pixels[ra];
 always @(posedge clk or negedge rst_n)begin
  if(!rst_n)begin writable<=1;published_bank<=0;write_bank<=1;pending<=0;vs_d<=0;end
  else begin
   vs_d<=display_vsync;
   if(publish && writable)begin published_bank<=write_bank;writable<=0;pending<=1;end
   else if(display_vsync && !vs_d && pending)begin
    write_bank<=~published_bank;writable<=1;pending<=0;
   end
  end
 end
endmodule
`endif
