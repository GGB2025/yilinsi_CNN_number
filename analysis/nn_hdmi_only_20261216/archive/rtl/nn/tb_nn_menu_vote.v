`timescale 1ns/1ps
module tb_nn_menu_vote;
 reg clk=0;always #5 clk=~clk;
 reg rst_n=0,down=1,ok=1,busy=0;
 wire [2:0] cursor;wire [1:0] mode;wire [5:0] threshold;wire preview,request;
 menu_control #(.DEBOUNCE_MAX(2)) menu(.clk(clk),.rst_n(rst_n),.key_down_n(down),.key_ok_n(ok),.recognition_busy(busy),.cursor(cursor),.recognition_mode(mode),.threshold_offset(threshold),.preview_enable(preview),.request_toggle(request));
 reg clear=0,update=0,bypass=0,raw_ok=1;reg [3:0] slot=0,raw=4;reg [43:0] box=0;
 wire vd,va;wire [3:0] digit;
 nn_digit_vote vote(.clk(clk),.rst_n(rst_n),.clear(clear),.update(update),.bypass(bypass),.slot(slot),.raw_digit(raw),.raw_accepted(raw_ok),.box(box),.done(vd),.accepted(va),.digit(digit));
 task press(input integer key);
  begin if(key==0)down=0;else ok=0;repeat(20)@(negedge clk);down=1;ok=1;repeat(20)@(negedge clk);end
 endtask
 task observation(input [3:0] d,input integer expected,input [3:0] wanted);
  begin raw=d;update=1;@(negedge clk);update=0;if(va!==expected[0] || (va && digit!==wanted))$fatal(1,"vote got accepted=%b digit=%0d",va,digit);@(negedge clk);end
 endtask
 initial begin
  repeat(4)@(negedge clk);rst_n=1;repeat(4)@(negedge clk);
  if(mode!=0 || threshold!=12 || !preview)$fatal(1,"menu defaults");
  press(0);press(1);if(threshold!=13)$fatal(1,"threshold +");
  press(0);press(1);if(threshold!=12)$fatal(1,"threshold -");
  press(0);press(1);if(preview)$fatal(1,"preview toggle");
  press(0);press(1);if(request)$fatal(1,"auto mode must ignore single trigger");
  press(0);press(1);if(mode!=1)$fatal(1,"single mode");
  repeat(4)press(0);press(1);if(!request)$fatal(1,"single request");
  busy=1;press(1);if(!request)$fatal(1,"busy must ignore single request");busy=0;
  press(0);press(1);if(mode!=2)$fatal(1,"off mode");
  box={11'd110,11'd10,11'd50,11'd10};observation(4,0,15);observation(4,1,4);observation(5,1,4);
  slot=1;observation(7,0,15);observation(7,1,7);
  slot=0;raw_ok=0;observation(4,0,15);raw_ok=1;observation(4,0,15);
  box={11'd210,11'd110,11'd150,11'd110};observation(4,0,15);bypass=1;observation(3,1,3);
  $display("PASS menu SW2/SW3 auto/single/off, threshold +/-, preview, busy guard; per-slot 3-frame vote, reject reset, motion reset, single bypass");$finish;
 end
endmodule
