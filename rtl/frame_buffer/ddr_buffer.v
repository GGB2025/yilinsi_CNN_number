`include "rtl/frame_buffer/tile12_stats_writer.v"
`include "rtl/frame_buffer/tile12_query_cache.v"
`include "rtl/frame_buffer/clip_axi_arbiter.v"
`include "rtl/frame_buffer/clip_copy_dma.v"
`include "rtl/frame_buffer/clip_controller.v"
`include "rtl/edge/frame_tile_statistics.v"
`include "rtl/frame_buffer/replay_bank_manager.v"
`include "rtl/frame_buffer/replay_ddr_reader.v"


`timescale 1ps/1ps
module ddr_buffer #(
parameter AXI_DATA_WIDTH = 512, //!AXI接口位宽
parameter AXI_ADDR_WIDTH = 33,  //!AXI地址位宽
parameter WR_FIFO_DEPTH	= 1024, //!Write fifo depth   
parameter RD_FIFO_DEPTH = 1024, //!read fifo depth
parameter FB_NUM			= 	3,//2 buffer ,3 buffer   
parameter MAX_VID_WIDTH		=	1920 ,//video width 
parameter MAX_VID_HIGHT		=	1080 ,//wideo height
parameter START_ADDR				=	33'h000201900,
parameter BURST_LEN       = 8'd15,
parameter I_VID_WIDTH = 16,
parameter ASPECT_SUPPORT=0,VIDEO_SUPPORT=0,SMALL_TILES=0,LEGACY_SNAPSHOTS=1,CLIP_CLK_HZ=100000000,CLIP_DURATION_MS=10000,
parameter AXI_STRB_WIDTH = AXI_DATA_WIDTH/8//!总共的字节数量，= AXI_DATA_WIDTH/8

) (

input 											axi_clk,
input                       wr_clk_rst_n,
input                       axi_clk_rst_n,
input                       rd_clk_rst_n,
input 											rd_start,
input											wr_start, // pulse signal 

// input		[AXI_ADDR_WIDTH-1:0]				start_wr_addr,
// input		[AXI_ADDR_WIDTH-1:0]				start_rd_addr,
input 		[31:0] 								wr_busrt_len,
input 		[31:0] 								rd_burst_len,
output		[7:0] test_cnt ,

input                     wr_fifo_rst_p,
input											wr_fifo_wrclk,
input											wr_fifo_wren,
output											wr_fifo_wrfull,
input	 [AXI_DATA_WIDTH-1:0]					wr_fifo_wrdata, 
input											rd_fifo_rdclk,
input                       rd_fifo_rst_p,
output											rd_fifo_rdvalid,
output	 [AXI_DATA_WIDTH-1:0] 					rd_fifo_rddata,
output wire										rd_fifo_rdempty,
input	 wire									rd_fifo_rden,

output 	[5:0] 									awid,
output  [AXI_ADDR_WIDTH-1:0] 					awaddr,
output  [8-1:0] 					awlen,
output  [2:0] 									awsize,
output  [1:0] 									awburst,
output  [3:0] 									awcache,
output [2:0]                    awprot,
output  										awlock,
output  										awvalid,
output  										awcobuf,
output  										awapcmd,
output  										awallstrb,
output  										awqos,
input 											awready,

output [5:0] 									arid,
output  [AXI_ADDR_WIDTH-1:0] 					araddr,
output  [8-1:0] 					arlen,
output  [2:0] 									arsize,
output  [1:0] 									arburst,
output  										arlock,
output  										arvalid,
output  										arapcmd,
output 											arqos,
input 											arready,
output  [3:0] 									arcache,
output [2:0]                    arprot,
output  [AXI_DATA_WIDTH-1:0] 					wdata,  
output	[31:0]									test_wdata,
output	[31:0]									test_rdata,
output  [AXI_STRB_WIDTH-1:0] 					wstrb,
output  										wlast,
output  										wvalid,
input 											wready,

input [5:0] 									rid,
input [AXI_DATA_WIDTH-1:0] 						rdata,
input 											rlast,
input 											rvalid,
output  										rready,
input [1:0] 									rresp,
output[31:0]									wr_fifo_rd_data_test,
input [5:0] 									bid,
input 											bvalid,
output  										bready,

input wire [1:0] bresp,
input wire split_view,query_clk,query_rst_n,input wire [13:0] query_tile,input wire [6:0] query_row,prefetch_row,output wire [31:0] tile_score,output wire tile_ready,output wire read_split_layout,
input wire motion_enable,hold_enable,hold_refresh,input wire [2:0] playback_options,output wire read_motion_layout,read_hold_layout,
output wire display_source_valid,
input wire replay_command_valid,
input wire [3:0] replay_command_id,
output wire [1:0] replay_mode,
output wire [3:0] replay_count,replay_status,
output wire [2:0] replay_selected,
output wire [27:0] clip_status_bus,
output [7:0] test_BURST_LEN
);
assign test_BURST_LEN = BURST_LEN;
wire [AXI_ADDR_WIDTH-1:0] frame_awaddr;
wire [7:0] frame_awlen;
wire  frame_awvalid;
wire  frame_awready;
wire [AXI_DATA_WIDTH-1:0] frame_wdata;
wire  frame_wlast;
wire  frame_wvalid;
wire  frame_wready;
wire [1:0] frame_bresp;
wire  frame_bvalid;
wire  frame_bready;
wire [AXI_ADDR_WIDTH-1:0] frame_araddr;
wire [7:0] frame_arlen;
wire  frame_arvalid;
wire  frame_arready;
wire [AXI_DATA_WIDTH-1:0] frame_rdata;
wire  frame_rlast;
wire  frame_rvalid;
wire  frame_rready;
wire [1:0] frame_rresp;
wire wr_raw_done,wr_raw_error,writer_wready,stats_input_ready,allow_frame_start;


//=============================================================
//reg define 
//=============================================================   


//=============================================================
//wire define 
//============================================================= 



wire		                        wr_sw_ack           ;
wire		                        wr_sw 		          ;
wire		                        rd_sw			          ;
wire		                        rd_sw_ack           ;
wire		[AXI_ADDR_WIDTH-1:0]		wr_start_addr       ;
wire		[AXI_ADDR_WIDTH-1:0]    rd_start_addr       ; 

//=============================================================  
//RTL                                                     
//=============================================================  



wire wr_begin,wr_done,wr_error,rd_begin,rd_compare,rd_valid;
wire [AXI_ADDR_WIDTH-1:0] rd_right_addr,legacy_left_addr,legacy_right_addr;
wire [AXI_ADDR_WIDTH-1:0] native_awaddr;
wire [7:0] native_awlen;
wire  native_awvalid;
wire  native_awready;
wire [AXI_DATA_WIDTH-1:0] native_wdata;
wire  native_wlast;
wire  native_wvalid;
wire  native_wready;
wire [1:0] native_bresp;
wire  native_bvalid;
wire  native_bready;
wire [AXI_ADDR_WIDTH-1:0] native_araddr;
wire [7:0] native_arlen;
wire  native_arvalid;
wire  native_arready;
wire [AXI_DATA_WIDTH-1:0] native_rdata;
wire  native_rlast;
wire  native_rvalid;
wire  native_rready;
wire [1:0] native_rresp;
assign writer_wready=native_wready && (!SMALL_TILES || stats_input_ready);
wire read_error;
wire clip_enable,clip_pair,copy_lease_valid;wire [3:0] copy_lease_bank,committed_bank;
wire [8:0] clip_count,clip_selected;wire [3:0] clip_status,clip_seconds;wire clip_recording,clip_paused;wire [1:0] clip_mode;
wire [AXI_ADDR_WIDTH-1:0] clip_left_addr,clip_right_addr;
wire native_command_valid=replay_command_valid && (!VIDEO_SUPPORT || (replay_command_id!=0 && replay_command_id!=11 && replay_command_id!=12));
wire [3:0] native_command_id=VIDEO_SUPPORT && (replay_command_id==6 || replay_command_id==7 || replay_command_id==10 || replay_command_id==13) ? 4'd1:replay_command_id;
assign rd_start_addr=clip_enable ? clip_left_addr:legacy_left_addr;
assign rd_right_addr=clip_enable ? clip_right_addr:legacy_right_addr;
assign display_source_valid=clip_enable ? clip_count!=0:rd_valid;
assign clip_status_bus={clip_status,clip_count,clip_selected,clip_seconds,clip_recording,clip_paused};
assign awid=0;assign awsize=$clog2(AXI_STRB_WIDTH);assign awburst=1;assign awcache=3;assign awprot=2;assign awlock=0;
assign awcobuf=0;assign awapcmd=0;assign awallstrb=0;assign awqos=0;assign wstrb={AXI_STRB_WIDTH{1'b1}};
assign arid=0;assign arsize=4;assign arburst=1;assign arcache=3;assign arprot=0;assign arlock=0;assign arapcmd=0;assign arqos=0;

ddr_wr_buffer # (
    .AXI_DATA_WIDTH(AXI_DATA_WIDTH),
    .AXI_ADDR_WIDTH(AXI_ADDR_WIDTH),
    .WR_FIFO_DEPTH(WR_FIFO_DEPTH),
    .BURST_LEN (BURST_LEN        )
  )

  u_ddr_wr_buffer (//_inst
    .axi_clk(axi_clk),
    .rst_n(axi_clk_rst_n),//(rst_n),
    .wr_start(wr_start && allow_frame_start),
    .start_addr(wr_start_addr),//(0),//
    .total_burst_len(wr_busrt_len[24:0]),
/*i*/.bank_sw_ack	(wr_sw_ack   	),
/*o*/.bank_sw 		  (wr_sw  		 	),
    .test_cnt(test_cnt),
    .wr_fifo_rst_p(wr_fifo_rst_p),
    .wr_fifo_wrclk(wr_fifo_wrclk),
    .wr_fifo_wren(wr_fifo_wren),
    .wr_fifo_wrfull(wr_fifo_wrfull),
    .wr_fifo_wrdata(wr_fifo_wrdata),
    .awid(),
    .awaddr(native_awaddr),
    .awlen(native_awlen),
    .awsize(),
    .awburst(),
    .awcache(),
    .awlock(),
    .awvalid(native_awvalid),
    .awcobuf(),
    .awapcmd(),
    .awallstrb(),
    .awprot(),
    .awqos(),
    .awready(native_awready),
    .wdata(native_wdata),
    .wstrb(),
    .wlast(native_wlast),
    .wvalid(native_wvalid),
    .wready(writer_wready),
	  .bid	( bid			),
    .bresp(native_bresp),.frame_begin(wr_begin),.frame_done(wr_raw_done),.frame_error(wr_raw_error),
    .bvalid(native_bvalid),
    .bready(native_bready)
  );


assign test_wdata = frame_wdata[32:0];
assign test_rdata = frame_rdata[32:0];
//=============================================================================================
// FIFO RD_PROCESSING
//=============================================================================================


wire capture_busy,rd_temporal;
 (* async_reg="true" *)reg [1:0] split_sync;
 (* async_reg="true" *)reg [2:0] analysis_meta,analysis_sync;
 wire [3:0] read_bank;wire actual_layout;
 wire actual_motion,actual_hold,reference_valid,held_valid;
 (* async_reg="true" *)reg [3:0] bank_meta,bank_sync;
 (* async_reg="true" *)reg layout_meta,layout_sync;
 (* async_reg="true" *)reg [1:0] context_meta,context_sync;
 always @(posedge axi_clk or negedge axi_clk_rst_n)
  if(!axi_clk_rst_n)split_sync<=0;else split_sync<={split_sync[0],split_view};
 always @(posedge axi_clk or negedge axi_clk_rst_n)
  if(!axi_clk_rst_n)begin analysis_meta<=0;analysis_sync<=0;end
  else begin analysis_meta<={hold_refresh===1'b1,hold_enable===1'b1,motion_enable===1'b1};analysis_sync<=analysis_meta;end
 // Cross into the existing DDR output domain first. Its 70-MHz clock and
 // the 140-MHz query clock share the video PLL and are timed synchronously.
 always @(posedge rd_fifo_rdclk or negedge rd_clk_rst_n)begin
  if(!rd_clk_rst_n)begin bank_meta<=0;bank_sync<=0;layout_meta<=0;layout_sync<=0;context_meta<=0;context_sync<=0;end
  else begin bank_meta<=read_bank;bank_sync<=bank_meta;layout_meta<=actual_layout;layout_sync<=layout_meta;context_meta<={actual_hold,actual_motion};context_sync<=context_meta;end
 end
 assign read_split_layout=layout_sync;
 assign {read_hold_layout,read_motion_layout}=context_sync;
 generate if(ASPECT_SUPPORT && !SMALL_TILES)begin: regional_statistics
 wire [3:0] legacy_score;
 frame_tile_statistics #(.WIDTH(MAX_VID_WIDTH*2),.HEIGHT(MAX_VID_HIGHT)) u_tile_statistics(
  .clk(axi_clk),.rst_n(axi_clk_rst_n),.frame_begin(wr_begin),.beat_valid(native_wvalid && writer_wready),
  .write_bank(wr_start_addr[25:22]),.data(native_wdata),.query_clk(query_clk),.query_bank(bank_sync),.query_tile(query_tile[9:0]),.score(legacy_score),.update_valid(),.update_address(),.update_score());
 assign tile_score={28'd0,legacy_score};assign tile_ready=1;
 end else if(!SMALL_TILES)begin assign tile_score=0;assign tile_ready=1;end endgenerate
wire [AXI_ADDR_WIDTH-1:0] rd_previous_addr,rd_older_addr;
assign wr_sw_ack=1'b1;
replay_bank_manager #(.SNAPSHOTS(LEGACY_SNAPSHOTS),.ADDR_WIDTH(AXI_ADDR_WIDTH),.START_ADDR(START_ADDR),
 .FRAME_WORDS(MAX_VID_WIDTH*MAX_VID_HIGHT*2/16),.LEASE_SUPPORT(VIDEO_SUPPORT)) u_history(
 .clk(axi_clk),.rst_n(axi_clk_rst_n),
 .command_valid(native_command_valid),.command_id(native_command_id),
 .wr_begin(wr_begin),.wr_done(wr_done),.wr_error(wr_error),.frame_words(wr_busrt_len),
 .rd_begin(rd_begin),.copy_lease_valid(copy_lease_valid),.copy_lease_bank(copy_lease_bank),.reader_bypass(clip_enable),.committed_bank(committed_bank),
 .motion_read(analysis_sync[0]),.hold_frame(analysis_sync[1]),.hold_refresh(analysis_sync[2]),.motion_reference_valid(reference_valid),.hold_valid(held_valid),
 .wr_addr(wr_start_addr),.rd_left_addr(legacy_left_addr),
 .rd_right_addr(legacy_right_addr),.rd_compare(rd_compare),.rd_valid(rd_valid),
 .rd_temporal(rd_temporal),.rd_previous_addr(rd_previous_addr),.rd_older_addr(rd_older_addr),
 .view_mode(replay_mode),.saved_count(replay_count),.selected(replay_selected),
 .status(replay_status),.capture_busy(capture_busy));
replay_ddr_reader #(.AXI_ADDR_WIDTH(AXI_ADDR_WIDTH),.RD_FIFO_DEPTH(RD_FIFO_DEPTH),
 .BURST_LEN(BURST_LEN),.ASPECT_SUPPORT(ASPECT_SUPPORT),.CLIP_SUPPORT(VIDEO_SUPPORT),.IMAGE_WIDTH(MAX_VID_WIDTH*2),.IMAGE_HEIGHT(MAX_VID_HIGHT)) u_replay_reader(
 .axi_clk(axi_clk),.rst_n(axi_clk_rst_n),.start(rd_start),.rd_fifo_rst_p(rd_fifo_rst_p),
 .left_addr(rd_start_addr),.right_addr(rd_right_addr),.compare_enable(rd_compare),
 .split_view(split_sync[1]),.read_bank(read_bank),.read_split_layout(actual_layout),
 .motion_enable(analysis_sync[0]),.motion_reference_valid(reference_valid),.hold_enable(held_valid),.read_motion_layout(actual_motion),.read_hold_layout(actual_hold),
 // Small-tile statistics describe this acquired frame; do not blend pixels
 // from historical frames after collecting its thresholds.
 .frame_valid(display_source_valid),.frame_begin(rd_begin),.temporal_enable(rd_temporal && !clip_enable && !SMALL_TILES),.clip_enable(clip_enable),.clip_compare(clip_pair),
 .previous_addr(rd_previous_addr),.older_addr(rd_older_addr),
 .rd_fifo_rdclk(rd_fifo_rdclk),.rd_fifo_rden(rd_fifo_rden),
 .rd_fifo_rdvalid(rd_fifo_rdvalid),.rd_fifo_rddata(rd_fifo_rddata),.rd_fifo_rdempty(rd_fifo_rdempty),
 .arid(),.araddr(native_araddr),.arlen(native_arlen),.arsize(),.arburst(),
 .arlock(),.arvalid(native_arvalid),.arapcmd(),.arqos(),.arready(native_arready),
 .arprot(),.arcache(),.rdata(native_rdata),.rlast(native_rlast),.rvalid(native_rvalid),
 .rready(native_rready),.rresp(native_rresp),.read_error(read_error));

/*----------------------------------------------------------------------------------*\
                                 The function code
\*----------------------------------------------------------------------------------*/
function integer clogb2;
input [31:0] value;
begin
value = value - 1;
for (clogb2 = 0; value > 0; clogb2 = clogb2 + 1)
value = value >> 1;
end
endfunction

generate if(VIDEO_SUPPORT)begin: video10s
 wire copy_start,meta_start,dma_busy,copy_done,copy_error,meta_done,meta_error;
 wire [AXI_ADDR_WIDTH-1:0] copy_source;wire [8:0] copy_index,meta_index,meta_tag;wire [13:0] copy_stamp,meta_stamp;
 wire [AXI_ADDR_WIDTH-1:0] dma_awaddr;
 wire [7:0] dma_awlen;
 wire  dma_awvalid;
 wire  dma_awready;
 wire [AXI_DATA_WIDTH-1:0] dma_wdata;
 wire  dma_wlast;
 wire  dma_wvalid;
 wire  dma_wready;
 wire [1:0] dma_bresp;
 wire  dma_bvalid;
 wire  dma_bready;
 wire [AXI_ADDR_WIDTH-1:0] dma_araddr;
 wire [7:0] dma_arlen;
 wire  dma_arvalid;
 wire  dma_arready;
 wire [AXI_DATA_WIDTH-1:0] dma_rdata;
 wire  dma_rlast;
 wire  dma_rvalid;
 wire  dma_rready;
 wire [1:0] dma_rresp;
 clip_controller #(.A(AXI_ADDR_WIDTH),.CLK_HZ(CLIP_CLK_HZ),.DURATION_MS(CLIP_DURATION_MS),.FULL_WORDS(MAX_VID_WIDTH*MAX_VID_HIGHT*2/16),.FULL_BASE(START_ADDR)) control(
  .clk(axi_clk),.rst_n(axi_clk_rst_n),.playback_options(playback_options),.command_valid(replay_command_valid),.command_id(replay_command_id),
  .wr_begin(wr_begin),.wr_done(wr_done),.wr_error(wr_error),.frame_words(wr_busrt_len),.committed_bank(committed_bank),.rd_begin(rd_begin),
  .dma_busy(dma_busy),.dma_copy_done(copy_done),.dma_copy_error(copy_error),.dma_meta_done(meta_done),.dma_meta_error(meta_error),.dma_meta_stamp(meta_stamp),.dma_meta_tag(meta_tag),
  .copy_start(copy_start),.meta_start(meta_start),.copy_source(copy_source),.copy_index(copy_index),.copy_stamp(copy_stamp),.meta_index(meta_index),
  .lease_valid(copy_lease_valid),.lease_bank(copy_lease_bank),.clip_enable(clip_enable),.clip_compare(clip_pair),.left_addr(clip_left_addr),.right_addr(clip_right_addr),
  .saved_count(clip_count),.selected(clip_selected),.status(clip_status),.record_seconds(clip_seconds),.recording(clip_recording),.paused(clip_paused),.mode(clip_mode));
 clip_copy_dma #(.A(AXI_ADDR_WIDTH),.W(MAX_VID_WIDTH*2),.H(MAX_VID_HIGHT)) copier(
  .clk(axi_clk),.rst_n(axi_clk_rst_n),.copy_start(copy_start),.source_addr(copy_source),.copy_index(copy_index),.copy_stamp(copy_stamp),
  .meta_start(meta_start),.meta_index(meta_index),.busy(dma_busy),.copy_done(copy_done),.copy_error(copy_error),.meta_done(meta_done),.meta_error(meta_error),.meta_stamp(meta_stamp),.meta_tag(meta_tag),
  .awaddr(dma_awaddr),
  .awlen(dma_awlen),
  .awvalid(dma_awvalid),
  .awready(dma_awready),
  .wdata(dma_wdata),
  .wlast(dma_wlast),
  .wvalid(dma_wvalid),
  .wready(dma_wready),
  .bresp(dma_bresp),
  .bvalid(dma_bvalid),
  .bready(dma_bready),
  .araddr(dma_araddr),
  .arlen(dma_arlen),
  .arvalid(dma_arvalid),
  .arready(dma_arready),
  .rdata(dma_rdata),
  .rlast(dma_rlast),
  .rvalid(dma_rvalid),
  .rready(dma_rready),
  .rresp(dma_rresp));
 clip_axi_arbiter #(.A(AXI_ADDR_WIDTH)) bus(.clk(axi_clk),.rst_n(axi_clk_rst_n),
  .a0_awaddr(native_awaddr),
  .a0_awlen(native_awlen),
  .a0_awvalid(native_awvalid),
  .a0_awready(native_awready),
  .a0_wdata(native_wdata),
  .a0_wlast(native_wlast),
  .a0_wvalid(native_wvalid && (!SMALL_TILES || stats_input_ready)),
  .a0_wready(native_wready),
  .a0_bresp(native_bresp),
  .a0_bvalid(native_bvalid),
  .a0_bready(native_bready),
  .a0_araddr(native_araddr),
  .a0_arlen(native_arlen),
  .a0_arvalid(native_arvalid),
  .a0_arready(native_arready),
  .a0_rdata(native_rdata),
  .a0_rlast(native_rlast),
  .a0_rvalid(native_rvalid),
  .a0_rready(native_rready),
  .a0_rresp(native_rresp),
  .a1_awaddr(dma_awaddr),
  .a1_awlen(dma_awlen),
  .a1_awvalid(dma_awvalid),
  .a1_awready(dma_awready),
  .a1_wdata(dma_wdata),
  .a1_wlast(dma_wlast),
  .a1_wvalid(dma_wvalid),
  .a1_wready(dma_wready),
  .a1_bresp(dma_bresp),
  .a1_bvalid(dma_bvalid),
  .a1_bready(dma_bready),
  .a1_araddr(dma_araddr),
  .a1_arlen(dma_arlen),
  .a1_arvalid(dma_arvalid),
  .a1_arready(dma_arready),
  .a1_rdata(dma_rdata),
  .a1_rlast(dma_rlast),
  .a1_rvalid(dma_rvalid),
  .a1_rready(dma_rready),
  .a1_rresp(dma_rresp),
  .awaddr(frame_awaddr),
  .awlen(frame_awlen),
  .awvalid(frame_awvalid),
  .awready(frame_awready),
  .wdata(frame_wdata),
  .wlast(frame_wlast),
  .wvalid(frame_wvalid),
  .wready(frame_wready),
  .bresp(frame_bresp),
  .bvalid(frame_bvalid),
  .bready(frame_bready),
  .araddr(frame_araddr),
  .arlen(frame_arlen),
  .arvalid(frame_arvalid),
  .arready(frame_arready),
  .rdata(frame_rdata),
  .rlast(frame_rlast),
  .rvalid(frame_rvalid),
  .rready(frame_rready),
  .rresp(frame_rresp));
end else begin: no_video
 assign frame_awaddr=native_awaddr;
 assign frame_awlen=native_awlen;
 assign frame_awvalid=native_awvalid;
 assign native_awready=frame_awready;
 assign frame_wdata=native_wdata;
 assign frame_wlast=native_wlast;
 assign frame_wvalid=native_wvalid && (!SMALL_TILES || stats_input_ready);
 assign native_wready=frame_wready;
 assign native_bresp=frame_bresp;
 assign native_bvalid=frame_bvalid;
 assign frame_bready=native_bready;
 assign frame_araddr=native_araddr;
 assign frame_arlen=native_arlen;
 assign frame_arvalid=native_arvalid;
 assign native_arready=frame_arready;
 assign native_rdata=frame_rdata;
 assign native_rlast=frame_rlast;
 assign native_rvalid=frame_rvalid;
 assign frame_rready=native_rready;
 assign native_rresp=frame_rresp;
 assign clip_enable=0;assign clip_pair=0;assign copy_lease_valid=0;assign copy_lease_bank=0;
 assign clip_left_addr=0;assign clip_right_addr=0;assign clip_count=0;assign clip_selected=0;assign clip_status=0;assign clip_seconds=0;assign clip_recording=0;assign clip_paused=0;assign clip_mode=0;
end endgenerate

generate if(SMALL_TILES)begin: small_tiles
 wire stats_done,stats_error,stats_busy;
 reg join_busy,raw_seen,stats_seen,raw_err,joined_done,joined_error;
 assign wr_done=joined_done;assign wr_error=joined_error;
 assign allow_frame_start=!join_busy && !joined_done && !stats_busy;
 always @(posedge axi_clk or negedge axi_clk_rst_n)begin
  if(!axi_clk_rst_n)begin join_busy<=0;raw_seen<=0;stats_seen<=0;raw_err<=0;joined_done<=0;joined_error<=0;end
  else begin
   joined_done<=0;
   if(wr_begin)begin join_busy<=1;raw_seen<=0;stats_seen<=0;raw_err<=0;joined_error<=0;end
   else if(join_busy)begin
    if(wr_raw_done)begin raw_seen<=1;raw_err<=wr_raw_error;end
    if(stats_done)stats_seen<=1;
    if((raw_seen || wr_raw_done) && (stats_seen || stats_done))begin joined_done<=1;joined_error<=raw_err || wr_raw_error || stats_error;join_busy<=0;end
   end
  end
 end
 wire [AXI_ADDR_WIDTH-1:0] meta_awaddr;
 wire [7:0] meta_awlen;
 wire  meta_awvalid;
 wire  meta_awready;
 wire [AXI_DATA_WIDTH-1:0] meta_wdata;
 wire  meta_wlast;
 wire  meta_wvalid;
 wire  meta_wready;
 wire [1:0] meta_bresp;
 wire  meta_bvalid;
 wire  meta_bready;
 wire [AXI_ADDR_WIDTH-1:0] meta_araddr;
 wire [7:0] meta_arlen;
 wire  meta_arvalid;
 wire  meta_arready;
 wire [AXI_DATA_WIDTH-1:0] meta_rdata;
 wire  meta_rlast;
 wire  meta_rvalid;
 wire  meta_rready;
 wire [1:0] meta_rresp;
 tile12_stats_writer #(.A(AXI_ADDR_WIDTH),.WIDTH(MAX_VID_WIDTH*2),.HEIGHT(MAX_VID_HIGHT),.BASE(START_ADDR)) writer(
  .clk(axi_clk),.rst_n(axi_clk_rst_n),.frame_begin(wr_begin),.frame_abort(wr_raw_done && (wr_raw_error || wr_busrt_len!=MAX_VID_WIDTH*MAX_VID_HIGHT*2/16)),.write_bank(wr_start_addr[25:22]),
  .beat_valid(native_wvalid && writer_wready),.data(native_wdata),.input_ready(stats_input_ready),.done(stats_done),.error(stats_error),.busy(stats_busy),
  .awaddr(meta_awaddr),
  .awlen(meta_awlen),
  .awvalid(meta_awvalid),
  .awready(meta_awready),
  .wdata(meta_wdata),
  .wlast(meta_wlast),
  .wvalid(meta_wvalid),
  .wready(meta_wready),
  .bresp(meta_bresp),
  .bvalid(meta_bvalid),
  .bready(meta_bready));
 tile12_query_cache #(.A(AXI_ADDR_WIDTH),.WIDTH(MAX_VID_WIDTH*2),.HEIGHT(MAX_VID_HIGHT),.BASE(START_ADDR)) cache(
  .clk(axi_clk),.rst_n(axi_clk_rst_n),.read_begin(rd_begin),.read_valid(rd_valid && !clip_enable),.read_bank(rd_start_addr[25:22]),
  .query_clk(query_clk),.query_rst_n(query_rst_n),.query_bank(bank_sync),.query_tile(query_tile),.query_row(query_row),.prefetch_row(prefetch_row),.score(tile_score),.score_ready(tile_ready),
  .araddr(meta_araddr),
  .arlen(meta_arlen),
  .arvalid(meta_arvalid),
  .arready(meta_arready),
  .rdata(meta_rdata),
  .rlast(meta_rlast),
  .rvalid(meta_rvalid),
  .rready(meta_rready),
  .rresp(meta_rresp));
 clip_axi_arbiter #(.A(AXI_ADDR_WIDTH)) metadata_bus(.clk(axi_clk),.rst_n(axi_clk_rst_n),
  .a0_awaddr(frame_awaddr),
  .a0_awlen(frame_awlen),
  .a0_awvalid(frame_awvalid),
  .a0_awready(frame_awready),
  .a0_wdata(frame_wdata),
  .a0_wlast(frame_wlast),
  .a0_wvalid(frame_wvalid),
  .a0_wready(frame_wready),
  .a0_bresp(frame_bresp),
  .a0_bvalid(frame_bvalid),
  .a0_bready(frame_bready),
  .a0_araddr(frame_araddr),
  .a0_arlen(frame_arlen),
  .a0_arvalid(frame_arvalid),
  .a0_arready(frame_arready),
  .a0_rdata(frame_rdata),
  .a0_rlast(frame_rlast),
  .a0_rvalid(frame_rvalid),
  .a0_rready(frame_rready),
  .a0_rresp(frame_rresp),
  .a1_awaddr(meta_awaddr),
  .a1_awlen(meta_awlen),
  .a1_awvalid(meta_awvalid),
  .a1_awready(meta_awready),
  .a1_wdata(meta_wdata),
  .a1_wlast(meta_wlast),
  .a1_wvalid(meta_wvalid),
  .a1_wready(meta_wready),
  .a1_bresp(meta_bresp),
  .a1_bvalid(meta_bvalid),
  .a1_bready(meta_bready),
  .a1_araddr(meta_araddr),
  .a1_arlen(meta_arlen),
  .a1_arvalid(meta_arvalid),
  .a1_arready(meta_arready),
  .a1_rdata(meta_rdata),
  .a1_rlast(meta_rlast),
  .a1_rvalid(meta_rvalid),
  .a1_rready(meta_rready),
  .a1_rresp(meta_rresp),
  .awaddr(awaddr),
  .awlen(awlen),
  .awvalid(awvalid),
  .awready(awready),
  .wdata(wdata),
  .wlast(wlast),
  .wvalid(wvalid),
  .wready(wready),
  .bresp(bresp),
  .bvalid(bvalid),
  .bready(bready),
  .araddr(araddr),
  .arlen(arlen),
  .arvalid(arvalid),
  .arready(arready),
  .rdata(rdata),
  .rlast(rlast),
  .rvalid(rvalid),
  .rready(rready),
  .rresp(rresp));
end else begin
 assign wr_done=wr_raw_done;assign wr_error=wr_raw_error;assign stats_input_ready=1;assign allow_frame_start=1;
 assign awaddr=frame_awaddr;
 assign awlen=frame_awlen;
 assign awvalid=frame_awvalid;
 assign frame_awready=awready;
 assign wdata=frame_wdata;
 assign wlast=frame_wlast;
 assign wvalid=frame_wvalid;
 assign frame_wready=wready;
 assign frame_bresp=bresp;
 assign frame_bvalid=bvalid;
 assign bready=frame_bready;
 assign araddr=frame_araddr;
 assign arlen=frame_arlen;
 assign arvalid=frame_arvalid;
 assign frame_arready=arready;
 assign frame_rdata=rdata;
 assign frame_rlast=rlast;
 assign frame_rvalid=rvalid;
 assign rready=frame_rready;
 assign frame_rresp=rresp;
end endgenerate
endmodule
