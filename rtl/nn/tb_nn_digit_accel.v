`timescale 1ns/1ps
module tb_nn_digit_accel;
 reg clk=0;always #5 clk=~clk;
 reg rst_n=0,load_we=0,start=0;reg [9:0] load_addr=0;reg [7:0] load_data=0;
 wire busy,done,accepted;wire [3:0] digit;wire signed [31:0] margin;wire [319:0] logits;
 wire tv;wire [3:0] tl;wire [13:0] ta;wire signed [31:0] td;
 nn_digit_accel dut(.clk(clk),.rst_n(rst_n),.load_we(load_we),.load_addr(load_addr),.load_data(load_data),.start(start),
  .busy(busy),.done(done),.accepted(accepted),.digit(digit),.margin(margin),.logits(logits),.trace_valid(tv),.trace_layer(tl),.trace_addr(ta),.trace_data(td));
 reg [7:0] pixels[0:783];reg [31:0] results[0:39];
 reg signed [31:0] expected[0:34545];
 integer offsets[0:10],lengths[0:10],seen[0:10];
 integer i,j,sample_id,fd,ret,cycles,total_cycles=0,checks=0;
 string tag,folder;reg checking=0;
 task load_txt(input string filename,input integer offset,input integer count);
  integer f,r,k,v;reg [2047:0] header;
  begin
   f=$fopen(filename,"r");if(!f)$fatal(1,"Cannot open %s",filename);
   r=$fgets(header,f);
   for(k=0;k<count;k=k+1)begin r=$fscanf(f,"%d",v);if(r!=1)$fatal(1,"Short Golden %s at %0d",filename,k);expected[offset+k]=v;end
   $fclose(f);
  end
 endtask
 always @(posedge clk)if(checking && tv)begin
  if(tl>10 || ta!==seen[tl])$fatal(1,"trace order sample=%0d stage=%0d addr=%0d expected_addr=%0d",sample_id,tl,ta,seen[tl]);
  if(td!==expected[offsets[tl]+ta])$fatal(1,"BIT MISMATCH sample=%0d stage=%0d addr=%0d got=%0d golden=%0d",sample_id,tl,ta,td,expected[offsets[tl]+ta]);
  seen[tl]=seen[tl]+1;checks=checks+1;
 end
 initial begin
  offsets[0]=0;offsets[1]=9408;offsets[2]=18816;offsets[3]=21168;offsets[4]=25872;offsets[5]=30576;
  offsets[6]=31752;offsets[7]=32928;offsets[8]=34104;offsets[9]=34320;offsets[10]=34536;
  lengths[0]=9408;lengths[1]=9408;lengths[2]=2352;lengths[3]=4704;lengths[4]=4704;lengths[5]=1176;
  lengths[6]=1176;lengths[7]=1176;lengths[8]=216;lengths[9]=216;lengths[10]=10;
  $readmemh("analysis/nn_v2_rtl/case_result.mem",results);
  fd=$fopen("analysis/nn_v2_rtl/golden_cases.txt","r");if(!fd)$fatal(1,"Run tools/nn_prepare_sim.py first");
  repeat(4)@(negedge clk);rst_n=1;
  for(sample_id=0;sample_id<20;sample_id=sample_id+1)begin
   ret=$fscanf(fd,"%s",tag);if(ret!=1)$fatal(1,"Missing Golden sample %0d",sample_id);
   folder={"rtl/nn/sim_golden/",tag,"/"};
   $readmemh({folder,"input.mem"},pixels);
   load_txt({folder,"conv1_acc.txt"},offsets[0],lengths[0]);load_txt({folder,"conv1.txt"},offsets[1],lengths[1]);load_txt({folder,"pool1.txt"},offsets[2],lengths[2]);
   load_txt({folder,"conv2_acc.txt"},offsets[3],lengths[3]);load_txt({folder,"conv2.txt"},offsets[4],lengths[4]);load_txt({folder,"pool2.txt"},offsets[5],lengths[5]);
   load_txt({folder,"conv3_acc.txt"},offsets[6],lengths[6]);load_txt({folder,"conv3.txt"},offsets[7],lengths[7]);load_txt({folder,"pool3.txt"},offsets[8],lengths[8]);
   load_txt({folder,"flatten.txt"},offsets[9],lengths[9]);load_txt({folder,"fc.txt"},offsets[10],lengths[10]);
   for(i=0;i<11;i=i+1)seen[i]=0;
   for(i=0;i<784;i=i+1)begin @(negedge clk);load_we=1;load_addr=i;load_data=pixels[i];end
   @(negedge clk);load_we=0;start=1;checking=1;
   @(negedge clk);start=0;cycles=0;
   while(!done && cycles<2000000)begin @(negedge clk);cycles=cycles+1;end
   if(!done)$fatal(1,"CNN timeout sample=%0d",sample_id);
   for(i=0;i<11;i=i+1)if(seen[i]!=lengths[i])$fatal(1,"Missing trace stage=%0d count=%0d wanted=%0d",i,seen[i],lengths[i]);
   for(i=0;i<10;i=i+1)if($signed(logits[i*32 +:32])!==expected[offsets[10]+i])$fatal(1,"logits sample=%0d class=%0d",sample_id,i);
   if(digit!==results[2*sample_id][3:0] || margin!==$signed(results[2*sample_id+1]))$fatal(1,"prediction/margin sample=%0d got=%0d/%0d",sample_id,digit,margin);
   if(accepted!==(margin>=8565))$fatal(1,"rejection mismatch");
   checking=0;total_cycles=total_cycles+cycles;
   $display("PASS %02d/20 %s digit=%0d margin=%0d accepted=%0b cycles=%0d ALL 34546 intermediate/logit words exact",sample_id+1,tag,digit,margin,accepted,cycles);
  end
  $fclose(fd);$display("PASS SUMMARY 20/20; %0d bit-exact int32 words; total_cycles=%0d",checks,total_cycles);$finish;
 end
endmodule
