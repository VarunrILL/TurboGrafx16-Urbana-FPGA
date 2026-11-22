`timescale 1ns / 1ps

//tg16 game top
//top level for the full console on the urbana board
//at power on the sd card loader copies 8 MB from the sd card into ddr3
//that is 8 game slots of 1 MB each
//the cpu reads its rom through the rom cache
//SW[4:2] picks the game slot when the console is reset

module tg16_game_top (
    input  logic        Clk,                 //100 MHz board clock
    input  logic        reset_rtl_0,         //BTN0 reset
    input  logic        btn_vol_down,        //BTN1 volume down
    input  logic        btn_vol_up,          //BTN2 volume up

    //usb keyboard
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
    output logic [15:0] LED,

    //ddr3
    input  logic        sys_clk_p,
    input  logic        sys_clk_n,
    output logic [12:0] ddr3_addr,
    output logic [2:0]  ddr3_ba,
    output logic        ddr3_cas_n,
    output logic [0:0]  ddr3_ck_n,
    output logic [0:0]  ddr3_ck_p,
    output logic [0:0]  ddr3_cke,
    output logic [1:0]  ddr3_dm,
    inout  wire  [15:0] ddr3_dq,
    inout  wire  [1:0]  ddr3_dqs_n,
    inout  wire  [1:0]  ddr3_dqs_p,
    output logic [0:0]  ddr3_odt,
    output logic        ddr3_ras_n,
    output logic        ddr3_reset_n,
    output logic        ddr3_we_n,

    //sd card
    output logic        sd_sclk,
    output logic        sd_mosi,
    output logic        sd_cs,
    input  logic        sd_miso,

    //audio jack, one pin per side
    output logic        spk_l,
    output logic        spk_r
);

    logic reset_ah;                          //reset, active high
    logic clk_cpu;                           //43 MHz console clock
    logic clk_pix;                           //25 MHz hdmi pixel clock
    logic clk_pix5;                          //125 MHz hdmi bit clock
    logic clk_ref;                           //200 MHz for the mig
    logic locked;                            //clocks are stable
    logic [31:0] keycode0_gpio;              //joypad byte from the microblaze
    logic [31:0] keycode1_gpio;              //not used

    assign reset_ah = reset_rtl_0;           //button is already active high

    //microblaze block design
    //usb keyboard and all the clocks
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
        .clk_pix5                 (clk_pix5),
        .clk_ref                  (clk_ref)
    );

    //ddr3 signals, all on ui_clk
    logic        ui_clk;                     //mig user clock
    logic        ui_rst;                     //mig user reset
    logic        calib_done;                 //ddr3 is ready
    logic [26:0] app_addr, ld_addr;          //mig address, loader address
    logic [2:0]  app_cmd, ld_cmd;            //mig command, loader command
    logic        app_en, ld_en;              //command valid
    logic        app_rdy;                    //mig took the command
    logic [63:0] app_rd_data;                //read data
    logic [63:0] app_wdf_data;               //write data
    logic        app_rd_data_end;
    logic        app_rd_data_valid;
    logic        app_wdf_end;
    logic        app_wdf_wren;
    logic        app_wdf_rdy;
    logic        ram_init_done;              //loader finished
    logic        ram_init_error;             //loader had an sd error

    //ddr3 controller
    //clk_ref is the 200 MHz clock from the clock wizard
    mig_7series_0 u_mig (
        .ddr3_addr           (ddr3_addr),
        .ddr3_ba             (ddr3_ba),
        .ddr3_cas_n          (ddr3_cas_n),
        .ddr3_ck_n           (ddr3_ck_n),
        .ddr3_ck_p           (ddr3_ck_p),
        .ddr3_cke            (ddr3_cke),
        .ddr3_ras_n          (ddr3_ras_n),
        .ddr3_we_n           (ddr3_we_n),
        .ddr3_dq             (ddr3_dq),
        .ddr3_dqs_n          (ddr3_dqs_n),
        .ddr3_dqs_p          (ddr3_dqs_p),
        .ddr3_reset_n        (ddr3_reset_n),
        .init_calib_complete (calib_done),
        .ddr3_dm             (ddr3_dm),
        .ddr3_odt            (ddr3_odt),
        .app_addr            (app_addr),
        .app_cmd             (app_cmd),
        .app_en              (app_en),
        .app_wdf_data        (app_wdf_data),
        .app_wdf_end         (app_wdf_end),
        .app_wdf_wren        (app_wdf_wren),
        .app_rd_data         (app_rd_data),
        .app_rd_data_end     (app_rd_data_end),
        .app_rd_data_valid   (app_rd_data_valid),
        .app_rdy             (app_rdy),
        .app_wdf_rdy         (app_wdf_rdy),
        .app_sr_req          (1'b0),
        .app_ref_req         (1'b0),
        .app_zq_req          (1'b0),
        .app_sr_active       (),
        .app_ref_ack         (),
        .app_zq_ack          (),
        .ui_clk              (ui_clk),
        .ui_clk_sync_rst     (ui_rst),
        .app_wdf_mask        (8'h00),
        .sys_clk_p           (sys_clk_p),
        .sys_clk_n           (sys_clk_n),
        .clk_ref_i           (clk_ref),
        .device_temp         (),
        .sys_rst             (~locked)       //hold the mig until the clocks lock
    );

    //loader watchdog
    //if nothing is written to ddr3 for 3 s or the sd card has an error, start over
    //only restart between writes so the mig never gets half a write
    //3 s is long enough for the card to start up
    localparam LOAD_TIMEOUT = 32'd487_500_000;   //3 s of ui_clk

    logic [31:0] ld_timer;                   //time since the last write
    logic        ld_restart;                 //pulse that restarts the loader
    logic [3:0]  ld_tries;                   //how many restarts

    always_ff @(posedge ui_clk) begin
        if (ui_rst || !calib_done) begin
            ld_timer   <= 32'd0;
            ld_restart <= 1'b0;
            ld_tries   <= 4'd0;
        end
        else begin
            ld_restart <= 1'b0;
            if (ram_init_done || ld_restart || (ld_en && app_rdy)) begin
                ld_timer <= 32'd0;                       //done or progress, clear the timer
            end
            else if ((ram_init_error || ld_timer == LOAD_TIMEOUT) && !ld_en && !app_wdf_wren) begin
                ld_restart <= 1'b1;                      //stuck, restart it
                ld_timer   <= 32'd0;
                if (ld_tries != 4'hF)
                    ld_tries <= ld_tries + 4'd1;         //count the restart
            end
            else if (ld_timer != LOAD_TIMEOUT) begin
                ld_timer <= ld_timer + 32'd1;            //keep counting
            end
        end
    end

    //sd card loader
    //copies 8 MB which is slots 0 to 7
    sdcard_init #(
        .MAX_RAM_ADDRESS (27'h0400000),
        .SDHC            (1'b1)
    ) u_loader (
        .clk            (ui_clk),
        .reset          (~calib_done | ld_restart),
        .ram_address    (ld_addr),
        .ram_cmd        (ld_cmd),
        .ram_en         (ld_en),
        .ram_rdy        (app_rdy),
        .ram_wdf_data   (app_wdf_data),
        .ram_wdf_wren   (app_wdf_wren),
        .ram_wdf_rdy    (app_wdf_rdy),
        .ram_wdf_end    (app_wdf_end),
        .ram_init_error (ram_init_error),
        .ram_init_done  (ram_init_done),
        .cs_bo          (sd_cs),
        .sclk_o         (sd_sclk),
        .mosi_o         (sd_mosi),
        .miso_i         (sd_miso)
    );

    //cache to ddr3 handshake
    logic         line_req;                  //cache wants a line
    logic         line_ack;                  //line is ready
    logic [18:0]  req_line;                  //which line
    logic [127:0] line_data;                 //the 16 bytes

    //reads rom lines out of ddr3 after the loader is done
    ddr3_rom_port u_port (
        .clk               (ui_clk),
        .reset             (ui_rst),
        .init_done         (ram_init_done),
        .ld_addr           (ld_addr),
        .ld_cmd            (ld_cmd),
        .ld_en             (ld_en),
        .app_addr          (app_addr),
        .app_cmd           (app_cmd),
        .app_en            (app_en),
        .app_rdy           (app_rdy),
        .app_rd_data       (app_rd_data),
        .app_rd_data_valid (app_rd_data_valid),
        .app_rd_data_end   (app_rd_data_end),
        .req               (line_req),
        .req_line          (req_line),
        .ack               (line_ack),
        .line_data         (line_data)
    );

    //console reset
    //held while the button is down, the clocks are not locked, or the games are not loaded
    logic [7:0] rst_pipe = 8'hFF;            //starts in reset
    logic       cpu_reset;
    logic       loaded;                      //games are in ddr3

    cdc_sync #(.WIDTH(1)) u_sync_load (.clk(clk_cpu), .d(ram_init_done), .q(loaded));

    always_ff @(posedge clk_cpu) begin
        rst_pipe <= {rst_pipe[6:0], (reset_ah | ~locked | ~loaded)};   //shift in the reset
    end

    assign cpu_reset = rst_pipe[7];          //reset stays on for 8 clocks after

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

    assign pad = pad_usb | pad_sw;           //either one presses the button

    //game slot
    //only changes while the console is in reset
    logic [2:0] slot_sw;
    logic [2:0] slot;

    cdc_sync #(.WIDTH(3)) u_sync_slot (.clk(clk_cpu), .d(SW[4:2]), .q(slot_sw));

    always_ff @(posedge clk_cpu) begin
        if (cpu_reset)
            slot <= slot_sw;
    end

    //cpu bus signals
    logic [20:0] bus_addr;
    logic [7:0]  bus_dout;
    logic [7:0]  ext_din;                    //data from the video chips
    logic [7:0]  vce_dout;
    logic [7:0]  vdc_dout;
    logic        bus_rd, bus_we, bus_stb;
    logic        cs_vce, cs_vdc, cs_psg, cs_rom;
    logic        vdc_irq;
    logic        rom_rdy;
    logic [7:0]  rom_din;
    logic [15:0] pc;
    logic        dot_en, hsync_n, vsync_n;
    logic [7:0]  reg_a, reg_p;
    logic        speed_hi;

    //cpu, ram and joypad
    //rom is outside so EXT_ROM is 1
    tg16_cpu_system #(
        .ROM_ADDR_W (20),
        .CLK_DIV    (6),
        .EXT_ROM    (1'b1)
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
        .cs_psg    (cs_psg),
        .ext_din   (ext_din),
        .irq1      (vdc_irq),
        .ce_7m     (),
        .cs_rom    (cs_rom),
        .rom_din   (rom_din),
        .rom_rdy   (rom_rdy),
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
        .dbg_port0 (),
        .dbg_port1 ()
    );

    //sound
    logic signed [15:0] psg_l, psg_r;        //samples from the psg
    logic               mute;                //SW6 up mutes

    tg16_psg u_psg (
        .clk   (clk_cpu),
        .reset (cpu_reset),
        .cs    (cs_psg),
        .we    (bus_we),
        .stb   (bus_stb),
        .addr  (bus_addr[3:0]),
        .din   (bus_dout),
        .left  (psg_l),
        .right (psg_r)
    );

    cdc_sync #(.WIDTH(1)) u_sync_mute (.clk(clk_cpu), .d(SW[6]), .q(mute));

    //volume buttons
    //BTN1 is down and BTN2 is up, 8 levels
    //the buttons are only checked every 2^19 clocks (12 ms) so bouncing counts once
    logic [1:0]  btn_s;                      //buttons after the synchronizer
    logic [1:0]  btn_q;                      //buttons at the last check
    logic [1:0]  btn_prev;                   //buttons at the check before that
    logic [18:0] btn_timer;                  //12 ms timer
    logic [2:0]  vol;                        //volume level
    logic [26:0] vol_show;                   //counts down 2 s of showing the level

    cdc_sync #(.WIDTH(2)) u_sync_btn (.clk(clk_cpu), .d({btn_vol_up, btn_vol_down}), .q(btn_s));

    always_ff @(posedge clk_cpu) begin
        if (!locked) begin
            btn_timer <= 19'd0;
            btn_q     <= 2'b00;
            btn_prev  <= 2'b00;
            vol       <= 3'd4;               //start at level 4
            vol_show  <= 27'd0;
        end
        else begin
            btn_timer <= btn_timer + 19'd1;

            //look at the buttons when the timer wraps
            if (btn_timer == 19'd0) begin
                btn_prev <= btn_q;
                btn_q    <= btn_s;
            end

            //one clock later check for a new press
            if (btn_timer == 19'd1) begin
                if (btn_q[0] && !btn_prev[0] && vol != 3'd0) begin
                    vol      <= vol - 3'd1;          //quieter
                    vol_show <= 27'd87_000_000;      //show it for 2 s
                end
                else if (btn_q[1] && !btn_prev[1] && vol != 3'd7) begin
                    vol      <= vol + 3'd1;          //louder
                    vol_show <= 27'd87_000_000;
                end
                else if (btn_q[0] && !btn_prev[0]) begin
                    vol_show <= 27'd87_000_000;      //already at 0, just show it
                end
                else if (btn_q[1] && !btn_prev[1]) begin
                    vol_show <= 27'd87_000_000;      //already at 7, just show it
                end
            end

            //count the 2 s down
            if (vol_show != 27'd0 && btn_timer != 19'd1)
                vol_show <= vol_show - 27'd1;
        end
    end

    //left audio pin
    psg_dac u_dac_l (
        .clk    (clk_cpu),
        .reset  (cpu_reset),
        .sample (psg_l),
        .mute   (mute),
        .vol    (vol),
        .out    (spk_l)
    );

    //right audio pin
    psg_dac u_dac_r (
        .clk    (clk_cpu),
        .reset  (cpu_reset),
        .sample (psg_r),
        .mute   (mute),
        .vol    (vol),
        .out    (spk_r)
    );

    //rom cache
    logic [11:0] miss_frame;                 //cache misses last frame

    rom_cache u_cache (
        .clk        (clk_cpu),
        .reset      (cpu_reset),
        .addr       (bus_addr[19:0]),
        .rd         (bus_rd),
        .cs         (cs_rom),
        .dout       (rom_din),
        .rdy        (rom_rdy),
        .slot       (slot),
        .req        (line_req),
        .req_line   (req_line),
        .ack        (line_ack),
        .line_data  (line_data),
        .frame      (~vsync_n),
        .miss_frame (miss_frame),
        .miss       ()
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

    //vdc, the video chip that draws the background and sprites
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

    //vce, the color chip, it writes the frame buffer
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

    //frame buffer
    //written on clk_cpu and read on clk_pix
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

    //debug with SW5 up
    //hex A is the reset vector the loader wrote into ddr3 for slot 0
    //hex B is the reset vector the cpu read back
    //both should be the game's vector, E000 for bomberman
    //dEAd on hex A means the loader never wrote that line
    logic        vec_grab;                   //next write is the vector line
    logic [15:0] vec_wr;                     //vector the loader wrote
    logic [15:0] vec_wr_s;                   //same thing on clk_cpu
    logic [15:0] vec_rd;                     //vector the cpu read
    logic [15:0] hex_a_value;
    logic [15:0] hex_b_value;
    logic        dbg_sw;                     //SW5

    always_ff @(posedge ui_clk) begin
        if (ui_rst) begin
            vec_grab <= 1'b0;
            vec_wr   <= 16'hDEAD;
        end
        else begin
            //rom line $1FF0 of slot 0 is ddr3 word $FF8
            //its first write has bytes $1FF8 to $1FFF
            if (!ram_init_done && ld_en && app_rdy && ld_cmd == 3'b000 && ld_addr == 27'h0000FF8)
                vec_grab <= 1'b1;
            if (vec_grab && app_wdf_wren && app_wdf_rdy) begin
                vec_wr   <= app_wdf_data[63:48];     //bytes $1FFE and $1FFF
                vec_grab <= 1'b0;
            end
        end
    end

    cdc_sync #(.WIDTH(16)) u_sync_vec (.clk(clk_cpu), .d(vec_wr), .q(vec_wr_s));
    cdc_sync #(.WIDTH(1))  u_sync_dbg (.clk(clk_cpu), .d(SW[5]), .q(dbg_sw));

    //catch the cpu reading $1FFE and $1FFF
    always_ff @(posedge clk_cpu) begin
        if (bus_stb && bus_rd && cs_rom && bus_addr[19:1] == 19'h00FFF) begin
            if (bus_addr[0])
                vec_rd[15:8] <= rom_din;     //high byte
            else
                vec_rd[7:0]  <= rom_din;     //low byte
        end
    end

    //while loading
    //hex A counts up to 8000 as the 8 MB come in
    //left digit of hex B is the number of restarts
    logic [15:0] ld_prog;
    logic [15:0] ld_prog_s;
    logic [3:0]  ld_tries_s;

    assign ld_prog = ram_init_done ? 16'h8000 : ld_addr[22:7];
    cdc_sync #(.WIDTH(16)) u_sync_prog  (.clk(clk_cpu), .d(ld_prog), .q(ld_prog_s));
    cdc_sync #(.WIDTH(4))  u_sync_tries (.clk(clk_cpu), .d(ld_tries), .q(ld_tries_s));

    //what hex A shows
    always_comb begin
        if (!loaded)
            hex_a_value = ld_prog_s;             //load progress
        else if (dbg_sw)
            hex_a_value = vec_wr_s;              //debug vector
        else
            hex_a_value = pc;                    //program counter
    end

    //what hex B shows
    always_comb begin
        if (!loaded)
            hex_b_value = {ld_tries_s, 12'h000};            //restart count
        else if (vol_show != 27'd0)
            hex_b_value = {13'd0, vol};                     //volume for 2 s
        else if (dbg_sw)
            hex_b_value = vec_rd;                           //debug vector
        else if (sw_sync[1])
            hex_b_value = {reg_a, reg_p};                   //A and the flags
        else
            hex_b_value = {1'b0, slot, miss_frame};         //slot and cache misses
    end

    hex_driver hex_a (
        .clk      (clk_cpu),
        .reset    (~locked),
        .in       ({hex_a_value[15:12], hex_a_value[11:8], hex_a_value[7:4], hex_a_value[3:0]}),
        .hex_seg  (hex_segA),
        .hex_grid (hex_gridA)
    );

    hex_driver hex_b (
        .clk      (clk_cpu),
        .reset    (~locked),
        .in       ({hex_b_value[15:12], hex_b_value[11:8], hex_b_value[7:4], hex_b_value[3:0]}),
        .hex_seg  (hex_segB),
        .hex_grid (hex_gridB)
    );

    //irq1 is too short to see on an led so flip the led on each one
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
    assign LED[8]    = (ld_tries != 4'd0);   //loader had to restart
    assign LED[9]    = ram_init_error;       //sd card error
    assign LED[10]   = ram_init_done;        //games loaded
    assign LED[11]   = calib_done;           //ddr3 ready
    assign LED[12]   = irq_led;              //video interrupts happening
    assign LED[13]   = ~sw_sync[0];          //cpu running
    assign LED[14]   = speed_hi;             //cpu in fast mode
    assign LED[15]   = locked;               //clocks locked

endmodule
