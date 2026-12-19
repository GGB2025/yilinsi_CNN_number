// Include inside a module. Display heuristic, not a calibrated probability.
// Shift/add only. Exact anchors: <=0 ->00, 8565 ->60, >=34000 ->99.
function [7:0] nn_confidence_bcd;
 input signed [31:0] value;
 reg [31:0] delta,scaled;reg [7:0] percent,tens,units;integer k;
 begin
  delta=0;scaled=0;
  if(value<=0)percent=0;
  else if(value>=34000)percent=99;
  else if(value<8565)begin scaled=(value<<3)-value;percent=scaled[17:10];end
  else begin
   delta=value-8565;scaled=delta+(delta>>1)+(delta>>4)+(delta>>6);
   percent=8'd60+{2'd0,scaled[15:10]};if(percent>99)percent=99;
  end
  tens=0;for(k=1;k<=9;k=k+1)if(percent>=k*10)tens=k;
  units=percent-((tens<<3)+(tens<<1));
  nn_confidence_bcd={tens[3:0],units[3:0]};
 end
endfunction
