`ifndef CLIP_AXI_ARBITER_V
`define CLIP_AXI_ARBITER_V
// One outstanding burst per direction; grants are locked before VALID is offered.
// Round-robin fairness keeps HDMI and the clip copier progressing independently.
module clip_axi_arbiter #(parameter A=32)(input wire clk,rst_n,
 input wire [A-1:0] a0_awaddr,a1_awaddr,input wire [7:0] a0_awlen,a1_awlen,
 input wire a0_awvalid,a1_awvalid,output wire a0_awready,a1_awready,
 input wire [127:0] a0_wdata,a1_wdata,input wire a0_wlast,a1_wlast,a0_wvalid,a1_wvalid,
 output wire a0_wready,a1_wready,output wire [1:0] a0_bresp,a1_bresp,
 output wire a0_bvalid,a1_bvalid,input wire a0_bready,a1_bready,
 input wire [A-1:0] a0_araddr,a1_araddr,input wire [7:0] a0_arlen,a1_arlen,
 input wire a0_arvalid,a1_arvalid,output wire a0_arready,a1_arready,
 output wire [127:0] a0_rdata,a1_rdata,output wire [1:0] a0_rresp,a1_rresp,
 output wire a0_rlast,a1_rlast,a0_rvalid,a1_rvalid,input wire a0_rready,a1_rready,
 output wire [A-1:0] awaddr,araddr,output wire [7:0] awlen,arlen,
 output wire awvalid,arvalid,input wire awready,arready,
 output wire [127:0] wdata,output wire wlast,wvalid,input wire wready,
 input wire [1:0] bresp,input wire bvalid,output wire bready,
 input wire [127:0] rdata,input wire [1:0] rresp,input wire rlast,rvalid,output wire rready);
 reg [1:0] ws,rs;reg wo,ro,wt,rt;
 always @(posedge clk or negedge rst_n)begin
  if(!rst_n)begin ws<=0;rs<=0;wo<=0;ro<=0;wt<=0;rt<=0;end
  else begin
   case(ws)
    0:if(a0_awvalid || a1_awvalid)begin wo<=a1_awvalid && (!a0_awvalid || wt);ws<=1;end
    1:if(awvalid && awready)ws<=2;
    2:if(bvalid && bready)begin wt<=!wo;ws<=0;end
   endcase
   case(rs)
    0:if(a0_arvalid || a1_arvalid)begin ro<=a1_arvalid && (!a0_arvalid || rt);rs<=1;end
    1:if(arvalid && arready)rs<=2;
    2:if(rvalid && rready && rlast)begin rt<=!ro;rs<=0;end
   endcase
  end
 end
 assign awaddr=wo ? a1_awaddr:a0_awaddr;assign awlen=wo ? a1_awlen:a0_awlen;
 assign awvalid=ws==1 && (wo ? a1_awvalid:a0_awvalid);
 assign a0_awready=ws==1 && !wo && awready;assign a1_awready=ws==1 && wo && awready;
 assign wdata=wo ? a1_wdata:a0_wdata;assign wlast=wo ? a1_wlast:a0_wlast;
 assign wvalid=ws==2 && (wo ? a1_wvalid:a0_wvalid);
 assign a0_wready=ws==2 && !wo && wready;assign a1_wready=ws==2 && wo && wready;
 assign bready=ws==2 && (wo ? a1_bready:a0_bready);
 assign a0_bvalid=ws==2 && !wo && bvalid;assign a1_bvalid=ws==2 && wo && bvalid;
 assign a0_bresp=bresp;assign a1_bresp=bresp;
 assign araddr=ro ? a1_araddr:a0_araddr;assign arlen=ro ? a1_arlen:a0_arlen;
 assign arvalid=rs==1 && (ro ? a1_arvalid:a0_arvalid);
 assign a0_arready=rs==1 && !ro && arready;assign a1_arready=rs==1 && ro && arready;
 assign rready=rs==2 && (ro ? a1_rready:a0_rready);
 assign a0_rvalid=rs==2 && !ro && rvalid;assign a1_rvalid=rs==2 && ro && rvalid;
 assign a0_rdata=rdata;assign a1_rdata=rdata;assign a0_rresp=rresp;assign a1_rresp=rresp;
 assign a0_rlast=rlast;assign a1_rlast=rlast;
endmodule
`endif
