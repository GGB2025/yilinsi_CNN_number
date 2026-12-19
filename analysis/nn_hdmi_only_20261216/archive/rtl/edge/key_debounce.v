//=============================================================================
//  File    : key_debounce.v
//  Brief   : 按键消抖（对应赛题“高阶挑战 2：实时阈值调节”的按键输入）
//
//            输入按键为低有效（按下接地）。模块内部先做两级同步，
//            再用计数器滤除抖动，最终输出一个单周期的“按下”脉冲。
//=============================================================================


module key_debounce #(
    parameter CNT_WIDTH = 22,
    parameter CNT_MAX   = 22'd2799999
)(
    input  wire                  clk,
    input  wire                  rst_n,
    input  wire                  key_in,      // 原始按键（低有效）
    output reg                   key_press    // 按下脉冲（单周期，高有效）
);

    //-------------------------------------------------------------------------
    // 两级同步，消除亚稳态
    //-------------------------------------------------------------------------
    (* async_reg="true" *) reg [1:0] sync;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            sync <= 2'b11;
        else
            sync <= {sync[0], key_in};
    end

    wire key_sync = sync[1];

    //-------------------------------------------------------------------------
    // 消抖计数：电平稳定 CNT_MAX 个时钟才认为状态改变
    //-------------------------------------------------------------------------
    reg [CNT_WIDTH-1:0] cnt;
    reg                 key_state;      // 稳定后的按键状态（低有效）

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            cnt       <= {CNT_WIDTH{1'b0}};
            key_state <= 1'b1;
        end else if (key_sync != key_state) begin
            if (cnt == CNT_MAX[CNT_WIDTH-1:0]) begin
                key_state <= key_sync;
                cnt       <= {CNT_WIDTH{1'b0}};
            end else begin
                cnt <= cnt + 1'b1;
            end
        end else begin
            cnt <= {CNT_WIDTH{1'b0}};
        end
    end

    //-------------------------------------------------------------------------
    // 检测 1 -> 0 的下降沿（按下），输出单周期脉冲
    //-------------------------------------------------------------------------
    reg key_state_d;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            key_state_d <= 1'b1;
        else
            key_state_d <= key_state;
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            key_press <= 1'b0;
        else
            key_press <= key_state_d & ~key_state;
    end

endmodule
