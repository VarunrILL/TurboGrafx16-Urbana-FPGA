`timescale 1ns / 1ps

//stand in for the mig user port in simulation, not for synthesis
//the card image is mem (a game file) or a made up pattern, a read of word address A returns
//bytes 2A+8 to 2A+15 first, then bytes 2A to 2A+7 with app_rd_data_end
//this is what sdcard_init leaves in the real ddr3
module mig_ui_model #(
    parameter        INIT_FILE = "",       //empty = a made up pattern in all 8 MB
    parameter int    INIT_SLOT = 0,
    parameter int    INIT_KB   = 1024,     //file size, mirrored to fill the 1 MB slot
    parameter int    LATENCY   = 30        //ui_clk cycles from command to first beat
) (
    output logic        ui_clk,
    output logic        ui_clk_sync_rst,
    output logic        init_calib_complete,

    input  logic [26:0] app_addr,
    input  logic [2:0]  app_cmd,
    input  logic        app_en,
    output logic        app_rdy,
    output logic [63:0] app_rd_data,
    output logic        app_rd_data_valid,
    output logic        app_rd_data_end,

    output int          reads
);

    localparam int MEM_BYTES = 8 * 1024 * 1024;

    logic [7:0] mem [0:MEM_BYTES-1];

    //made up contents, slot number mixed in so every slot is different
    function automatic logic [7:0] pattern(input int a);
        int x;
        x = a * 7 + (a >> 8) * 13 + (a >> 16) * 101 + (a >> 20) * 59;
        return x[7:0] ^ a[15:8];
    endfunction

    //what the card holds at byte a
    function automatic logic [7:0] card(input int a);
        if (INIT_FILE == "")
            return pattern(a);
        return mem[a];
    endfunction

    initial begin
        int base, size;
        base = INIT_SLOT * 1024 * 1024;
        size = INIT_KB * 1024;
        if (INIT_FILE != "") begin
            $readmemh(INIT_FILE, mem, base, base + size - 1);
            for (int i = size; i < 1024 * 1024; i++)
                mem[base + i] = mem[base + (i % size)];
        end
    end

    //162.5 MHz
    initial ui_clk = 1'b0;
    always #3.077 ui_clk = ~ui_clk;

    initial begin
        ui_clk_sync_rst     = 1'b1;
        init_calib_complete = 1'b0;
        repeat (20) @(posedge ui_clk);
        ui_clk_sync_rst <= 1'b0;
        repeat (50) @(posedge ui_clk);
        init_calib_complete <= 1'b1;
    end

    //app_rdy drops now and then, like refresh does on the real one
    int rnd = 1;
    always_ff @(posedge ui_clk) begin
        rnd     <= rnd * 1103515245 + 12345;
        app_rdy <= init_calib_complete && (rnd[20:17] != 4'd0);
    end

    //read queue, one entry per accepted command
    int q_addr [$];
    int q_time [$];
    int now = 0;
    int beat = 0;
    int cur;

    always @(posedge ui_clk) begin
        now <= now + 1;
        app_rd_data_valid <= 1'b0;
        app_rd_data_end   <= 1'b0;

        if (app_en && app_rdy && app_cmd == 3'b001) begin
            q_addr.push_back(int'(app_addr & 27'h7FFFFF8) * 2);
            q_time.push_back(now + LATENCY);
            reads <= reads + 1;
        end

        if (q_addr.size() > 0 && now >= q_time[0]) begin
            cur = q_addr[0];
            app_rd_data_valid <= 1'b1;
            if (beat == 0) begin
                for (int b = 0; b < 8; b++)
                    app_rd_data[b*8 +: 8] <= card((cur + 8 + b) % MEM_BYTES);
                beat <= 1;
            end
            else begin
                for (int b = 0; b < 8; b++)
                    app_rd_data[b*8 +: 8] <= card((cur + b) % MEM_BYTES);
                app_rd_data_end <= 1'b1;
                beat <= 0;
                void'(q_addr.pop_front());
                void'(q_time.pop_front());
            end
        end
    end

    initial reads = 0;

endmodule
