`timescale 1ns/1ps
module tb_camera_startup_nn;
 reg clk=0;always #5 clk=~clk;
 reg rst_n=0,cal=0,visible=0;
 wire ddr,sensor,config_,started;
 video_startup_supervisor #(.RESET_TICKS(4),.CAMERA_SETTLE_TICKS(3),.DDR_TIMEOUT_TICKS(12),.FRAME_TIMEOUT_TICKS(20)) sup(
  .clk(clk),.rst_n(rst_n),.cal_done(cal),.frame_visible(visible),.ddr_enable(ddr),.sensor_enable(sensor),.config_enable(config_),.started(started));
 reg source_valid=0,svs=0,sde=0,fvs=0;wire use_source,oh,ov,od;wire [23:0] rgb;
 video_startup_mux mux(.clk(clk),.rst_n(rst_n),.source_valid(source_valid),.fallback_hs(1'b0),.fallback_vs(fvs),.fallback_de(1'b1),.fallback_rgb(24'hab1234),
  .source_hs(1'b0),.source_vs(svs),.source_de(sde),.source_rgb(24'h123456),.out_hs(oh),.out_vs(ov),.out_de(od),.out_rgb(rgb),.using_source(use_source));
 task clocks(input integer n);begin repeat(n)@(negedge clk);end endtask
 initial begin
  clocks(4);rst_n=1;clocks(32);if(sensor || config_ || started)$fatal(1,"camera released before DDR cal");
  cal=1;wait(sensor);clocks(8);if(!ddr || !config_)$fatal(1,"cal/settle ordering");
  wait(!ddr);clocks(1);if(sensor || config_)$fatal(1,"first-frame timeout failed retry");
  wait(config_);visible=1;clocks(6);if(!started || !ddr || !sensor)$fatal(1,"retry did not reach RUN");
  source_valid=1;clocks(5);svs=1;clocks(1);svs=0;clocks(4);if(use_source)$fatal(1,"selected unobserved source frame");
  sde=1;clocks(4);sde=0;svs=1;clocks(1);svs=0;clocks(1);if(!use_source || rgb!=24'h123456)$fatal(1,"first full source did not switch");
  source_valid=0;clocks(5);fvs=1;clocks(1);fvs=0;clocks(1);if(use_source || rgb!=24'hab1234)$fatal(1,"fallback failed");
  if(!ddr || !sensor || !started)$fatal(1,"display interruption reset camera/DDR");
  $display("PASS camera_recovery DDR-before-sensor, settle-before-I2C, frame-timeout retry, HDMI colorbar until active frame, RUN preserved on display interruption");$finish;
 end
 initial begin #100000;$fatal(1,"startup timeout");end
endmodule
