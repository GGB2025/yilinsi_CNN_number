`timescale 1ns/1ps
module tb_nn_vote;
 reg clk=0;always #5 clk=~clk;
 reg rst_n=0,clear=0,update=0,bypass=0,raw_ok=1;
 reg [3:0] slot=0,raw=4;reg [43:0] box=0;
 wire done,accepted;wire [3:0] digit;
 nn_digit_vote vote(.clk(clk),.rst_n(rst_n),.clear(clear),.update(update),.bypass(bypass),
  .slot(slot),.raw_digit(raw),.raw_accepted(raw_ok),.box(box),.done(done),.accepted(accepted),.digit(digit));
 task observation(input [3:0] d,input integer expected,input [3:0] wanted);
  begin raw=d;update=1;@(negedge clk);update=0;
   if(!done || accepted!==expected[0] || (accepted && digit!==wanted))$fatal(1,"vote accepted=%b digit=%0d",accepted,digit);
   @(negedge clk);
  end
 endtask
 initial begin
  repeat(4)@(negedge clk);rst_n=1;repeat(4)@(negedge clk);
  box={11'd110,11'd10,11'd50,11'd10};observation(4,0,15);observation(4,1,4);observation(5,1,4);
  slot=1;observation(7,0,15);observation(7,1,7);
  slot=0;raw_ok=0;observation(4,0,15);raw_ok=1;observation(4,0,15);
  box={11'd210,11'd110,11'd150,11'd110};observation(4,0,15);observation(4,1,4);
  clear=1;@(negedge clk);clear=0;observation(4,0,15);observation(4,1,4);
  $display("PASS per-slot auto vote, unstable/majority, independent boxes, rejection reset, motion reset and clear");$finish;
 end
endmodule
