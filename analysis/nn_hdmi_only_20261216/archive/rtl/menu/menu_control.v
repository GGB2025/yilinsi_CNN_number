// Single page: SW2 selects; SW3 cycles/changes the selected item.
module menu_control #(parameter DEBOUNCE_MAX=22'd1399999)(
 input wire clk,rst_n,key_down_n,key_ok_n,recognition_busy,
 output reg [2:0] cursor,output reg [1:0] recognition_mode,
 output reg [5:0] threshold_offset,output reg preview_enable,request_toggle
);
 wire down_press,ok_press;
 key_debounce #(.CNT_MAX(DEBOUNCE_MAX)) u_down(.clk(clk),.rst_n(rst_n),.key_in(key_down_n),.key_press(down_press));
 key_debounce #(.CNT_MAX(DEBOUNCE_MAX)) u_ok(.clk(clk),.rst_n(rst_n),.key_in(key_ok_n),.key_press(ok_press));
 // 0 continuous auto, 1 key single, 2 off. Single request is a CDC toggle.
 always @(posedge clk or negedge rst_n)begin
  if(!rst_n)begin cursor<=0;recognition_mode<=0;threshold_offset<=12;preview_enable<=1;request_toggle<=0;end
  else if(down_press)cursor<=cursor==4 ? 3'd0:cursor+1'b1;
  else if(ok_press)case(cursor)
   0:recognition_mode<=recognition_mode==2 ? 2'd0:recognition_mode+1'b1;
   1:if(threshold_offset<24)threshold_offset<=threshold_offset+1'b1;
   2:if(threshold_offset>4)threshold_offset<=threshold_offset-1'b1;
   3:preview_enable<=!preview_enable;
   4:if(recognition_mode==1 && !recognition_busy)request_toggle<=!request_toggle;
   default:;
  endcase
 end
endmodule
