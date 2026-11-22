`timescale 1ns / 1ps

//tg16 video top
//the checkpoint top plus the vdc, vce, frame buffer and hdmi out
//runs vdc_test.mem from block ram

module tg16_video_top (
    input  logic        Clk,                 //100 MHz board clock
    input  logic        reset_rtl_0,         //BTN0, active high

    //usb keyboard chip
    input  logic [0:0]  gpio_usb_int_tri_i,
    output logic        gpio_usb_rst_tri_o,
    input  logic        usb_spi_miso,
    output logic        usb_spi_mosi,
    output logic        usb_spi_sclk,
    output logic        usb_spi_ss,

    //uart
    input  logic        uart_rtl_0_rxd,
    output logic        uart_rtl_0_txd,

    //hdmi
    output logic        hdmi_tmds_clk_n,
    output logic        hdmi_tmds_clk_p,
    output logic [2:0]  hdmi_tmds_data_n,
    output logic [2:0]  hdmi_tmds_data_p,

    //hex displays
    output logic [7:0]  hex_segA,
    output logic [3:0]  hex_gridA,
    output logic [7:0]  hex_segB,
    output logic [3:0]  hex_gridB,

    //switches and leds
    input  logic [15:0] SW,
    output logic [15:0] LED
);

    logic reset_ah;                          //reset, active high
    logic clk_cpu;                           //43 MHz console clock
    logic clk_pix;                           //25 MHz pixel clock
    logic clk_pix5;                          //125 MHz hdmi bit clock
    logic locked;                            //clocks are stable
    logic [31:0] keycode0_gpio;              //joypad byte from the microblaze
    logic [31:0] keycode1_gpio;              //not used

    assign reset_ah = reset_rtl_0;

    //microblaze block design, usb keyboard and the clocks
    mb_block mb_block_i (
        .clk_100MHz               (Clk),
        .gpio_usb_int_tri_i       (gpio_usb_int_tri_i),
        .gpio_usb_keycode_0_tri_o (keycode0_gpio),
        .gpio_usb_keycode_1_tri_o (keycode1_gpio),
        .gpio_usb_rst_tri_o       (gpio_usb_rst_tri_o),
        .reset_rtl_0              (~reset_ah),
        .uart_rtl_0_rxd           (uart_rtl_0_rxd),
        .uart_rtl_0_txd           (uart_rtl_0_txd),
        .usb_spi_miso             (usb_spi_miso),
        .usb_spi_mosi             (usb_spi_mosi),
        .usb_spi_sclk             (usb_spi_sclk),
        .usb_spi_ss               (usb_spi_ss),
        .clk_cpu                  (clk_cpu),
        .clk_locked               (locked),
        .clk_pix                  (clk_pix),
        .clk_pix5                 (clk_pix5)
    );

    //console reset
    logic [7:0] rst_pipe = 8'hFF;            //starts in reset
    logic       cpu_reset;

    always_ff @(posedge clk_cpu) begin
        rst_pipe <= {rst_pipe[6:0], (reset_ah | ~locked)};   //shift in the reset
    end

    assign cpu_reset = rst_pipe[7];

    //hdmi side reset
    logic pix_reset;
    cdc_sync #(.WIDTH(1)) u_sync_pixrst (.clk(clk_pix), .d(reset_ah | ~locked), .q(pix_reset));

    //joypad and switches into clk_cpu
    logic [7:0] pad_usb;                     //from the keyboard
    logic [7:0] pad_sw;                      //from SW[15:8]
    logic [7:0] pad;                         //both together
    logic [1:0] sw_sync;                     //SW[1:0]

    cdc_sync #(.WIDTH(8))  u_sync_pad (.clk(clk_cpu), .d(keycode0_gpio[7:0]), .q(pad_usb));
    cdc_sync #(.WIDTH(10)) u_sync_sw  (.clk(clk_cpu), .d({SW[15:8], SW[1:0]}), .q({pad_sw, sw_sync}));

    assign pad = pad_usb | pad_sw;           //keyboard or switches

    //cpu bus signals
    logic [20:0] bus_addr;
    logic [7:0]  bus_dout;
    logic [7:0]  ext_din;                    //data from the video chips
    logic [7:0]  vce_dout;
    logic [7:0]  vdc_dout;
    logic        bus_rd, bus_we, bus_stb;
    logic        cs_vce, cs_vdc;
    logic        vdc_irq;
    logic [15:0] pc;
    logic [7:0]  reg_a, reg_p;
    logic [7:0]  port0, port1;               //debug ports
    logic        speed_hi;

    //cpu system with the vdc test rom
    tg16_cpu_system #(
        .ROM_FILE   ("vdc_test.mem"),
        .ROM_ADDR_W (13),
        .CLK_DIV    (6)
    ) u_system (
        .clk       (clk_cpu),
        .reset     (cpu_reset),
        .run       (~sw_sync[0]),            //SW0 up freezes the cpu
        .pad       (pad),
        .bus_addr  (bus_addr),
        .bus_dout  (bus_dout),
        .bus_rd    (bus_rd),
        .bus_we    (bus_we),
        .bus_stb   (bus_stb),
        .cs_vdc    (cs_vdc),
        .cs_vce    (cs_vce),
        .cs_psg    (),
        .ext_din   (ext_din),
        .irq1      (vdc_irq),
        .ce_7m     (),
        .cpu_en    (),
        .sync      (),
        .speed_hi  (speed_hi),
        .dbg_pc    (pc),
        .dbg_a     (reg_a),
        .dbg_x     (),
        .dbg_y     (),
        .dbg_s     (),
        .dbg_p     (reg_p),
        .dbg_ir    (),
        .dbg_mpr   (),
        .io_out    (),
        .dbg_port0 (port0),
        .dbg_port1 (port1)
    );

    //read data from the video chips
    always_comb begin
        if (cs_vdc)
            ext_din = vdc_dout;
        else if (cs_vce)
            ext_din = vce_dout;
        else
            ext_din = 8'hFF;
    end

    //vdc, draws the background and sprites
    logic       dot_en, hsync_n, vsync_n;
    logic [8:0] vdc_pixel;

    tg16_vdc vdc (
        .clk     (clk_cpu),
        .reset   (cpu_reset),
        .cs      (cs_vdc),
        .rd      (bus_rd),
        .we      (bus_we),
        .stb     (bus_stb),
        .addr    (bus_addr[1:0]),
        .din     (bus_dout),
        .dout    (vdc_dout),
        .irq     (vdc_irq),
        .dot_en  (dot_en),
        .hsync_n (hsync_n),
        .vsync_n (vsync_n),
        .pixel   (vdc_pixel)
    );

    //vce, colors and the frame buffer writes
    logic        fb_we;
    logic [16:0] fb_waddr, fb_raddr;
    logic [7:0]  fb_rline;
    logic [1:0]  fb_wmode, fb_rmode;
    logic [8:0]  fb_wdata, fb_rdata;

    tg16_vce vce (
        .clk     (clk_cpu),
        .reset   (cpu_reset),
        .cs      (cs_vce),
        .rd      (bus_rd),
        .we      (bus_we),
        .stb     (bus_stb),
        .addr    (bus_addr[2:0]),
        .din     (bus_dout),
        .dout    (vce_dout),
        .dot_en  (dot_en),
        .hsync_n (hsync_n),
        .vsync_n (vsync_n),
        .vdc_pixel (vdc_pixel),
        .fb_we   (fb_we),
        .fb_addr (fb_waddr),
        .fb_data (fb_wdata),
        .fb_mode (fb_wmode)
    );

    //frame buffer, written on clk_cpu and read on clk_pix
    framebuffer fb (
        .wclk  (clk_cpu),
        .we    (fb_we),
        .waddr (fb_waddr),
        .wdata (fb_wdata),
        .wmode (fb_wmode),
        .rclk  (clk_pix),
        .raddr (fb_raddr),
        .rdata (fb_rdata),
        .rline (fb_rline),
        .rmode (fb_rmode)
    );

    //hdmi scan out
    logic [3:0] red, green, blue;
    logic       hsync, vsync, vde;

    hdmi_scan scan (
        .clk     (clk_pix),
        .reset   (pix_reset),
        .fb_addr (fb_raddr),
        .fb_data (fb_rdata),
        .fb_line (fb_rline),
        .fb_mode (fb_rmode),
        .red     (red),
        .green   (green),
        .blue    (blue),
        .hsync   (hsync),
        .vsync   (vsync),
        .vde     (vde)
    );

    //vga to hdmi ip from the labs
    hdmi_tx_0 vga_to_hdmi (
        .pix_clk        (clk_pix),
        .pix_clkx5      (clk_pix5),
        .pix_clk_locked (locked),
        .rst            (pix_reset),
        .red            (red),
        .green          (green),
        .blue           (blue),
        .hsync          (hsync),
        .vsync          (vsync),
        .vde            (vde),
        .aux0_din       (4'b0),
        .aux1_din       (4'b0),
        .aux2_din       (4'b0),
        .ade            (1'b0),
        .TMDS_CLK_P     (hdmi_tmds_clk_p),
        .TMDS_CLK_N     (hdmi_tmds_clk_n),
        .TMDS_DATA_P    (hdmi_tmds_data_p),
        .TMDS_DATA_N    (hdmi_tmds_data_n)
    );

    //what hex B shows
    logic [15:0] hex_b_value;

    always_comb begin
        if (sw_sync[1])
            hex_b_value = {reg_a, reg_p};    //A and the flags
        else
            hex_b_value = {port1, port0};    //debug ports
    end

    hex_driver hex_a (
        .clk      (clk_cpu),
        .reset    (cpu_reset),
        .in       ({pc[15:12], pc[11:8], pc[7:4], pc[3:0]}),
        .hex_seg  (hex_segA),
        .hex_grid (hex_gridA)
    );

    hex_driver hex_b (
        .clk      (clk_cpu),
        .reset    (cpu_reset),
        .in       ({hex_b_value[15:12], hex_b_value[11:8], hex_b_value[7:4], hex_b_value[3:0]}),
        .hex_seg  (hex_segB),
        .hex_grid (hex_gridB)
    );

    //irq1 is too short to see so flip the led on each one
    logic irq_d;                             //irq last clock
    logic irq_led;

    always_ff @(posedge clk_cpu) begin
        if (cpu_reset) begin
            irq_d   <= 1'b0;
            irq_led <= 1'b0;
        end
        else begin
            irq_d <= vdc_irq;
            if (vdc_irq && !irq_d)
                irq_led <= ~irq_led;         //flip on the rising edge
        end
    end

    //leds
    assign LED[7:0]  = keycode0_gpio[7:0];   //joypad byte
    assign LED[11:8] = 4'b0000;              //not used
    assign LED[12]   = irq_led;              //video interrupts
    assign LED[13]   = ~sw_sync[0];          //cpu running
    assign LED[14]   = speed_hi;             //fast mode
    assign LED[15]   = locked;               //clocks locked

endmodule
