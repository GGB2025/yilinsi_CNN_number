// Three-observation majority per reading-order slot, reset after large movement.
module nn_digit_vote #(parameter MAX_DIGITS=10)(
 input wire clk,rst_n,clear,update,bypass,input wire [3:0] slot,raw_digit,
 input wire raw_accepted,input wire [43:0] box,
 output reg done,accepted,output reg [3:0] digit
);
 wire [3:0] previous1[0:MAX_DIGITS-1],previous2[0:MAX_DIGITS-1];
 wire [1:0] seen[0:MAX_DIGITS-1];wire [43:0] old_box[0:MAX_DIGITS-1];
 wire [43:0] previous_box=old_box[slot];
 wire [10:0] dx=box[10:0]>previous_box[10:0] ? box[10:0]-previous_box[10:0]:previous_box[10:0]-box[10:0];
 wire [10:0] dy=box[32:22]>previous_box[32:22] ? box[32:22]-previous_box[32:22]:previous_box[32:22]-box[32:22];
 wire moved=dx>64 || dy>64;integer i;
 for(genvar k=0;k<MAX_DIGITS;k=k+1)begin: vote_slot_register
  reg [3:0] p1,p2;reg [1:0] observations;reg [43:0] bounds;
  assign previous1[k]=p1;assign previous2[k]=p2;assign seen[k]=observations;assign old_box[k]=bounds;
  always @(posedge clk or negedge rst_n)begin
   if(!rst_n)begin p1<=15;p2<=15;observations<=0;bounds<=0;end
   else if(clear)observations<=0;
   else if(update && slot==k)begin
    bounds<=box;
    if(!raw_accepted)begin observations<=0;p1<=15;p2<=15;end
    else begin
     p2<=p1;p1<=raw_digit;
     if(moved || observations==0)observations<=1;else if(observations!=2)observations<=observations+1'b1;
    end
   end
  end
 end
 always @(posedge clk or negedge rst_n)begin
  if(!rst_n)begin done<=0;accepted<=0;digit<=15;end
  else begin
   done<=0;
   if(clear)begin accepted<=0;digit<=15;end
   else if(update && slot<MAX_DIGITS)begin
    done<=1;accepted<=0;digit<=15;
    if(!raw_accepted)begin end
    else begin
     if(bypass)begin digit<=raw_digit;accepted<=1;end
     else if(!moved && seen[slot]!=0 && raw_digit==previous1[slot])begin digit<=raw_digit;accepted<=1;end
     else if(!moved && seen[slot]==2)begin
      if(raw_digit==previous2[slot])begin digit<=raw_digit;accepted<=1;end
      else if(previous1[slot]==previous2[slot])begin digit<=previous1[slot];accepted<=1;end
     end
    end
   end
  end
 end
endmodule
