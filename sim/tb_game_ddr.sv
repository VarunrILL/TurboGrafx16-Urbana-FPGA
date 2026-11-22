`timescale 1ns / 1ps

//tb_game_video with the rom coming out of ddr3 (mig_ui_model) through rom_cache
//saves the same frame_030.ppm, frame_060.ppm ... and prints the cache hit rate
//ROM_KB is the size of the .mem file, smaller games are mirrored to 1 MB
module tb_game_ddr #(
    parameter        ROM_FILE   = "bomberman.mem",
    parameter int    ROM_KB     = 1024,
    parameter int    SLOT       = 0,
    parameter int    FRAMES     = 300,
    parameter int    SAVE_EVERY = 30,
    parameter int    RUN_FROM   = 150,
    parameter int    RUN_TO     = 155
);

    logic clk = 1'b0;
    always #11.64 clk = ~clk;

    logic        reset = 1'b1;
    logic [7:0]  pad = 8'h00;

    logic [20:0] bus_addr;
    logic [7:0]  bus_dout, ext_din, vce_dout, vdc_dout;
    logic        bus_rd, bus_we, bus_stb, cs_vce, cs_vdc, vdc_irq;
    logic [15:0] pc;
    logic        cs_rom, rom_rdy, miss;
    logic [7:0]  rom_din;

    logic        dot_en, hsync_n, vsync_n;
    logic [8:0]  vdc_pixel;

    logic        fb_we;
    logic [16:0] fb_waddr;
    logic [1:0]  fb_wmode;
    logic [8:0]  fb_wdata;

    tg16_cpu_system #(
        .ROM_ADDR_W (20),
        .CLK_DIV    (6),
        .EXT_ROM    (1'b1)
    ) sys (
        .clk       (clk),
        .reset     (reset),
        .run       (1'b1),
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
        .cs_rom    (cs_rom),
        .rom_din   (rom_din),
        .rom_rdy   (rom_rdy),
        .cpu_en    (),
        .sync      (),
        .speed_hi  (),
        .dbg_pc    (pc),
        .dbg_a     (),
        .dbg_x     (),
        .dbg_y     (),
        .dbg_s     (),
        .dbg_p     (),
        .dbg_ir    (),
        .dbg_mpr   (),
        .io_out    (),
        .dbg_port0 (),
        .dbg_port1 ()
    );

    assign ext_din = cs_vdc ? vdc_dout : cs_vce ? vce_dout : 8'hFF;

    //rom through the cache and the ddr3 model
    logic         req, ack;
    logic [18:0]  req_line;
    logic [127:0] line_data;
    logic [11:0]  miss_frame;

    logic         ui_clk, ui_rst, calib;
    logic [26:0]  app_addr;
    logic [2:0]   app_cmd;
    logic         app_en, app_rdy;
    logic [63:0]  app_rd_data;
    logic         app_rd_data_valid, app_rd_data_end;

    rom_cache cache (
        .clk        (clk),
        .reset      (reset),
        .addr       (bus_addr[19:0]),
        .rd         (bus_rd),
        .cs         (cs_rom),
        .dout       (rom_din),
        .rdy        (rom_rdy),
        .slot       (3'(SLOT)),
        .req        (req),
        .req_line   (req_line),
        .ack        (ack),
        .line_data  (line_data),
        .frame      (~vsync_n),
        .miss_frame (miss_frame),
        .miss       (miss)
    );

    ddr3_rom_port port (
        .clk               (ui_clk),
        .reset             (ui_rst),
        .init_done         (calib),
        .ld_addr           (27'd0),
        .ld_cmd            (3'b000),
        .ld_en             (1'b0),
        .app_addr          (app_addr),
        .app_cmd           (app_cmd),
        .app_en            (app_en),
        .app_rdy           (app_rdy),
        .app_rd_data       (app_rd_data),
        .app_rd_data_valid (app_rd_data_valid),
        .app_rd_data_end   (app_rd_data_end),
        .req               (req),
        .req_line          (req_line),
        .ack               (ack),
        .line_data         (line_data)
    );

    mig_ui_model #(
        .INIT_FILE (ROM_FILE),
        .INIT_SLOT (SLOT),
        .INIT_KB   (ROM_KB)
    ) ddr (
        .ui_clk              (ui_clk),
        .ui_clk_sync_rst     (ui_rst),
        .init_calib_complete (calib),
        .app_addr            (app_addr),
        .app_cmd             (app_cmd),
        .app_en              (app_en),
        .app_rdy             (app_rdy),
        .app_rd_data         (app_rd_data),
        .app_rd_data_valid   (app_rd_data_valid),
        .app_rd_data_end     (app_rd_data_end),
        .reads               ()
    );

    //rom reads finished by the cpu, and how many of them missed
    int rom_reads = 0, misses = 0;
    always @(posedge clk) begin
        if (bus_stb && bus_rd && cs_rom) rom_reads++;
        if (miss) misses++;
    end

    tg16_vdc vdc (
        .clk     (clk),
        .reset   (reset),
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

    tg16_vce vce (
        .clk       (clk),
        .reset     (reset),
        .cs        (cs_vce),
        .rd        (bus_rd),
        .we        (bus_we),
        .stb       (bus_stb),
        .addr      (bus_addr[2:0]),
        .din       (bus_dout),
        .dout      (vce_dout),
        .dot_en    (dot_en),
        .hsync_n   (hsync_n),
        .vsync_n   (vsync_n),
        .vdc_pixel (vdc_pixel),
        .fb_we     (fb_we),
        .fb_addr   (fb_waddr),
        .fb_data   (fb_wdata),
        .fb_mode   (fb_wmode)
    );

    framebuffer fb (
        .wclk  (clk),
        .we    (fb_we),
        .waddr (fb_waddr),
        .wdata (fb_wdata),
        .wmode (fb_wmode),
        .rclk  (clk),
        .raddr (17'd0),
        .rdata (),
        .rline (8'd0),
        .rmode ()
    );

    //the picture as the hdmi output shows it, 512 x 480, colors are GGGRRRBBB
    //a line is 2 pixels per dot at 5.37 MHz, 1.5 at 7.16 MHz, 1 at 10.74 MHz
    task automatic save_ppm(input int n);
        int fd, d;
        string name;
        logic [8:0] c;
        name = $sformatf("frame_%03d.ppm", n);
        fd = $fopen(name, "w");
        $fdisplay(fd, "P3\n512 480\n7");
        for (int y = 0; y < 480; y++)
            for (int x = 0; x < 512; x++) begin
                case (fb.line_mode[y / 2])
                    2'd0:    d = x / 2;
                    2'd1:    d = (x * 2) / 3;
                    default: d = x;
                endcase
                c = fb.mem[{8'(y / 2), 9'(d)}];
                $fdisplay(fd, "%0d %0d %0d", c[5:3], c[8:6], c[2:0]);
            end
        $fclose(fd);
        $display("frame %0d saved as %s, dot clock %0s, pc %04h, vdc cr %04h, bxr %0d, byr %0d, misses last frame %0d",
                 n, name, vce.dot_mode == 0 ? "5.37" : vce.dot_mode == 1 ? "7.16" : "10.74", pc, vdc.regs.cr, vdc.regs.bxr, vdc.regs.byr, miss_frame);
    endtask

    int frame = 0;

    initial begin
        //like the board, the console waits for the ddr3
        wait (calib);
        repeat (20) @(posedge clk);
        reset = 0;

        while (frame < FRAMES) begin
            @(negedge vsync_n);
            frame++;

            //press RUN for a few frames to get past the title screen
            pad = (frame >= RUN_FROM && frame < RUN_TO) ? 8'h08 : 8'h00;

            if (frame % SAVE_EVERY == 0)
                save_ppm(frame);
        end

        $display("DONE: %0d frames, pictures every %0d frames", FRAMES, SAVE_EVERY);
        $display("cache: %0d rom reads, %0d misses, hit rate %0.2f %%",
                 rom_reads, misses, 100.0 * (rom_reads - misses) / rom_reads);
        $finish;
    end

endmodule
