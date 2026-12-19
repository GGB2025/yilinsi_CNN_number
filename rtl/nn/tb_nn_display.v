`timescale 1ns/1ps
module tb_nn_display;
 localparam W=1920,H=360;
 reg clk=0;always #5 clk=~clk;
 reg rst_n=0,vs=0,de=0;wire oh,ov,od;wire [7:0] rr,gg,bb;wire [4:0] px,py;wire [3:0] preview_slot;
 wire preview_bit,preview_bank,read_bank,writable;
 reg [439:0] boxes=0;reg [39:0] digits=0;reg [79:0] conf=0;reg [3:0] count=0,next_count=0;
 reg we=0,put=0,wb=0;reg [3:0] ws=0;reg [9:0] wi=0;integer next_epoch=0,packet_epoch=0,k;
 nn_preview_store previews(.clk(clk),.rst_n(rst_n),.display_vsync(vs),.write_enable(we),.write_slot(ws),.write_index(wi),.write_bit(wb),.publish(put),
  .writable(writable),.published_bank(preview_bank),.read_bank(read_bank),.read_slot(preview_slot),.read_x(px),.read_y(py),.read_bit(preview_bit));
 digit_osd_overlay #(.WIDTH(W),.HEIGHT(H),.MAX_DIGITS(10),.ROI_X0(240),.ROI_X1(1680),.ROI_Y0(135),.ROI_Y1(330)) osd(
  .clk(clk),.rst_n(rst_n),.in_hs(1'b0),.in_vs(vs),.in_de(de),.in_r(8'h12),.in_g(8'h34),.in_b(8'h56),
  .preview_enable(1'b1),.preview_valid(count!=0),.preview_bit(preview_bit),.preview_bank(preview_bank),.count(count),.digits(digits),.boxes(boxes),.confidences(conf),
  .preview_x(px),.preview_y(py),.preview_slot(preview_slot),.preview_read_bank(read_bank),
  .out_hs(oh),.out_vs(ov),.out_de(od),.out_r(rr),.out_g(gg),.out_b(bb));
 `include "nn_confidence.vh"
 function pattern(input integer e,slot,xx,yy);
  begin pattern=((xx*3+yy*5+slot*7+e*11)%17)<8;end
 endfunction
 function [43:0] box_at(input integer e,slot);
  reg [10:0] a,b,c,d;
  begin
   a=slot==9 ? 1890:240+slot*128+(slot==0 ? (e%4)*4:0);b=slot==9 ? 1910:a+40;
   c=slot==0 ? 135:slot==1 ? 200:slot==2 ? 255:slot==9 ? 280:220;d=c+30;
   box_at={d,c,b,a};
  end
 endfunction
 function [3:0] digit_at(input integer e,slot);
  begin digit_at=slot==0 ? (e%2 ? 7:3):slot==1 ? 3:slot==2 ? 9:15;end
 endfunction
 function [7:0] confidence_at(input integer e,slot);
  begin confidence_at=slot==0 ? (e%2 ? 8'h96:8'h60):slot==1 ? 8'h60:slot==2 ? 8'h99:8'hff;end
 endfunction
 always @(posedge clk)if(rst_n && put && writable)begin
  count<=next_count;packet_epoch<=next_epoch;
  for(k=0;k<10;k=k+1)begin boxes[k*44 +:44]<=box_at(next_epoch,k);digits[k*4 +:4]<=digit_at(next_epoch,k);conf[k*8 +:8]<=confidence_at(next_epoch,k);end
 end
 // Independent literal font oracle for all displayed glyphs, including percent.
 function [34:0] reference_font(input integer ch);
  begin case(ch)
   48:reference_font=35'b01110100011001110101110011000101110;
   51:reference_font=35'b11110000010000101110000010000111110;
   54:reference_font=35'b01110100001000011110100011000101110;
   55:reference_font=35'b11111000010001000100010000100001000;
   57:reference_font=35'b01110100011000101111000010000101110;
   37:reference_font=35'b11001110100001000100010001001100011;
   45:reference_font=35'b00000000000000011111000000000000000;
   default:reference_font=0;
  endcase end
 endfunction
 integer x,y,i,tx,ty,dx,dy,ch,cx,cy,checks=0,m,oldp,p,slot_;reg [3:0] d_;
 reg [23:0] want;reg [43:0] b_;reg [34:0] bits_;reg [7:0] c_;
 task start_frame;
  begin @(negedge clk);vs=1;repeat(4)@(negedge clk);vs=0;end
 endtask
 task render(input integer expected_count,expected_epoch);
  begin
   for(y=0;y<H;y=y+1)begin
    for(x=0;x<W;x=x+1)begin
     want=24'h123456;
     if(((x==240 || x==1679) && y>=135 && y<330) || ((y==135 || y==329) && x>=240 && x<1680))want=24'h00c8e8;
     for(i=0;i<expected_count;i=i+1)begin
      b_=box_at(expected_epoch,i);
      if(((x==b_[10:0] || x==b_[21:11]) && y>=b_[32:22] && y<=b_[43:33]) || ((y==b_[32:22] || y==b_[43:33]) && x>=b_[10:0] && x<=b_[21:11]))want=24'hff0000;
     end
     for(i=0;i<expected_count;i=i+1)begin
      b_=box_at(expected_epoch,i);tx=b_[10:0]>W-120 ? W-120:b_[10:0];ty=b_[32:22]>=167 ? b_[32:22]-32:b_[43:33]+4;
      if(x>=tx && x<tx+120 && y>=ty && y<ty+28)begin
       dx=(x-tx)/4;dy=(y-ty)/4;cx=dx%6;cy=dy;ch=32;d_=digit_at(expected_epoch,i);c_=confidence_at(expected_epoch,i);
       case(dx/6)
        0:ch=d_<=9 ? 48+d_:45;
        2:ch=c_!=8'hff ? 48+c_[7:4]:45;
        3:ch=c_!=8'hff ? 48+c_[3:0]:45;
        4:ch=37;
       endcase
       bits_=reference_font(ch);want=cx<5 && bits_[(6-cy)*5+4-cx] ? 24'hff0000:24'h000000;
      end
     end
     if(x>=320 && x<1600 && y>=12 && y<124)begin
      slot_=(x-320)/128;
      if(slot_<expected_count && (x-320)%128<112)
       want=pattern(expected_epoch,slot_,((x-320)%128)/4,(y-12)/4) ? 24'hffffff:24'h000000;
     end
     de=1;@(posedge clk);#1;
     if({rr,gg,bb}!==want || !od || oh || ov)$fatal(1,"OSD count=%0d epoch=%0d xy=%0d,%0d got=%h expected=%h",expected_count,expected_epoch,x,y,{rr,gg,bb},want);
     checks=checks+1;@(negedge clk);
    end
    de=0;repeat(8)@(negedge clk);
   end
  end
 endtask
 task produce_midframe(input integer n,e);
  integer s,a;
  begin
   wait(y==18 && x==500);
   if(!writable)$fatal(1,"producer reused bank without VSYNC ACK");
   next_count=n;next_epoch=e;
   for(s=0;s<n;s=s+1)for(a=0;a<784;a=a+1)begin
    @(negedge clk);we=1;ws=s;wi=a;wb=pattern(e,s,a%28,a/28);
   end
   @(negedge clk);we=0;put=1;@(negedge clk);put=0;
   if(writable)$fatal(1,"publication did not lock writer");
   // A buggy controller attempting immediate reuse must still be blocked.
   we=1;ws=0;wi=0;wb=~pattern(e,0,0,0);repeat(4)@(negedge clk);we=0;
  end
 endtask
 initial begin
  if(nn_confidence_bcd(0)!=8'h00 || nn_confidence_bcd(8565)!=8'h60 || nn_confidence_bcd(34000)!=8'h99 || nn_confidence_bcd(-1)!=8'h00)$fatal(1,"confidence anchors");
  oldp=0;for(m=0;m<=40000;m=m+1)begin c_=nn_confidence_bcd(m);p=c_[7:4]*10+c_[3:0];if(p<oldp || p>99 || c_[3:0]>9)$fatal(1,"confidence mapping %0d %h",m,c_);oldp=p;end
  repeat(4)@(negedge clk);rst_n=1;
  start_frame();fork render(0,0);produce_midframe(1,1);join
  start_frame();fork render(1,1);produce_midframe(3,2);join
  start_frame();fork render(3,2);produce_midframe(10,3);join
  start_frame();fork render(10,3);produce_midframe(1,4);join
  start_frame();render(1,4); // idle whole round, writable background
  // Same-edge VS + publication MUST retain the prior packet for this frame.
  @(negedge clk);next_count=0;next_epoch=5;put=1;vs=1;
  @(negedge clk);put=0;repeat(3)@(negedge clk);vs=0;
  if(writable)$fatal(1,"same-edge publish was acknowledged too early");
  render(1,4);
  start_frame();render(0,5);
  $display("PASS HDMI original-color; %0d pixels exact across 0/1/3/10/1/1/0, independent sync-BRAM slots, 112x112 at320+128k/y12, transparent gaps, no corner, VS/publish collision and midframe backpressure/no tearing; ROI/red labels/percent preserved",checks);$finish;
 end
endmodule
