`include "rtl/edge/video_startup.v"
`include "digit_mailbox.v"
/////////////////////////////////////////////////////////////////////////////
//
// Copyright (C) 2013-2021 Efinix Inc. All rights reserved.
//
// Description:
// Example top file for ti60f225 dev kit OOB design
//
// Language:  Verilog 2001
//
// ------------------------------------------------------------------------------

/////////////////////////////////////////////////////////////////////////////////
//`define SOFT_TAP 1
`include "ddr3_controller/ddr3_parameter.vh"
// Keep the v3.5 panel wrapper in the durable source graph.  Efinity 2025.1
// rewrites the project XML after a build and removes manually added entries.
`include "dsi_tx/dsi_tx_top.v"
// `include "define.v"

`default_nettype wire
module ti60f225_oob_top #(

	parameter                       RANK_RATIO         = 1,       // # of unique CS outputs per rank
	parameter                       ASYN_AXI_CLK       = `ASYN_AXI_CLK, 
	parameter                       RANKS              = `RANKS,
	parameter                       CK_WIDTH           = `CK_WIDTH,       // # of CK/CK# outputs to memory   
	parameter                       CKE_WIDTH          = `CKE_WIDTH,       // # of cke outputs
	parameter                       CS_WIDTH           = `CS_WIDTH,       // # of unique CS outputs
	parameter                       BANK_WIDTH         = `BANK_WIDTH,       // # of bank bits
	parameter                       ROW_WIDTH          = `ROW_WIDTH,       // DRAM address bus width
	parameter                       COL_WIDTH          = `COL_WIDTH,      // column address width
	parameter                       DM_WIDTH           = `DM_WIDTH,       // # of DM (data mask)
	parameter                       DQS_WIDTH          = `DQS_WIDTH,       // # of DQS (strobe)
	parameter                       DQ_WIDTH           = `DQ_WIDTH,      // # of DQ (data)
	parameter                       ODT_WIDTH          = `ODT_WIDTH,
	parameter                       DQ_CNT_WIDTH       = `DQ_CNT_WIDTH,       // = ceil(log2(DQ_WIDTH))
	parameter                       DQS_CNT_WIDTH      = `DQS_CNT_WIDTH,       // = ceil(log2(DQS_WIDTH))  
	parameter                       DRAM_WIDTH         = `DRAM_WIDTH,       // # of DQ per DQS   
	parameter                       DATA_WIDTH         = `DATA_WIDTH,
	parameter                       ADDR_WIDTH         = `ADDR_WIDTH,    
	parameter                       AXI_ID_WIDTH       = `AXI_ID_WIDTH,
	parameter                       AXI_ADDR_WIDTH     = `AXI_ADDR_WIDTH,
	parameter                       AXI_DATA_WIDTH     = `AXI_DATA_WIDTH
)
(
   //Clocks 
	input	wire	i_arstn, // SW2/P13: active-low menu cursor down, legacy name
    input wire key_dec_n, // SW3/N13: active-low menu confirm
    input	wire	i_mipi_rx_pclk,
    input wire  vid_clk_dvi2,
    input wire hdmi_tx_slow_clk,
    // input   wire    i_soc_clk,
    input wire CLK_5M,
    input  wire CLK_25M,
	output  wire    pll_inst1_RSTN,
	input	wire	i_pll_locked,
	input 	wire  	pll_locked,
	output  wire    pll_inst4_RSTN,
	input   wire    pll_inst4_LOCKED,
	output  wire  	USER_PLL_RSTN,
    output 	wire 	DDR3_PLL_RSTN,
	input 	wire  	user_pll_locked,
    //CSI Interface
    input	 wire		io_cam_sda_IN,
    output wire   io_cam_sda_OUT,
    output wire		io_cam_sda_OE,

    output io_cam_scl_OUT,
    input io_cam_scl_IN,
    output io_cam_scl_OE,

    output	wire		o_cam_rst_p,
    
    input	wire		i_cam_ck_LP_P_IN,
    input	wire		i_cam_ck_LP_N_IN,
    output	wire		o_cam_ck_HS_TERM,
    output	wire		o_cam_ck_HS_ENA,
    input	wire		i_cam_ck_CLKOUT,
    
    input	wire	[7:0]			cam_d0_HS_IN,
    input	  wire		      cam_d0_LP_P_IN,
    input	  wire		      cam_d0_LP_N_IN,
    output	wire		      cam_d0_HS_TERM,
    output	wire		      cam_d0_HS_ENA,
    output	wire		      cam_d0_RST,
    output	wire		      cam_d0_FIFO_RD,
    input	  wire		      cam_d0_FIFO_EMPTY,
    
    input 	wire	[7:0]			cam_d1_HS_IN,
    input	  wire		        cam_d1_LP_P_IN,
    input	  wire		        cam_d1_LP_N_IN,
    output	wire		        cam_d1_HS_TERM,
    output	wire		        cam_d1_HS_ENA,
    output	wire		        cam_d1_RST,
    output	wire		        cam_d1_FIFO_RD,
    input	  wire		        cam_d1_FIFO_EMPTY,
    
    input 	wire	[7:0]			cam_d2_HS_IN,
    input	  wire		        cam_d2_LP_P_IN,
    input	  wire		        cam_d2_LP_N_IN,
    output	wire		        cam_d2_HS_TERM,
    output	wire		        cam_d2_HS_ENA,
    output	wire		        cam_d2_RST,
    output	wire		        cam_d2_FIFO_RD,
    input	  wire		        cam_d2_FIFO_EMPTY,  
   
    input 	wire	[7:0]			cam_d3_HS_IN,
    input	  wire		        cam_d3_LP_P_IN,
    input	  wire		        cam_d3_LP_N_IN,
    output	wire		        cam_d3_HS_TERM,
    output	wire		        cam_d3_HS_ENA,
    output	wire		        cam_d3_RST,
    output	wire		        cam_d3_FIFO_RD,
    input	  wire		        cam_d3_FIFO_EMPTY,

	
	input 					tx_cal_clk_90edge,
  	input 					rx_cal_clk,
  	input 					tx_cal_clk,
	input                              core_clk,     // CORE CLK @ 100MHz
	input                              sdram_clk,    // SDRAM CK @ 400MHz
	// PLL status flags  
	output [2:0]                       pll_shift,  
	output [4:0]                       pll_shift_sel,
	output                             pll_shift_ena,  
	// memory interface ports
	output                             ddr_ck_hi,
	output                             ddr_ck_lo,
	output                             ddr_reset_n,
	output [CKE_WIDTH-1:0]             ddr_cke,     
	output [ROW_WIDTH-1:0]             ddr_addr,
	output [BANK_WIDTH-1:0]            ddr_ba,
	output                             ddr_cas_n,
 
	output [CS_WIDTH*RANK_RATIO-1:0]   ddr_cs_n,
	output                             ddr_ras_n,
	output                             ddr_we_n,
	
	input  [DQS_WIDTH-1:0]             ddr_dqs_in_hi,
	input  [DQS_WIDTH-1:0]             ddr_dqs_in_lo,
	input  [DQ_WIDTH-1:0]              ddr_dq_in_hi,
	input  [DQ_WIDTH-1:0]              ddr_dq_in_lo,
	
	output [DQS_WIDTH-1:0]             ddr_dqs_oe,
	output [DQS_WIDTH-1:0]             ddr_dqs_oe_n,
	output [DQ_WIDTH-1:0]              ddr_dq_oe,  
	output [DQS_WIDTH-1:0]             ddr_dqs_out_hi,
	output [DQS_WIDTH-1:0]             ddr_dqs_out_lo,
	output [DQ_WIDTH-1:0]              ddr_dq_out_hi,
	output [DQ_WIDTH-1:0]              ddr_dq_out_lo,
	output [DM_WIDTH-1:0]              ddr_dm_hi,
	output [DM_WIDTH-1:0]              ddr_dm_lo,
	output [ODT_WIDTH-1:0]             ddr_odt,

       //LED
       output [3:0] led,

       // MIPI DSI
       input	wire	                     i_mipi_tx_pclk		,
       output	wire	                     mipi_dp_clk_LP_P_OUT		,
       output	wire	                     mipi_dp_clk_LP_N_OUT		,
       output	wire	[7:0] 	              mipi_dp_clk_HS_OUT		,
       output	wire	                     mipi_dp_clk_HS_OE		,
       output	wire	                     mipi_dp_data3_LP_P_OUT	,
       output	wire	                     mipi_dp_data2_LP_P_OUT	,
       output	wire	                     mipi_dp_data1_LP_P_OUT	,
       output	wire	                     mipi_dp_data0_LP_P_OUT	,
       output	wire	                     mipi_dp_data3_LP_N_OUT	,
       output	wire	                     mipi_dp_data2_LP_N_OUT	,
       output	wire	                     mipi_dp_data1_LP_N_OUT	,
       output	wire	                     mipi_dp_data0_LP_N_OUT	,
       output	wire	[7:0] 	              mipi_dp_data0_HS_OUT	       ,
       output	wire	[7:0] 	              mipi_dp_data1_HS_OUT	       ,
       output	wire	[7:0] 	              mipi_dp_data2_HS_OUT	       ,
       output	wire	[7:0] 	              mipi_dp_data3_HS_OUT	       ,
       output	wire	                     mipi_dp_data3_HS_OE		,
       output	wire	                     mipi_dp_data2_HS_OE		,
       output	wire	                     mipi_dp_data1_HS_OE		,
       output	wire	                     mipi_dp_data0_HS_OE		,

       output	wire	                     mipi_dp_clk_RST		,
       output	wire	                     mipi_dp_data0_RST		,
       output	wire	                     mipi_dp_data1_RST		,
       output	wire	                     mipi_dp_data2_RST		,
       output	wire	                     mipi_dp_data3_RST		,
       output	wire	                     mipi_dp_clk_LP_P_OE		,
       output	wire	                     mipi_dp_clk_LP_N_OE		,
       output	wire	                     mipi_dp_data3_LP_P_OE	,
       output	wire	                     mipi_dp_data3_LP_N_OE	,
       output	wire	                     mipi_dp_data2_LP_P_OE	,
       output	wire	                     mipi_dp_data2_LP_N_OE	,
       output	wire	                     mipi_dp_data1_LP_P_OE	,
       output	wire	                     mipi_dp_data1_LP_N_OE	,
       output	wire	                     mipi_dp_data0_LP_P_OE	,
       output	wire	                     mipi_dp_data0_LP_N_OE	,

       input  wire	                     mipi_dp_data0_LP_P_IN	,
       input  wire	                     mipi_dp_data0_LP_N_IN	,
       output	wire	                     LCD_RST_P			,
       output wire                        LCD_POWER			,

       // hdmi interface

    output tmds_tx_clk_TX_OE,
    output [9:0] tmds_tx_clk_TX_DATA,
    output tmds_tx_clk_TX_RST,
    output tmds_tx_data0_TX_OE,
    output [9:0] tmds_tx_data0_TX_DATA,
    output tmds_tx_data0_TX_RST,
    output tmds_tx_data1_TX_OE,
    output [9:0] tmds_tx_data1_TX_DATA,
    output tmds_tx_data1_TX_RST,
    output tmds_tx_data2_TX_OE,
    output [9:0] tmds_tx_data2_TX_DATA,
    output tmds_tx_data2_TX_RST


);

function integer log2;
	input	integer	val;
	integer	i;
	begin
		log2 = 0;
		for (i=0; 2**i<val; i=i+1)
			log2 = i+1;
	end
endfunction


//===============================================================================
//localparam
//===============================================================================
localparam WR_FIFO_DEPTH  = 1024;
localparam RD_FIFO_DEPTH  = 1024;

localparam	MAX_HRES		= 12'd1920;
localparam	MAX_VRES		= 12'd1080;
localparam	HSP			= 8'd2;
localparam	HBP			= 8'd88;
localparam	HFP			= 8'd120;
localparam	VSP			= 8'd2;
localparam	VBP			= 8'd20;
localparam	VFP			= 8'd20;
//===============================================================================
//signal
//===============================================================================
   
wire                              app_sr_active;
wire                              app_ref_ack;
wire                              app_zq_ack;
wire                              cal_done;
wire [7:0] wrlvl_dq_check,rd_level_dqs_check;
wire [6:0] init_cur_state;wire idelay_ld,mpr_rdlvl_dly;

// Slave Interface Write Address Ports
wire [AXI_ID_WIDTH-1:0]           s_axi_awid;
wire [AXI_ADDR_WIDTH-1:0]         s_axi_awaddr;
wire [7:0]                        s_axi_awlen;
wire [2:0]                        s_axi_awsize;
wire [1:0]                        s_axi_awburst;
wire [0:0]                        s_axi_awlock;
wire [3:0]                        s_axi_awcache;
wire [2:0]                        s_axi_awprot;
wire                              s_axi_awvalid;
wire                              s_axi_awready;
// Slave Interface Write Data Ports
wire [AXI_DATA_WIDTH-1:0]         s_axi_wdata;
wire [(AXI_DATA_WIDTH/8)-1:0]     s_axi_wstrb;
wire                              s_axi_wlast;
wire                              s_axi_wvalid;
wire                              s_axi_wready;
// Slave Interface Write Response Ports
wire                              s_axi_bready;
wire [AXI_ID_WIDTH-1:0]           s_axi_bid;
wire [1:0]                        s_axi_bresp;
wire                              s_axi_bvalid;
// Slave Interface Read Address Ports
wire [AXI_ID_WIDTH-1:0]           s_axi_arid;
wire [AXI_ADDR_WIDTH-1:0]         s_axi_araddr;
wire [7:0]                        s_axi_arlen;
wire [2:0]                        s_axi_arsize;
wire [1:0]                        s_axi_arburst;
wire [0:0]                        s_axi_arlock;
wire [3:0]                        s_axi_arcache;
wire [2:0]                        s_axi_arprot;
wire                              s_axi_arvalid;
wire                              s_axi_arready;
// Slave Interface Read Data Ports
wire                              s_axi_rready;
wire [AXI_ID_WIDTH-1:0]           s_axi_rid;
wire [AXI_DATA_WIDTH-1:0]         s_axi_rdata;
wire [1:0]                        s_axi_rresp;
wire                              s_axi_rlast;
wire                              s_axi_rvalid;




////////////////////////////////////////////////////////////////
// System & Debugger
wire    w_arstn;
wire i_soc_clk;
wire vid_rst_n;
wire mipi_dsi_tx_pll_RSTN;
wire	w_sysclk_mcu_arstn;
wire	w_sysclk_mcu_arst;
wire	w_mipi_rx_pclk_arstn;

wire		       w_mipi_rx_vs;
wire		       w_mipi_rx_hs;
wire	       w_mipi_rx_de;
wire	[63:0]			w_mipi_rx_data	;

wire					io_systemReset;



//===================================================================================================
//reset module
//===================================================================================================

reg [15:0] power_on_count = 16'd0;
always @(posedge CLK_5M)
    if (!power_on_count[15]) power_on_count <= power_on_count + 1'b1;
wire power_on_rst_n = power_on_count[15];

// The HDMI transmitter uses USER_PLL. The menu and camera control also
// require core_clk. Only the frame store needs the DDR PLL and calibration.
wire display_peripherals_ready=power_on_rst_n && i_pll_locked && user_pll_locked;
wire startup_rst_n,ddr_start_enable,sensor_start_enable,camera_config_enable;
wire camera_started,camera_visible,camera_ctl_rst_n,camera_byte_rst_n;
wire stream_ready=w_arstn && sensor_start_enable && cal_done;
wire raster_rst_n,commands_rst_n,hdmi_link_rst_n;
video_reset_release u_startup_reset(.clk(CLK_5M),
 .ready(display_peripherals_ready && pll_locked),.rst_n(startup_rst_n));
video_startup_supervisor u_camera_startup(.clk(CLK_5M),.rst_n(startup_rst_n),
 .cal_done(cal_done),.frame_visible(camera_visible),.ddr_enable(ddr_start_enable),
 .sensor_enable(sensor_start_enable),.config_enable(camera_config_enable),
 .started(camera_started));
video_reset_release u_ddr_start_reset(.clk(core_clk),.ready(ddr_start_enable),.rst_n(w_arstn));
video_reset_release u_camera_ctl_reset(.clk(core_clk),.ready(sensor_start_enable),.rst_n(camera_ctl_rst_n));
video_reset_release u_camera_byte_reset(.clk(i_cam_ck_CLKOUT),.ready(sensor_start_enable),.rst_n(camera_byte_rst_n));
video_reset_release u_camera_pixel_reset(.clk(i_mipi_rx_pclk),
 .ready(sensor_start_enable),.rst_n(w_mipi_rx_pclk_arstn));
video_reset_release u_raster_reset(.clk(vid_clk_dvi2),.ready(stream_ready),.rst_n(raster_rst_n));
video_reset_release u_commands_reset(.clk(core_clk),.ready(stream_ready),.rst_n(commands_rst_n));
video_reset_release u_video_reset(.clk(hdmi_tx_slow_clk),.ready(stream_ready),.rst_n(vid_rst_n));
video_reset_release u_hdmi_link_reset(.clk(hdmi_tx_slow_clk),.ready(power_on_rst_n && user_pll_locked),.rst_n(hdmi_link_rst_n));
assign pll_inst1_RSTN  		= power_on_rst_n;
assign pll_inst4_RSTN = power_on_rst_n;
assign USER_PLL_RSTN      		= power_on_rst_n;
assign mipi_dsi_tx_pll_RSTN 	= power_on_rst_n;
assign DDR3_PLL_RSTN 		= power_on_rst_n;
reset_ctrl
#(
	.NUM_RST		(2),
	.CYCLE			(10),
	.IN_RST_ACTIVE	(2'b00),
	.OUT_RST_ACTIVE	(2'b10)
)
inst_reset_mcu_ctrl
(
	.i_arst		({2{display_peripherals_ready}}),
	.i_clk			({2{i_soc_clk}}),
	.o_srst		({w_sysclk_mcu_arst,w_sysclk_mcu_arstn})
);



reg [25:0] cnt = 'd0;
always @( posedge core_clk)
begin 
       cnt <= cnt + 1'b1;
end
// LED diagnostics are assigned below.

//========================================================================================================
//MIPI RX
//========================================================================================================
wire i_mipi_clk ;
assign i_mipi_clk = core_clk;
assign i_soc_clk  = core_clk;

		assign	cam_d0_RST		= 1'b0;
		assign	cam_d1_RST		= 1'b0;
		assign  cam_d2_RST = 1'b0;
    assign  cam_d3_RST = 1'b0;
	
	
		

		csi_rx_controller inst_efx_csi2_rx
		(
              .reset_n			(camera_ctl_rst_n),
              .clk				(i_mipi_clk),
              .reset_byte_HS_n	(camera_byte_rst_n),
              .clk_byte_HS		  (i_cam_ck_CLKOUT),
              .reset_pixel_n		(w_mipi_rx_pclk_arstn),
              .clk_pixel			  (i_mipi_rx_pclk),
              
              .Rx_LP_CLK_P		  (i_cam_ck_LP_P_IN),
              .Rx_LP_CLK_N		  (i_cam_ck_LP_N_IN),
              .Rx_HS_enable_C		(o_cam_ck_HS_ENA),
              .LVDS_termen_C		(o_cam_ck_HS_TERM),
              
              .Rx_LP_D_P			({cam_d3_LP_P_IN, cam_d2_LP_P_IN, cam_d1_LP_P_IN, cam_d0_LP_P_IN}),//(r_mipi_rx_data_LP_P_IN_2P),
              .Rx_LP_D_N			({cam_d3_LP_N_IN, cam_d2_LP_N_IN, cam_d1_LP_N_IN, cam_d0_LP_N_IN}),//(r_mipi_rx_data_LP_N_IN_2P),
              .Rx_HS_D_0			(cam_d0_HS_IN),//(r_mipi_rx_data_HS_IN_2P[0*8+:8]),
              .Rx_HS_D_1			(cam_d1_HS_IN),//(r_mipi_rx_data_HS_IN_2P[1*8+:8]),
              .Rx_HS_D_2			(cam_d2_HS_IN),
              .Rx_HS_D_3			(cam_d3_HS_IN),
              .Rx_HS_D_4(8'd0),
              .Rx_HS_D_5(8'd0),
              .Rx_HS_D_6(8'd0),
              .Rx_HS_D_7(8'd0),
              .Rx_HS_enable_D		({cam_d3_HS_ENA    ,cam_d2_HS_ENA    ,cam_d1_HS_ENA    ,cam_d0_HS_ENA    }),//( w_cam_d_HS_ENA),
              .LVDS_termen_D		({cam_d3_HS_TERM   ,cam_d2_HS_TERM   ,cam_d1_HS_TERM   ,cam_d0_HS_TERM   }),
              .fifo_rd_enable		({cam_d3_FIFO_RD   ,cam_d2_FIFO_RD   ,cam_d1_FIFO_RD   ,cam_d0_FIFO_RD   }),
              .fifo_rd_empty		({cam_d3_FIFO_EMPTY,cam_d2_FIFO_EMPTY,cam_d1_FIFO_EMPTY,cam_d0_FIFO_EMPTY}),
              .DLY_enable_D		       (),
              .DLY_inc_D			(),
              .u_dly_enable_D(4'd0),
              .u_dly_inc_D(4'd0),
              
              .axi_clk			(1'b0),
              .axi_reset_n		       (1'b0),
              .axi_awaddr			(6'b0),
              .axi_awvalid		       (1'b0),
              .axi_awready		       (),
              .axi_wdata			(32'b0),
              .axi_wvalid			(1'b0),
              .axi_wready			(),
              
              .axi_bvalid			(),
              .axi_bready			(1'b0),
              .axi_araddr			(6'b0),
              .axi_arvalid		       (1'b0),
              .axi_arready		       (),
              .axi_rdata			(),
              .axi_rvalid			(),
              .axi_rready			(1'b1),
              
              .hsync_vc0			(w_mipi_rx_hs),
              .hsync_vc1			(),
              .hsync_vc2			(),
              .hsync_vc3			(),
              .vsync_vc0			(w_mipi_rx_vs),
              .vsync_vc1			(),
              .vsync_vc2			(),
              .vsync_vc3			(),
              .vc				(),
              .word_count			(),
              .shortpkt_data_field        (),
              .datatype			(),
              .pixel_per_clk		(),
              .pixel_data			(w_mipi_rx_data),
              .pixel_data_valid	       (w_mipi_rx_de),
              .irq				()
		);

    wire		       w1_mipi_rx_vs;
wire		       w1_mipi_rx_hs;
wire	       w1_mipi_rx_de;
wire	[39:0]			w1_mipi_rx_data	;
sensor_clipper  sensor_clipper_inst (
    .clk(i_mipi_rx_pclk),
    .i_vs(w_mipi_rx_vs),
    .i_hs(w_mipi_rx_hs),
    .i_de(w_mipi_rx_de),
    .i_dat(w_mipi_rx_data[39:0]),

    .o_hs(w1_mipi_rx_hs),
    .o_vs(w1_mipi_rx_vs),
    .o_de(w1_mipi_rx_de),
    .o_dat(w1_mipi_rx_data)
   
  );

//========================================================================================================
//
//========================================================================================================
		

//*************** imx219 config********************/
// mipi_config_imx219_top u_config_imx219(
// 										.i_sys_clk(CLK_5M)    	,    /////48M 
// 										.sys_rstn(vid_rst_n )    ,
// 										.o_sen_rst_n(o_cam_rstn)  	,
										
										// .o_iic_sda_OE(io_cam_sda_OE) ,
										// .i_iic_sda(io_cam_sda_IN)   	,
										// .o_iic_sda(io_cam_sda_OUT)   	,
										// .o_iic_scl(io_cam_scl)    	
										// ); 	

wire scl_padoen_o;
wire sda_padoen_o;


i2c_master_ctrl_top u2_i2c_master_ctrl_top(
  /*i*/.clk			(CLK_5M		),
  /*i*/.rst_n			(camera_config_enable),
  /*i*/.scl_pad_i     (io_cam_scl_IN),//(1'b1),
  /*o*/.scl_pad_o     (io_cam_scl_OUT),
  /*o*/.scl_padoen_o  (scl_padoen_o),
  /*i*/.sda_pad_i     (io_cam_sda_IN),
  /*o*/.sda_pad_o     (io_cam_sda_OUT),
  /*o*/.sda_padoen_o  (sda_padoen_o)
  
  );
assign o_cam_rst_p = ~sensor_start_enable;
assign io_cam_scl_OE = ~scl_padoen_o;
assign io_cam_sda_OE = ~sda_padoen_o;

//=====================================================================================
//frame buffer
//=====================================================================================
localparam [12:0] FB_H_FRONT_PORCH=HFP/2;
localparam [12:0] FB_H_SYNC=HSP;
localparam [12:0] FB_H_VALID=MAX_HRES/2;
localparam [12:0] FB_H_BACK_PORCH=HBP/2;
localparam [12:0] FB_V_FRONT_PORCH=VFP;
localparam [12:0] FB_V_SYNC=VSP;
localparam [12:0] FB_V_VALID=MAX_VRES;
localparam [12:0] FB_V_BACK_PORCH=VBP;
wire [5:0] fb_awid,fb_arid;
assign s_axi_awid=fb_awid[AXI_ID_WIDTH-1:0];
assign s_axi_arid=fb_arid[AXI_ID_WIDTH-1:0];
wire [7:0] 	ch0_r;
wire [7:0]    ch0_g;
wire [7:0]    ch0_b;
wire ch0_vs;
wire ch0_hs;
wire ch0_de;
wire display_source_valid,display_read_seen;
wire display_fifo_underflow;
reg display_fifo_fault;
always @(posedge vid_clk_dvi2 or negedge raster_rst_n)
 if(!raster_rst_n)display_fifo_fault<=1'b0;
 else if(display_fifo_underflow)display_fifo_fault<=1'b1;
  frame_buffer #(
.ASPECT_SUPPORT(0),.VIDEO_SUPPORT(0),.SMALL_TILES(0),.LEGACY_SNAPSHOTS(0),
.I_VID_WIDTH         (32),
.O_VID_WIDTH         (16),
.START_ADDR          (32'h00000        ),
.AXI_DATA_WIDTH      ( AXI_DATA_WIDTH	),
.AXI_ADDR_WIDTH      ( AXI_ADDR_WIDTH	),
.WR_FIFO_DEPTH	      ( 1024		),    
.RD_FIFO_DEPTH 	      ( 1024 	),
.BURST_LEN  	       (127),
.FB_NUM	            (3),
.MAX_VID_WIDTH	    (960) ,
.MAX_VID_HIGHT	    (1080) 


)checker0(
 .playback_options(3'd0),.split_view(1'b0),.motion_enable(1'b0),.hold_enable(1'b0),.hold_refresh(1'b0),.read_motion_layout(),.read_hold_layout(),
 .query_clk(hdmi_tx_slow_clk),.query_rst_n(vid_rst_n),.query_tile(14'd0),.query_row(7'd0),.prefetch_row(7'd0),.tile_score(),.tile_ready(),.read_split_layout(),
       .axi_clk		(core_clk 	        ),
       .rst_n			(stream_ready),

/*i*/.i_clk			(i_mipi_rx_pclk      ),
/*i*/.i_vs			(w_mipi_rx_vs	),
/*i*/.i_de			(w_mipi_rx_de & w_mipi_rx_hs	),
/*i*/.vin 			({w_mipi_rx_data[39:32],w_mipi_rx_data[29:22],w_mipi_rx_data[19:12],w_mipi_rx_data[9:2]}	),
                     
/*i*/.o_clk			(vid_clk_dvi2),//(i_mipi_rx_pclk	),
/*i*/.o_hs    		(ch0_hs		),			
/*i*/.o_vs    		(ch0_vs		),			
/*i*/.o_de    		(ch0_de		),			
     .display_underflow(display_fifo_underflow),
/*i*/.vout    		({ch0_g,ch0_b}	),//ch0_r,

/*i*/.H_FRONT_PORCH(FB_H_FRONT_PORCH),//
/*i*/.H_SYNC(FB_H_SYNC),///2
/*i*/.H_VALID(FB_H_VALID),//		
/*i*/.H_BACK_PORCH(FB_H_BACK_PORCH),//		
/*i*/.V_FRONT_PORCH(FB_V_FRONT_PORCH),//		
/*i*/.V_SYNC(FB_V_SYNC),//		
/*i*/.V_VALID(FB_V_VALID),//		
/*i*/.V_BACK_PORCH(FB_V_BACK_PORCH),//		

       .awid			(fb_awid	),      
       .awaddr		(s_axi_awaddr	),
       .awlen			(s_axi_awlen	),
       .awsize		(s_axi_awsize	),
       .awburst		(s_axi_awburst),
       .awprot    (s_axi_awprot ),
       .awcache   (s_axi_awcache),
       .awlock		(s_axi_awlock	),
       .awvalid		(s_axi_awvalid),
       .awready		(s_axi_awready),

       .arid			(fb_arid	  ),
       .araddr		(s_axi_araddr	),
       .arlen			(s_axi_arlen	),
       .arsize		(s_axi_arsize	),
       .arburst 	(s_axi_arburst),

       .arprot    (s_axi_arprot ),
       .arcache   (s_axi_arcache),
       .arlock 		(s_axi_arlock	),
       .arvalid		(s_axi_arvalid),
       .arready		(s_axi_arready),

       .wdata			(s_axi_wdata	),
       .wstrb			(s_axi_wstrb	),
       .wlast			(s_axi_wlast	),
       .wvalid		(s_axi_wvalid	),
       .wready		(s_axi_wready	),


       .rid			  ({{(6-AXI_ID_WIDTH){1'b0}},s_axi_rid}	),
       .rdata			(s_axi_rdata	),
       .rlast			(s_axi_rlast	),
       .rvalid 		(s_axi_rvalid	),
       .rready		(s_axi_rready	),
       .rresp			(s_axi_rresp	),

       .bid			  ({{(6-AXI_ID_WIDTH){1'b0}},s_axi_bid}	),
       .bvalid		(s_axi_bvalid	),
       .bready	  (s_axi_bready	),
       .bresp(s_axi_bresp),.display_source_valid(display_source_valid),.display_read_seen(display_read_seen),.replay_command_valid(1'b0),
       .replay_command_id(4'd0),.replay_mode(),
       .replay_count(),.replay_status(),
       .replay_selected(),.clip_status_bus()
);


ddr3_top                 u_ddr3_top
(

.axi_clk                (core_clk            ),
.core_clk               (core_clk            ),
.sdram_clk              (sdram_clk           ),  
.rx_cal_clk             (rx_cal_clk          ),
.tx_cal_clk             (tx_cal_clk          ),
.tx_cal_clk_90edge      (tx_cal_clk_90edge   ),
.rstn                   (w_arstn             ),      
.pll_shift              (pll_shift           ),
.pll_shift_sel          (pll_shift_sel       ),
.pll_shift_ena          (pll_shift_ena       ),       
///////////////DDR BUS
.ddr_ck_hi              (ddr_ck_hi           ),
.ddr_ck_lo              (ddr_ck_lo           ),
.ddr_cke                (ddr_cke             ),    
.ddr_reset_n            (ddr_reset_n         ),
.ddr_cs_n               (ddr_cs_n            ),
.ddr_ras_n              (ddr_ras_n           ),
.ddr_cas_n              (ddr_cas_n           ),
.ddr_we_n               (ddr_we_n            ),     
.ddr_addr               (ddr_addr            ),
.ddr_ba                 (ddr_ba              ),

.ddr_dqs_oe             (ddr_dqs_oe          ),
.ddr_dqs_oe_n           (ddr_dqs_oe_n        ),
.ddr_dq_oe              (ddr_dq_oe           ),
.ddr_dqs_in_hi          (ddr_dqs_in_hi       ),
.ddr_dqs_in_lo          (ddr_dqs_in_lo       ),
.ddr_dq_in_hi           (ddr_dq_in_hi        ),
.ddr_dq_in_lo           (ddr_dq_in_lo        ),

.ddr_dqs_out_hi         (ddr_dqs_out_hi      ),
.ddr_dqs_out_lo         (ddr_dqs_out_lo      ),
.ddr_dq_out_hi          (ddr_dq_out_hi       ),
.ddr_dq_out_lo          (ddr_dq_out_lo       ),

.ddr_dm_hi              (ddr_dm_hi           ),
.ddr_dm_lo              (ddr_dm_lo           ),
.ddr_odt                (ddr_odt             ),

// Application interface ports
.app_sr_req                     (1'b0),
.app_ref_req                    (1'b0),
.app_zq_req                     (1'b0),
.app_sr_active                  (app_sr_active),
.app_ref_ack                    (app_ref_ack),
.app_zq_ack                     (app_zq_ack),

// Slave Interface Write Address Ports
.s_axi_awid                     (s_axi_awid        ),
.s_axi_awaddr                   (s_axi_awaddr      ),
.s_axi_awlen                    (s_axi_awlen       ),
.s_axi_awsize                   (s_axi_awsize      ),
.s_axi_awburst                  (s_axi_awburst     ),
.s_axi_awlock                   (s_axi_awlock      ),
.s_axi_awcache                  (s_axi_awcache     ),
.s_axi_awprot                   (s_axi_awprot      ),
.s_axi_awqos                    (4'h0              ),
.s_axi_awvalid                  (s_axi_awvalid     ),
.s_axi_awready                  (s_axi_awready     ),
// Slave Interface Write Data Ports
.s_axi_wdata                    (s_axi_wdata       ),
.s_axi_wstrb                    (s_axi_wstrb       ),
.s_axi_wlast                    (s_axi_wlast       ),
.s_axi_wvalid                   (s_axi_wvalid      ),
.s_axi_wready                   (s_axi_wready      ),
// Slave Interface Write Response Ports
.s_axi_bid                      (s_axi_bid         ),
.s_axi_bresp                    (s_axi_bresp       ),
.s_axi_bvalid                   (s_axi_bvalid      ),
.s_axi_bready                   (s_axi_bready      ),
// Slave Interface Read Address Ports
.s_axi_arid                     (s_axi_arid        ),
.s_axi_araddr                   (s_axi_araddr      ),
.s_axi_arlen                    (s_axi_arlen       ),
.s_axi_arsize                   (s_axi_arsize      ),
.s_axi_arburst                  (s_axi_arburst     ),
.s_axi_arlock                   (s_axi_arlock      ),
.s_axi_arcache                  (s_axi_arcache     ),
.s_axi_arprot                   (s_axi_arprot      ),
.s_axi_arqos                    (4'h0              ),
.s_axi_arvalid                  (s_axi_arvalid     ),
.s_axi_arready                  (s_axi_arready     ),
// Slave Interface Read Data Ports
.s_axi_rid                      (s_axi_rid         ),
.s_axi_rdata                    (s_axi_rdata       ),
.s_axi_rresp                    (s_axi_rresp       ),
.s_axi_rlast                    (s_axi_rlast       ),
.s_axi_rvalid                   (s_axi_rvalid      ),
.s_axi_rready                   (s_axi_rready      ),
//DEBUG       
.wrlvl_dq_check                 (wrlvl_dq_check    ) ,
.rd_level_dqs_check             (rd_level_dqs_check) ,
.init_cur_state                 (init_cur_state    ) ,
.idelay_ld                      (idelay_ld         ) ,
.mpr_rdlvl_dly                  (mpr_rdlvl_dly     ) ,
.cal_done                       (cal_done          ) 
);

//***************************************************************************
// debayer
//***************************************************************************


wire        rgb_vs;
wire        rgb_hs;
wire        rgb_de;
wire        rgb_valid;
wire [47:0] rgb_datax2;


debayer_top_2to1 debayer_top
(
	.in_pclk		  (vid_clk_dvi2),//(i_mipi_rx_pclk ),
	.in_rstn		  (raster_rst_n	),
	
	.raw_vs_i		  (ch0_vs		      ),
	.raw_hs_i		  (ch0_hs		      ),
	.raw_de_i		  (ch0_de		      ),
	.raw_valid_i	(ch0_de	        ),
	.raw_datax4_i	({ch0_b,ch0_g}	),
	
	.rgb_vs_o		  (rgb_vs         ),
	.rgb_hs_o		  (rgb_hs         ),
	.rgb_de_o		  (rgb_de         ),
	.rgb_valid_o	(rgb_valid      ),
	.rgb_datax2_o (rgb_datax2     )//b,g,r,b,g,r
);
// Match the manufacturer's HDMI mapping: the camera pair is BGR.
// Convert to canonical RGB here, before grayscale/edges/overlay processing.
reg vid_cnt = 'd0;
reg [7:0] hdmi_tx_rdata ;
reg [7:0] hdmi_tx_gdata ;
reg [7:0] hdmi_tx_bdata ;
reg hdmi_tx_vs;
reg hdmi_tx_hs;
reg hdmi_tx_de;
always @(posedge hdmi_tx_slow_clk or negedge vid_rst_n)
begin
  if (!vid_rst_n) begin
    vid_cnt <= 1'b0;
    hdmi_tx_rdata <= 0; hdmi_tx_gdata <= 0; hdmi_tx_bdata <= 0;
    hdmi_tx_vs <= 0; hdmi_tx_hs <= 0; hdmi_tx_de <= 0;
  end else begin
    vid_cnt <= ~vid_cnt;
    if (vid_cnt)
      {hdmi_tx_bdata,hdmi_tx_gdata,hdmi_tx_rdata} <= rgb_datax2[23:0];
    else
      {hdmi_tx_bdata,hdmi_tx_gdata,hdmi_tx_rdata} <= rgb_datax2[47:24];
    hdmi_tx_vs <= rgb_vs;
    hdmi_tx_hs <= rgb_hs;
    hdmi_tx_de <= rgb_de;
  end
end

// The proven DSI wrapper owns panel initialization; this reset gates only menu.
wire pixel_data_en,menu_rst_n;
video_reset_release u_panel_menu_reset(.clk(vid_clk_dvi2),
 .ready(display_peripherals_ready && pixel_data_en),.rst_n(menu_rst_n));
wire menu_hs,menu_vs,menu_de;wire [47:0] menu_rgb;
wire [2:0] menu_cursor;wire [1:0] menu_mode;
wire [5:0] menu_offset;wire menu_preview,menu_request;
wire [9:0] pixel_options;
reg [9:0] active_options;reg config_vs_d;
wire nn_busy;wire [3:0] nn_status,nn_count;wire [39:0] nn_digits;wire [439:0] nn_boxes;
wire [79:0] nn_confidences;
wire signed [31:0] nn_margin;wire [80:0] menu_result;
digit_mailbox #(.W(10)) u_digit_options(.src_clk(vid_clk_dvi2),.dst_clk(hdmi_tx_slow_clk),.rst_n(vid_rst_n),
 .value({menu_mode,menu_offset,menu_preview,menu_request}),.snapshot(pixel_options),.settled());
digit_mailbox #(.W(81)) u_digit_results(.src_clk(hdmi_tx_slow_clk),.dst_clk(vid_clk_dvi2),.rst_n(vid_rst_n),
 .value({nn_status,nn_count,nn_digits,nn_busy,nn_margin}),.snapshot(menu_result),.settled());
always @(posedge hdmi_tx_slow_clk or negedge vid_rst_n)begin
 if(!vid_rst_n)begin active_options<={2'd0,6'd12,1'b1,1'b0};config_vs_d<=0;end
 else begin
  config_vs_d<=hdmi_tx_vs;
  if(hdmi_tx_vs && !config_vs_d)begin
   active_options<=pixel_options;
   if(pixel_options[7:2]<4 || pixel_options[7:2]>24)active_options[7:2]<=12;
  end
 end
end
menu_control u_menu_control(.clk(vid_clk_dvi2),.rst_n(menu_rst_n),.key_down_n(i_arstn),.key_ok_n(key_dec_n),.recognition_busy(menu_result[32]),
 .cursor(menu_cursor),.recognition_mode(menu_mode),.threshold_offset(menu_offset),.preview_enable(menu_preview),.request_toggle(menu_request));
menu_video #(.MAX_DIGITS(10)) u_menu_video(.clk(vid_clk_dvi2),.rst_n(menu_rst_n),.cursor(menu_cursor),.recognition_mode(menu_mode),
 .threshold_offset(menu_offset),.preview_enable(menu_preview),.status(menu_result[80:77]),.count(menu_result[76:73]),.digits(menu_result[72:33]),.busy(menu_result[32]),
 .hs(menu_hs),.vs(menu_vs),.de(menu_de),.rgb_pair(menu_rgb));
wire digit_frame_start,digit_valid,digit_ink,preproc_fault;wire [10:0] digit_x,digit_y;
digit_binarize_preproc #(.WIDTH(MAX_HRES),.HEIGHT(MAX_VRES)) u_digit_preproc(
 .clk(hdmi_tx_slow_clk),.rst_n(vid_rst_n),.in_vs(hdmi_tx_vs),.in_de(hdmi_tx_de),
 .r(hdmi_tx_rdata),.g(hdmi_tx_gdata),.b(hdmi_tx_bdata),.offset(active_options[7:2]),
 .frame_start(digit_frame_start),.out_valid(digit_valid),.digit_ink(digit_ink),.x(digit_x),.y(digit_y),.fault(preproc_fault));
wire [4:0] preview_x,preview_y;wire preview_bit,preview_valid;
nn_digit_pipeline #(.WIDTH(MAX_HRES),.HEIGHT(MAX_VRES),.MAX_DIGITS(10)) u_digit_pipeline(
 .clk(hdmi_tx_slow_clk),.rst_n(vid_rst_n),.frame_start(digit_frame_start),.in_valid(digit_valid),.ink(digit_ink),.preproc_fault(preproc_fault),.x(digit_x),.y(digit_y),
 .recognition_mode(active_options[9:8]),.request_toggle(active_options[0]),.preview_x(preview_x),.preview_y(preview_y),.preview_bit(preview_bit),.preview_valid(preview_valid),
 .busy(nn_busy),.status(nn_status),.count(nn_count),.digits(nn_digits),.boxes(nn_boxes),.confidences(nn_confidences),.latest_margin(nn_margin));
wire edge_hs,edge_vs,edge_de;wire [7:0] edge_r,edge_g,edge_b;
digit_osd_overlay #(.WIDTH(MAX_HRES),.HEIGHT(MAX_VRES),.MAX_DIGITS(10)) u_digit_osd(
 .clk(hdmi_tx_slow_clk),.rst_n(vid_rst_n),.in_hs(hdmi_tx_hs),.in_vs(hdmi_tx_vs),.in_de(hdmi_tx_de),.in_r(hdmi_tx_rdata),.in_g(hdmi_tx_gdata),.in_b(hdmi_tx_bdata),
 .preview_enable(active_options[1]),.preview_valid(preview_valid),.preview_bit(preview_bit),.count(nn_count),.digits(nn_digits),.boxes(nn_boxes),.confidences(nn_confidences),
 .preview_x(preview_x),.preview_y(preview_y),.out_hs(edge_hs),.out_vs(edge_vs),.out_de(edge_de),.out_r(edge_r),.out_g(edge_g),.out_b(edge_b));
// Active-low board LEDs retain calibration/camera/frame visibility indications.
reg [25:0] panel_alive=0;always @(posedge core_clk)panel_alive<=panel_alive+1'b1;
reg camera_data_seen;
always @(posedge i_mipi_rx_pclk or negedge w_mipi_rx_pclk_arstn)
 if(!w_mipi_rx_pclk_arstn)camera_data_seen<=0;else if(w_mipi_rx_de && w_mipi_rx_hs)camera_data_seen<=1;
assign led[0]=w_arstn ? ~panel_alive[25]:1'b1;
assign led[1]=camera_started ? ~display_fifo_fault:~cal_done;
assign led[2]=camera_started ? ~nn_busy:~camera_data_seen;
assign led[3]=camera_started ? ~preproc_fault:~display_source_valid;

//==============================================================================
// MIPI DSI
//==============================================================================


// Manufacturer v3.5 J7 display path.  The wrapper contains the proven reset,
// AXI configuration and post-initialization delay sequence used by the working
// reference bitstream.  menu_rgb is converted from RGB/RGB to the BGR/BGR byte
// order produced by the original debayer pipeline.
dsi_tx_top #(
  .HACT(MAX_HRES), .VACT(MAX_VRES),
  .HSP(HSP), .HBP(HBP), .HFP(HFP),
  .VSP(VSP), .VBP(VBP), .VFP(VFP)
) u_dsi_tx_v35_menu (
  .rst_n(display_peripherals_ready),
  .i_mipi_clk(i_mipi_clk),
  .i_mipi_tx_pclk(i_mipi_tx_pclk),
  .i_sysclk(core_clk),
  .i_sysclk_div_2(vid_clk_dvi2),
  .pixel_vs_i(menu_vs),
  .pixel_hs_i(menu_hs),
  .pixel_de_i(menu_de),
  .pixel_data_i({16'd0,
    menu_rgb[31:24],menu_rgb[39:32],menu_rgb[47:40],
    menu_rgb[7:0],menu_rgb[15:8],menu_rgb[23:16]}),
  .pixel_data_en(pixel_data_en),
  .mipi_dp_data0_LP_N_IN(mipi_dp_data0_LP_N_IN),
  .mipi_dp_data0_LP_P_IN(mipi_dp_data0_LP_P_IN),
  .LCD_POWER(LCD_POWER),
  .LCD_RST_P(LCD_RST_P),
  .mipi_dp_clk_HS_OE(mipi_dp_clk_HS_OE),
  .mipi_dp_clk_HS_OUT(mipi_dp_clk_HS_OUT),
  .mipi_dp_clk_LP_N_OE(mipi_dp_clk_LP_N_OE),
  .mipi_dp_clk_LP_N_OUT(mipi_dp_clk_LP_N_OUT),
  .mipi_dp_clk_LP_P_OE(mipi_dp_clk_LP_P_OE),
  .mipi_dp_clk_LP_P_OUT(mipi_dp_clk_LP_P_OUT),
  .mipi_dp_clk_RST(mipi_dp_clk_RST),
  .mipi_dp_data0_HS_OE(mipi_dp_data0_HS_OE),
  .mipi_dp_data0_HS_OUT(mipi_dp_data0_HS_OUT),
  .mipi_dp_data0_LP_N_OE(mipi_dp_data0_LP_N_OE),
  .mipi_dp_data0_LP_N_OUT(mipi_dp_data0_LP_N_OUT),
  .mipi_dp_data0_LP_P_OE(mipi_dp_data0_LP_P_OE),
  .mipi_dp_data0_LP_P_OUT(mipi_dp_data0_LP_P_OUT),
  .mipi_dp_data0_RST(mipi_dp_data0_RST),
  .mipi_dp_data1_HS_OE(mipi_dp_data1_HS_OE),
  .mipi_dp_data1_HS_OUT(mipi_dp_data1_HS_OUT),
  .mipi_dp_data1_LP_N_OE(mipi_dp_data1_LP_N_OE),
  .mipi_dp_data1_LP_N_OUT(mipi_dp_data1_LP_N_OUT),
  .mipi_dp_data1_LP_P_OE(mipi_dp_data1_LP_P_OE),
  .mipi_dp_data1_LP_P_OUT(mipi_dp_data1_LP_P_OUT),
  .mipi_dp_data1_RST(mipi_dp_data1_RST),
  .mipi_dp_data2_HS_OE(mipi_dp_data2_HS_OE),
  .mipi_dp_data2_HS_OUT(mipi_dp_data2_HS_OUT),
  .mipi_dp_data2_LP_N_OE(mipi_dp_data2_LP_N_OE),
  .mipi_dp_data2_LP_N_OUT(mipi_dp_data2_LP_N_OUT),
  .mipi_dp_data2_LP_P_OE(mipi_dp_data2_LP_P_OE),
  .mipi_dp_data2_LP_P_OUT(mipi_dp_data2_LP_P_OUT),
  .mipi_dp_data2_RST(mipi_dp_data2_RST),
  .mipi_dp_data3_HS_OE(mipi_dp_data3_HS_OE),
  .mipi_dp_data3_HS_OUT(mipi_dp_data3_HS_OUT),
  .mipi_dp_data3_LP_N_OE(mipi_dp_data3_LP_N_OE),
  .mipi_dp_data3_LP_N_OUT(mipi_dp_data3_LP_N_OUT),
  .mipi_dp_data3_LP_P_OE(mipi_dp_data3_LP_P_OE),
  .mipi_dp_data3_LP_P_OUT(mipi_dp_data3_LP_P_OUT),
  .mipi_dp_data3_RST(mipi_dp_data3_RST)
);

//=================================================================================
//hdmi tx ctrl 
//=================================================================================
wire                            video_hs;
wire                            video_vs;
wire                            video_de;
wire[7:0]                       video_r;
wire[7:0]                       video_g;
wire[7:0]                       video_b;

assign tmds_tx_data0_TX_OE = 1'b1;
assign tmds_tx_data1_TX_OE = 1'b1;
assign tmds_tx_data2_TX_OE = 1'b1;
assign tmds_tx_clk_TX_OE   = 1'b1;

assign tmds_tx_data0_TX_RST = 1'b0;
assign tmds_tx_data1_TX_RST = 1'b0;
assign tmds_tx_data2_TX_RST = 1'b0;
assign tmds_tx_clk_TX_RST   = 1'b0;

color_bar #(.H_ACTIVE(MAX_HRES),.H_FP({8'd0,HFP}),.H_SYNC(2*HSP),.H_BP({8'd0,HBP}),
 .V_ACTIVE(MAX_VRES),.V_FP(VFP),.V_SYNC(VSP),.V_BP(VBP)) color_bar_m0(
 .clk(hdmi_tx_slow_clk),
 .rst(~hdmi_link_rst_n),
	.hs(video_hs),
	.vs(video_vs),
	.de(video_de),
	.rgb_r(video_r),
	.rgb_g(video_g),
	.rgb_b(video_b)
);

wire tx_video_hs,tx_video_vs,tx_video_de;
wire [23:0] tx_video_rgb;
video_startup_mux u_hdmi_source(.clk(hdmi_tx_slow_clk),.rst_n(hdmi_link_rst_n),
 .source_valid(display_read_seen),.using_source(camera_visible),
 .fallback_hs(video_hs),.fallback_vs(video_vs),.fallback_de(video_de),.fallback_rgb({video_r,video_g,video_b}),
 .source_hs(edge_hs),.source_vs(edge_vs),.source_de(edge_de),.source_rgb({edge_r,edge_g,edge_b}),
 .out_hs(tx_video_hs),.out_vs(tx_video_vs),.out_de(tx_video_de),.out_rgb(tx_video_rgb));
wire [9:0] tmds_data0;
wire [9:0] tmds_data1;
wire [9:0] tmds_data2;
wire [9:0] tmds_clk ;


dvi_encoder dvi_encoder_m0
(
 .pixelclk          (hdmi_tx_slow_clk),
 .rst_p             (~hdmi_link_rst_n),
 .i_bdata           (tx_video_rgb[7:0]),
 .i_gdata           (tx_video_rgb[15:8]),
 .i_rdata           (tx_video_rgb[23:16]),
 .i_hs              (tx_video_hs),
 .i_vs              (tx_video_vs),
 .i_de              (tx_video_de),
  .video_format     (2'b00),
  .video_VIC        (7'd0),
	.audio_L			    (24'd0),
  .audio_R			    (24'd0),
  .audio_valid		  (1'b0),
  .audio_N                (20'd6144),
  .audio_CTS              (20'd140000),
  .audio_sample_frequency (4'd2),
  .audio_word_length      (4'b0010),

	.tmds_data0    		(tmds_data0),
  .tmds_data1    		(tmds_data1),
  .tmds_data2    		(tmds_data2),
  .tmds_clk      	  (tmds_clk  )
);
assign tmds_tx_clk_TX_DATA   = ~tmds_clk;
assign tmds_tx_data0_TX_DATA = ~tmds_data0;
assign tmds_tx_data1_TX_DATA = ~tmds_data1;
assign tmds_tx_data2_TX_DATA = ~tmds_data2;



endmodule

`default_nettype wire
