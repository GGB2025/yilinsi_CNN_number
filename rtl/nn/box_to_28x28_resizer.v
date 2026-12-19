// Exact V2 integer-bin OR resampling. CCL boxes are inclusive xyxy.
// A foreground pixel splats its native 3x3 (or 5x5) dilation into overlapping
// half-open destination bins. No divisions/multiplies exist on the pixel path.
module box_to_28x28_resizer #(parameter WIDTH=1920,HEIGHT=1080)(
 input wire clk,rst_n,start,frame_start,in_valid,ink,extra_dilate,
 input wire [10:0] x,y,input wire [43:0] box,
 input wire [4:0] read_x,read_y,preview_x,preview_y,
 output wire read_bit,preview_bit,output reg busy,done,valid
);
 localparam IDLE=0,SIZE_X=1,WAIT_X=2,SIZE_Y=3,WAIT_Y=4,
  BOUND_X=5,WAIT_BX=6,BOUND_Y=7,WAIT_BY=8,ARM=9,CAPTURE=10,DRAIN=11;
 reg [3:0] state;reg [10:0] x0,x1,y0,y1;
 reg [11:0] sw,sh,longest;reg [1:0] radius;
 reg [4:0] nw,nh,ox,oy,index;
 // Parallel comparator boundaries are discrete registers, not async RAM.
 wire [11:0] xb[0:20];
 reg [27:0] image[0:27];
 reg div_start;reg [31:0] div_n;reg [11:0] div_d;wire div_done,div_busy;wire [31:0] div_q;
 nn_reciprocal reciprocal(.clk(clk),.rst_n(rst_n),.start(div_start),.numerator(div_n),.denominator(div_d),.done(div_done),.busy(div_busy),.quotient(div_q));
 for(genvar boundary=0;boundary<21;boundary=boundary+1)begin: boundary_register
  reg [11:0] x_value;
  always @(posedge clk)begin
   if(state==WAIT_BX && div_done && index==boundary)x_value<=div_q[11:0];
  end
  assign xb[boundary]=x_value;
 end
 wire [11:0] bw={1'b0,box[21:11]}-{1'b0,box[10:0]}+12'd1;
 wire [11:0] bh={1'b0,box[43:33]}-{1'b0,box[32:22]}+12'd1;
 wire [1:0] chosen_radius=!extra_dilate ? 2'd0:((bw>bh ? bw:bh)>=200 ? 2'd2:2'd1);
 wire [11:0] new_sw=bw+{9'd0,chosen_radius,1'b0},new_sh=bh+{9'd0,chosen_radius,1'b0};
 wire sample=state==CAPTURE && in_valid && ink && x>=x0 && x<=x1 && y>=y0 && y<=y1;
 wire [11:0] rel_x={1'b0,x}-{1'b0,x0},rel_y={1'b0,y}-{1'b0,y0};
 reg [27:0] col_mask;integer c;
 always @* begin
  col_mask=0;
  for(c=0;c<20;c=c+1)if(c<nw && rel_x<(xb[c+1]>xb[c] ? xb[c+1]:xb[c]+12'd1) && rel_x+{9'd0,radius,1'b0}>=xb[c])col_mask[ox+c]=1'b1;
 end
 assign read_bit=read_x<28 && read_y<28 ? image[read_y][read_x]:1'b0;
 assign preview_bit=valid && preview_x<28 && preview_y<28 ? image[preview_y][preview_x]:1'b0;
 // One pixel pipeline stage: metadata and column OR mask travel together.
 // The final corner pixel must commit before valid/done (DRAIN state).
 reg write_valid;reg [27:0] write_columns;
 reg [11:0] write_y,write_y_plus;
 always @(posedge clk or negedge rst_n)begin
  if(!rst_n)begin write_valid<=0;write_columns<=0;write_y<=0;write_y_plus<=0;end
  else begin
   write_valid<=sample;
   if(sample)begin write_columns<=col_mask;write_y<=rel_y;write_y_plus<=rel_y+{9'd0,radius,1'b0};end
  end
 end
 wire [5:0] boundary_row={1'b0,oy}+{1'b0,index};
 for(genvar row=0;row<28;row=row+1)begin: canvas_row
  // Decode oy/index during setup, not through a 21-way yb mux on every
  // pixel's RAM/FF write-enable path. Bounds use the exact half-open OR bins.
  reg [11:0] low_y,high_y;reg active_row;
  always @(posedge clk)begin
   if(state==WAIT_BY && div_done)begin
    if(boundary_row==row)low_y<=div_q[11:0];
    if(boundary_row==row+1)high_y<=div_q[11:0]>low_y ? div_q[11:0]:low_y+12'd1;
   end
   if(state==ARM)active_row<=row>=oy && row<({1'b0,oy}+{1'b0,nh});
  end
  always @(posedge clk)begin
   if(start && state==IDLE)image[row]<=0;
   else if(write_valid && active_row && write_y<high_y && write_y_plus>=low_y)
    image[row]<=image[row]|write_columns;
  end
 end
 always @(posedge clk or negedge rst_n)begin
  if(!rst_n)begin state<=IDLE;busy<=0;done<=0;valid<=0;x0<=0;x1<=0;y0<=0;y1<=0;sw<=0;sh<=0;longest<=0;radius<=0;nw<=0;nh<=0;ox<=0;oy<=0;index<=0;div_start<=0;div_n<=0;div_d<=0;end
  else begin
   done<=0;div_start<=0;
   case(state)
    IDLE:if(start)begin
     valid<=0;busy<=1;x0<=box[10:0];x1<=box[21:11];y0<=box[32:22];y1<=box[43:33];
     radius<=chosen_radius;sw<=new_sw;sh<=new_sh;longest<=new_sw>new_sh ? new_sw:new_sh;
     if(box[21:11]<box[10:0] || box[43:33]<box[32:22] || box[21:11]>=WIDTH || box[43:33]>=HEIGHT || new_sw>2048 || new_sh>2048)begin busy<=0;done<=1;end
     else state<=SIZE_X;
    end
    SIZE_X:begin div_n<=({20'd0,sw}<<4)+({20'd0,sw}<<2)+{20'd0,longest}-1'b1;div_d<=longest;div_start<=1;state<=WAIT_X;end
    WAIT_X:if(div_done)begin nw<=div_q[4:0];ox<=(5'd28-div_q[4:0])>>1;state<=SIZE_Y;end
    SIZE_Y:begin div_n<=({20'd0,sh}<<4)+({20'd0,sh}<<2)+{20'd0,longest}-1'b1;div_d<=longest;div_start<=1;state<=WAIT_Y;end
    WAIT_Y:if(div_done)begin nh<=div_q[4:0];oy<=(5'd28-div_q[4:0])>>1;index<=0;div_n<=0;state<=BOUND_X;end
    BOUND_X:begin div_d<={7'd0,nw};div_start<=1;state<=WAIT_BX;end
    WAIT_BX:if(div_done)begin
     if(index==nw)begin index<=0;div_n<=0;state<=BOUND_Y;end
     else begin index<=index+1'b1;div_n<=div_n+{20'd0,sw};state<=BOUND_X;end
    end
    BOUND_Y:begin div_d<={7'd0,nh};div_start<=1;state<=WAIT_BY;end
    WAIT_BY:if(div_done)begin
     if(index==nh)state<=ARM;
     else begin index<=index+1'b1;div_n<=div_n+{20'd0,sh};state<=BOUND_Y;end
    end
    ARM:if(frame_start)state<=CAPTURE;
    CAPTURE:if(in_valid && x==x1 && y==y1)state<=DRAIN;
    else if(frame_start)begin valid<=0;done<=1;busy<=0;state<=IDLE;end
    DRAIN:begin valid<=1;done<=1;busy<=0;state<=IDLE;end
    default:state<=IDLE;
   endcase
  end
 end
endmodule
