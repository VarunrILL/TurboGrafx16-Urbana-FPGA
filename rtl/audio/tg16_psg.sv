`timescale 1ns / 1ps

//huc6280 psg, 6 channels
//registers at $0800 to $0809 (only addr[3:0] used), all write only
//runs on clk_cpu, the psg clock is clk_cpu / 12 (3.58 MHz on a real console)
//left and right come out as signed 16 bit samples, updated every psg clock
module tg16_psg (
    input  logic               clk,
    input  logic               reset,

    //cpu bus
    input  logic               cs,
    input  logic               we,
    input  logic               stb,
    input  logic [3:0]         addr,
    input  logic [7:0]         din,

    //sound out
    output logic signed [15:0] left,
    output logic signed [15:0] right
);

    //psg clock enable, 1 out of every 12 clocks
    logic [3:0] div;
    logic       psg_ce;

    always_ff @(posedge clk) begin
        if (reset)
            div <= 4'd0;
        else if (div == 4'd11)
            div <= 4'd0;
        else
            div <= div + 4'd1;
    end

    assign psg_ce = (div == 4'd11);

    //registers
    logic [2:0]  sel;
    logic [7:0]  main_bal;
    logic [7:0]  lfo_freq;
    logic [7:0]  lfo_ctrl;

    logic [11:0] freq      [0:5];
    logic [7:0]  ctrl      [0:5];
    logic [7:0]  bal       [0:5];
    logic [4:0]  dda       [0:5];
    logic [7:0]  noise_ctl [0:5];

    //waveforms, channel n uses wave[n*32] to wave[n*32+31]
    logic [4:0]  wave [0:191];

    //per channel play state
    logic [4:0]         idx   [0:5];
    logic signed [20:0] tick  [0:5];

    //noise for channels 4 and 5
    logic [17:0]        seed4, seed5;
    logic signed [11:0] ncnt4, ncnt5;

    logic wr;
    assign wr = cs && we && stb;

    //volume table, 1.5 dB per step, 31 = silent
    function automatic logic [8:0] vol_level(input logic [4:0] a);
        case (a)
            5'd0:  vol_level = 9'd341;
            5'd1:  vol_level = 9'd287;
            5'd2:  vol_level = 9'd241;
            5'd3:  vol_level = 9'd203;
            5'd4:  vol_level = 9'd171;
            5'd5:  vol_level = 9'd143;
            5'd6:  vol_level = 9'd121;
            5'd7:  vol_level = 9'd101;
            5'd8:  vol_level = 9'd85;
            5'd9:  vol_level = 9'd72;
            5'd10: vol_level = 9'd60;
            5'd11: vol_level = 9'd51;
            5'd12: vol_level = 9'd42;
            5'd13: vol_level = 9'd36;
            5'd14: vol_level = 9'd30;
            5'd15: vol_level = 9'd25;
            5'd16: vol_level = 9'd21;
            5'd17: vol_level = 9'd18;
            5'd18: vol_level = 9'd15;
            5'd19: vol_level = 9'd12;
            5'd20: vol_level = 9'd10;
            5'd21: vol_level = 9'd9;
            5'd22: vol_level = 9'd7;
            5'd23: vol_level = 9'd6;
            5'd24: vol_level = 9'd5;
            5'd25: vol_level = 9'd4;
            5'd26: vol_level = 9'd3;
            5'd27: vol_level = 9'd3;
            5'd28: vol_level = 9'd2;
            5'd29: vol_level = 9'd2;
            5'd30: vol_level = 9'd1;
            default: vol_level = 9'd0;
        endcase
    endfunction

    //4 bit balance to 0..31 (0 stays 0, n becomes 2n+1)
    function automatic logic [4:0] spread(input logic [3:0] n);
        if (n == 4'd0)
            spread = 5'd0;
        else
            spread = {n, 1'b1};
    endfunction

    //attenuation steps for one side, clamped at 31
    function automatic logic [4:0] atten(input logic [3:0] main_n, input logic [4:0] vol, input logic [3:0] bal_n);
        logic [6:0] sum;
        sum = 7'd93 - {2'd0, spread(main_n)} - {2'd0, vol} - {2'd0, spread(bal_n)};
        if (sum > 7'd31)
            atten = 5'd31;
        else
            atten = sum[4:0];
    endfunction

    //period with 0 meaning 4096
    function automatic logic signed [20:0] period(input logic [11:0] f);
        if (f == 12'd0)
            period = 21'sd4096;
        else
            period = $signed({9'd0, f});
    endfunction

    //lfo
    logic        lfo_on;
    logic [1:0]  lfo_mode;
    logic [4:0]  lfo_data;
    logic signed [20:0] lfo_add;
    logic signed [20:0] ch0_step;
    logic signed [20:0] ch1_step;

    assign lfo_mode = lfo_ctrl[1:0];
    assign lfo_on   = (lfo_mode != 2'd0);
    assign lfo_data = wave[{3'd1, 5'd0} + {3'd0, idx[1]}];

    //channel 1 sample, minus 16, shifted by 0, 2 or 4
    always_comb begin
        lfo_add = $signed({16'd0, lfo_data}) - 21'sd16;
        if (lfo_mode == 2'd2)
            lfo_add = lfo_add <<< 2;
        else if (lfo_mode == 2'd3)
            lfo_add = lfo_add <<< 4;
    end

    assign ch0_step = lfo_on ? period(freq[0]) + lfo_add : period(freq[0]);
    assign ch1_step = period(freq[1]) * $signed({13'd0, lfo_freq});

    //register writes and the play state
    always_ff @(posedge clk) begin
        if (reset) begin
            sel      <= 3'd0;
            main_bal <= 8'd0;
            lfo_freq <= 8'd0;
            lfo_ctrl <= 8'd0;
            seed4    <= 18'd1;
            seed5    <= 18'd1;
            ncnt4    <= 12'sd0;
            ncnt5    <= 12'sd0;
            for (int i = 0; i < 6; i++) begin
                freq[i]      <= 12'd0;
                ctrl[i]      <= 8'd0;
                bal[i]       <= 8'd0;
                dda[i]       <= 5'd0;
                noise_ctl[i] <= 8'd0;
                idx[i]       <= 5'd0;
                tick[i]      <= 21'sd0;
            end
        end
        else begin
            //play, one step per psg clock
            if (psg_ce) begin
                //channels 2 to 5, and 0 and 1 without the lfo
                for (int i = 0; i < 6; i++) begin
                    if (ctrl[i][7] && !ctrl[i][6] && !(i >= 4 && noise_ctl[i][7]) && !(lfo_on && i < 2)) begin
                        if (tick[i] <= 21'sd1) begin
                            tick[i] <= period(freq[i]);
                            idx[i]  <= idx[i] + 5'd1;
                        end
                        else begin
                            tick[i] <= tick[i] - 21'sd1;
                        end
                    end
                end

                //lfo: channel 0 pitch moved by channel 1, channel 1 runs slow
                if (lfo_on && ctrl[0][7] && !ctrl[0][6]) begin
                    if (tick[0] <= 21'sd1) begin
                        tick[0] <= ch0_step;
                        idx[0]  <= idx[0] + 5'd1;
                    end
                    else begin
                        tick[0] <= tick[0] - 21'sd1;
                    end

                    if (lfo_ctrl[7]) begin
                        idx[1] <= 5'd0;
                    end
                    else if (tick[1] <= 21'sd1) begin
                        tick[1] <= ch1_step;
                        idx[1]  <= idx[1] + 5'd1;
                    end
                    else begin
                        tick[1] <= tick[1] - 21'sd1;
                    end
                end

                //noise, shift every 64 * (31 - n) psg clocks
                if (ctrl[4][7] && noise_ctl[4][7]) begin
                    if (ncnt4 <= 12'sd1) begin
                        ncnt4 <= $signed({1'b0, ~noise_ctl[4][4:0], 6'd0});
                        seed4 <= {seed4[0] ^ seed4[1] ^ seed4[11] ^ seed4[12] ^ seed4[17], seed4[17:1]};
                    end
                    else begin
                        ncnt4 <= ncnt4 - 12'sd1;
                    end
                end

                if (ctrl[5][7] && noise_ctl[5][7]) begin
                    if (ncnt5 <= 12'sd1) begin
                        ncnt5 <= $signed({1'b0, ~noise_ctl[5][4:0], 6'd0});
                        seed5 <= {seed5[0] ^ seed5[1] ^ seed5[11] ^ seed5[12] ^ seed5[17], seed5[17:1]};
                    end
                    else begin
                        ncnt5 <= ncnt5 - 12'sd1;
                    end
                end
            end

            //cpu writes, these win over the play state
            if (wr) begin
                case (addr)
                    4'h0: sel      <= din[2:0];
                    4'h1: main_bal <= din;
                    4'h8: lfo_freq <= din;
                    4'h9: lfo_ctrl <= din;
                    default: ;
                endcase

                if (sel <= 3'd5) begin
                    case (addr)
                        4'h2: freq[sel][7:0]  <= din;
                        4'h3: freq[sel][11:8] <= din[3:0];
                        4'h4: begin
                            //dda going from 1 to 0 resets the waveform index
                            if (ctrl[sel][6] && !din[6])
                                idx[sel] <= 5'd0;
                            //channel turning on restarts its counter
                            if (!ctrl[sel][7] && din[7])
                                tick[sel] <= $signed({9'd0, freq[sel]});
                            ctrl[sel] <= din;
                        end
                        4'h5: bal[sel] <= din;
                        4'h6: begin
                            if (ctrl[sel][6]) begin
                                dda[sel] <= din[4:0];
                            end
                            else begin
                                //the index only moves while the channel is off
                                if (!ctrl[sel][7])
                                    idx[sel] <= idx[sel] + 5'd1;
                            end
                        end
                        4'h7: noise_ctl[sel] <= din;
                        default: ;
                    endcase
                end
            end
        end
    end

    //waveform ram writes
    always_ff @(posedge clk) begin
        if (wr && addr == 4'h6 && sel <= 3'd5 && !ctrl[sel][6])
            wave[{sel, 5'd0} + {3'd0, idx[sel]}] <= din[4:0];
    end

    //sample each channel plays right now
    logic [4:0] smp [0:5];

    always_comb begin
        for (int i = 0; i < 6; i++) begin
            if (i == 4 && noise_ctl[4][7])
                smp[i] = seed4[0] ? 5'd31 : 5'd0;
            else if (i == 5 && noise_ctl[5][7])
                smp[i] = seed5[0] ? 5'd31 : 5'd0;
            else if (ctrl[i][6])
                smp[i] = dda[i];
            else
                smp[i] = wave[(i * 32) + idx[i]];
        end
    end

    //stage 1: latch each channel's sample and levels every psg clock
    logic signed [5:0] s_q   [0:5];
    logic [8:0]        lev_l [0:5];
    logic [8:0]        lev_r [0:5];

    always_ff @(posedge clk) begin
        if (reset) begin
            for (int i = 0; i < 6; i++) begin
                s_q[i]   <= 6'sd0;
                lev_l[i] <= 9'd0;
                lev_r[i] <= 9'd0;
            end
        end
        else if (psg_ce) begin
            for (int i = 0; i < 6; i++) begin
                if (ctrl[i][7]) begin
                    s_q[i]   <= $signed({1'b0, smp[i]}) - 6'sd16;
                    lev_l[i] <= vol_level(atten(main_bal[7:4], ctrl[i][4:0], bal[i][7:4]));
                    lev_r[i] <= vol_level(atten(main_bal[3:0], ctrl[i][4:0], bal[i][3:0]));
                end
                else begin
                    s_q[i]   <= 6'sd0;
                    lev_l[i] <= 9'd0;
                    lev_r[i] <= 9'd0;
                end
            end
        end
    end

    //stage 2: multiply and add up the six channels
    logic signed [15:0] sum_l, sum_r;

    always_comb begin
        sum_l = 16'sd0;
        sum_r = 16'sd0;
        for (int i = 0; i < 6; i++) begin
            sum_l = sum_l + s_q[i] * $signed({1'b0, lev_l[i]});
            sum_r = sum_r + s_q[i] * $signed({1'b0, lev_r[i]});
        end
    end

    always_ff @(posedge clk) begin
        if (reset) begin
            left  <= 16'sd0;
            right <= 16'sd0;
        end
        else begin
            left  <= sum_l;
            right <= sum_r;
        end
    end

endmodule
