`timescale 1ns / 1ps

//runs a rom with the psg and writes the sound to psg_out.txt, one "left right" line per sample
//turn it into a wav with:   python tools/txt_to_wav.py psg_out.txt psg_out.wav
//(simulators cannot all write raw bytes, so the file is text)
//psg_test.mem by default, for a game set ROM_FILE to its 1 MB .mem and ROM_ADDR_W to 20
//the rate is the psg clock / 81 = 44192 Hz, every sample is the average of 81 psg samples
module tb_psg_wav #(
    parameter        ROM_FILE   = "psg_test.mem",
    parameter int    ROM_ADDR_W = 13,
    parameter int    MS         = 4200,
    parameter        OUT_FILE   = "psg_out.txt"
);

    logic clk = 1'b0;
    always #11.64 clk = ~clk;

    logic        reset = 1'b1;

    logic [20:0] bus_addr;
    logic [7:0]  bus_dout, ext_din, vce_dout, vdc_dout;
    logic        bus_rd, bus_we, bus_stb, cs_vce, cs_vdc, cs_psg, vdc_irq;
    logic [7:0]  port0;
    logic [15:0] pc;

    logic        dot_en, hsync_n, vsync_n;
    logic [8:0]  vdc_pixel;

    logic signed [15:0] psg_l, psg_r;

    tg16_cpu_system #(
        .ROM_FILE   (ROM_FILE),
        .ROM_ADDR_W (ROM_ADDR_W),
        .CLK_DIV    (6)
    ) sys (
        .clk       (clk),
        .reset     (reset),
        .run       (1'b1),
        .pad       (8'h00),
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
        .cs_rom    (),
        .rom_din   (8'hFF),
        .rom_rdy   (1'b1),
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
        .dbg_port0 (port0),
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
        .fb_we     (),
        .fb_addr   (),
        .fb_data   (),
        .fb_mode   ()
    );

    tg16_psg psg (
        .clk   (clk),
        .reset (reset),
        .cs    (cs_psg),
        .we    (bus_we),
        .stb   (bus_stb),
        .addr  (bus_addr[3:0]),
        .din   (bus_dout),
        .left  (psg_l),
        .right (psg_r)
    );

    //wav file
    localparam int RATE    = 44192;
    localparam int SAMPLES = MS * (RATE / 1000);

    int fd;

    int sum_l = 0, sum_r = 0, n = 0, written = 0;
    logic [15:0] avg_l, avg_r;
    int peak = 0;
    logic [7:0] part = 8'd0;

    initial begin
        fd = $fopen(OUT_FILE, "w");
        $fdisplay(fd, "%0d", RATE);
        repeat (20) @(posedge clk);
        reset = 0;
    end

    //add up 81 psg samples, then write their average
    always @(posedge clk) begin
        if (!reset && psg.psg_ce && written < SAMPLES) begin
            sum_l = sum_l + psg_l;
            sum_r = sum_r + psg_r;
            n = n + 1;
            if (n == 81) begin
                avg_l = 16'(sum_l / 81);
                avg_r = 16'(sum_r / 81);
                $fdisplay(fd, "%0d %0d", $signed(avg_l), $signed(avg_r));
                if (sum_l / 81 > peak)  peak = sum_l / 81;
                if (-sum_l / 81 > peak) peak = -sum_l / 81;
                sum_l = 0;
                sum_r = 0;
                n = 0;
                written = written + 1;
                if (written == SAMPLES) begin
                    $fclose(fd);
                    $display("DONE: %0d ms of sound in %s, %0d Hz stereo, loudest sample %0d", MS, OUT_FILE, RATE, peak);
                    $finish;
                end
            end
        end
    end

    //say when the test rom moves on to its next part
    always @(posedge clk) begin
        if (port0 != part) begin
            part = port0;
            $display("[%0d ms] part %0d", written / (RATE / 1000), part);
        end
    end

endmodule
