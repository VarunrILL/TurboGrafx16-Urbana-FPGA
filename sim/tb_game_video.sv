`timescale 1ns / 1ps

//runs a 1 MB game image and saves the frame buffer as a picture every few frames
//the pictures are frame_030.ppm, frame_060.ppm ... in the simulation folder
module tb_game_video #(
    parameter        ROM_FILE   = "bomberman.mem",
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

    logic        dot_en, hsync_n, vsync_n;
    logic [8:0]  vdc_pixel;

    logic        fb_we;
    logic [16:0] fb_waddr;
    logic [1:0]  fb_wmode;
    logic [8:0]  fb_wdata;

    tg16_cpu_system #(
        .ROM_FILE   (ROM_FILE),
        .ROM_ADDR_W (20),
        .CLK_DIV    (6)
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
        $display("frame %0d saved as %s, dot clock %0s, pc %04h, vdc cr %04h, bxr %0d, byr %0d",
                 n, name, vce.dot_mode == 0 ? "5.37" : vce.dot_mode == 1 ? "7.16" : "10.74", pc, vdc.regs.cr, vdc.regs.bxr, vdc.regs.byr);
    endtask

    int frame = 0;

    initial begin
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
        $finish;
    end

endmodule
