//This file was generated using the following AI prompt:
/* Can you write me a SystemVerilog module called tg16_psg? It's the 6 channel sound chip (PSG) from the TurboGrafx-16 for my FPGA project. The CPU can only write to it, and it outputs a signed 16 bit left and right sample.

Ports:
input logic clk, input logic reset, input logic cs, input logic we, input logic stb, input logic [3:0] addr, input logic [7:0] din, output logic signed [15:0] left, output logic signed [15:0] right
 
A write happens when cs, we and stb are all 1. The whole chip only steps on a psg_ce pulse that I make by counting 0 to 11, so it runs at clk / 12 (about 3.58 MHz from my 43 MHz clock).

Registers (addr):
- 0: which channel the CPU is writing (0 to 5)
- 1: main volume, left in bits 7:4 and right in 3:0
- 2 and 3: the 12 bit period of the selected channel (low 8 bits, then high 4 bits)
- 4: channel control, bit 7 is on, bit 6 is DDA mode, bits 4:0 are the channel volume. If DDA goes from 1 to 0, reset that channel's wave index to 0. If the channel turns on, reload its counter.
- 5: channel left and right volume, same layout as the main volume
- 6: waveform data. In DDA mode this sets the value the channel plays. Otherwise it writes a 5 bit sample into that channel's 32 sample waveform, and the index only moves forward while the channel is off.
- 7: noise control for channels 4 and 5 (bit 7 on, bits 4:0 speed)
- 8 and 9: LFO speed and LFO control

Playing:
- Each channel has a down counter. When it hits 1 it reloads with the period and steps to the next of its 32 samples. A period of 0 acts like 4096.
- Noise on channels 4 and 5 uses an 18 bit shift register (start it at 1) that shifts every 64 * (31 - n) psg clocks with taps at bits 0, 1, 11, 12 and 17, and plays all high or all low.
- LFO: when the LFO mode isn't 0, channel 1's sample (minus 16, times 1, 4 or 16 for modes 1 to 3) gets added to channel 0's period, and channel 1 runs slower (its period times the LFO speed). Bit 7 of the LFO control holds channel 1 at sample 0.

Volume and mixing:
- Turn each 4 bit volume into 0 to 31 (0 stays 0, n becomes 2n + 1). Then the number of steps quieter is 93 minus the main volume, the channel volume and the channel balance, capped at 31.
- Use a 32 entry table where each step is 1.5 dB quieter: 341 at step 0 going down to 0 at step 31.
- Every psg clock, save each channel's sample minus 16 and its left and right table value (0 if the channel is off). Then multiply each sample by its volume, add all 6 channels together, and register the result into left and right.
*/
`timescale 1ns / 1ps

//tg16 psg
//audio chip inside huc6280 has 6 channels
//registers are at x0800 to x0809 and cpu can only write to them
//the psg clock is clk divided by 12 which is around 3.58 MHz
//left and right are signed 16 bit binary numbers

module tg16_psg (
    input  logic               clk,     
    input  logic               reset,   

    //cpu bus
    input  logic               cs,      //cpu is sending data to psg
    input  logic               we,      
    input  logic               stb,     
    input  logic [3:0]         addr,    
    input  logic [7:0]         din,     

    //sound out
    output logic signed [15:0] left,    //left speaker
    output logic signed [15:0] right    //right speaker
);

    //psg clock enable
    //count 0 to 11 and pulse psg_ce on 11
    logic [3:0] div;
    logic       psg_ce;

    always_ff @(posedge clk) begin
        if (reset)
            div <= 4'd0;              //start at 0
        else if (div == 4'd11)
            div <= 4'd0;              //wrap after 11
        else
            div <= div + 4'd1;        //count up
    end

    assign psg_ce = (div == 4'd11);   //one pulse every 12 clocks

    //registers that are shared by all channels
    logic [2:0]  sel;        //x0800 which channel the cpu is writing
    logic [7:0]  main_bal;   //x0801 main volume, left in 7:4 and right in 3:0
    logic [7:0]  lfo_freq;   //x0808 lfo speed
    logic [7:0]  lfo_ctrl;   //x0809 lfo mode

    //registers for each channel
    logic [11:0] freq      [0:5];   //x0802 and x0803 period
    logic [7:0]  ctrl      [0:5];   //x0804 (bit 7 on, bit 6 dda, 4:0 volume)
    logic [7:0]  bal       [0:5];   //x0805 channel (volume left and right)
    logic [4:0]  dda       [0:5];
    logic [7:0]  noise_ctl [0:5];   //x0807 (noise on and noise speed)

    //waveform memory
    //channel 0 uses 0 to 31, channel 1 uses 32 to 63, ...
    logic [4:0]  wave [0:191];

    //play state for each channel
    logic [4:0]         idx  [0:5];   
    logic signed [20:0] tick [0:5];   //counts down to next sample

    //noiose for channels 4 and 5
    logic [17:0]        seed4, seed5;   //shift registers that make the noise
    logic signed [11:0] ncnt4, ncnt5;   //counts down to next shift

    //cpu write strobe
    logic wr;
    assign wr = cs && we && stb;

    //volume table
    //each step is 1.5 dB quieter, 31 is silent
    logic [8:0] vol_table [0:31];

    assign vol_table[0]  = 9'd341;
    assign vol_table[1]  = 9'd287;
    assign vol_table[2]  = 9'd241;
    assign vol_table[3]  = 9'd203;
    assign vol_table[4]  = 9'd171;
    assign vol_table[5]  = 9'd143;
    assign vol_table[6]  = 9'd121;
    assign vol_table[7]  = 9'd101;
    assign vol_table[8]  = 9'd85;
    assign vol_table[9]  = 9'd72;
    assign vol_table[10] = 9'd60;
    assign vol_table[11] = 9'd51;
    assign vol_table[12] = 9'd42;
    assign vol_table[13] = 9'd36;
    assign vol_table[14] = 9'd30;
    assign vol_table[15] = 9'd25;
    assign vol_table[16] = 9'd21;
    assign vol_table[17] = 9'd18;
    assign vol_table[18] = 9'd15;
    assign vol_table[19] = 9'd12;
    assign vol_table[20] = 9'd10;
    assign vol_table[21] = 9'd9;
    assign vol_table[22] = 9'd7;
    assign vol_table[23] = 9'd6;
    assign vol_table[24] = 9'd5;
    assign vol_table[25] = 9'd4;
    assign vol_table[26] = 9'd3;
    assign vol_table[27] = 9'd3;
    assign vol_table[28] = 9'd2;
    assign vol_table[29] = 9'd2;
    assign vol_table[30] = 9'd1;
    assign vol_table[31] = 9'd0;

    //period of each channel
    //a period of 0 plays like 4096
    logic signed [20:0] per [0:5];

    always_comb begin
        for (int i = 0; i < 6; i++) begin
            if (freq[i] == 12'd0)
                per[i] = 21'sd4096;                 //0 means the lowest note
            else
                per[i] = $signed({9'd0, freq[i]});  //normal period
        end
    end

    //turn the 4 bit volumes into 0 to 31
    //0 stays 0 and n becomes 2n + 1
    logic [4:0] main_l5, main_r5;      //main volume left and right
    logic [4:0] bal_l5 [0:5];          //channel volume left
    logic [4:0] bal_r5 [0:5];          //channel volume right

    always_comb begin
        //main left
        if (main_bal[7:4] == 4'd0)
            main_l5 = 5'd0;
        else
            main_l5 = {main_bal[7:4], 1'b1};
        //main right
        if (main_bal[3:0] == 4'd0)
            main_r5 = 5'd0;
        else
            main_r5 = {main_bal[3:0], 1'b1};
        //each channel
        for (int i = 0; i < 6; i++) begin
            if (bal[i][7:4] == 4'd0)
                bal_l5[i] = 5'd0;
            else
                bal_l5[i] = {bal[i][7:4], 1'b1};
            if (bal[i][3:0] == 4'd0)
                bal_r5[i] = 5'd0;
            else
                bal_r5[i] = {bal[i][3:0], 1'b1};
        end
    end

    //how many 1.5 dB steps quieter each side is
    //93 minus the three volumes, anything above 31 is silent
    logic [6:0] sum_att_l [0:5];
    logic [6:0] sum_att_r [0:5];
    logic [4:0] att_l [0:5];
    logic [4:0] att_r [0:5];

    always_comb begin
        for (int i = 0; i < 6; i++) begin
            sum_att_l[i] = 7'd93 - {2'd0, main_l5} - {2'd0, ctrl[i][4:0]} - {2'd0, bal_l5[i]};   //left steps
            sum_att_r[i] = 7'd93 - {2'd0, main_r5} - {2'd0, ctrl[i][4:0]} - {2'd0, bal_r5[i]};   //right steps
            if (sum_att_l[i] > 7'd31)
                att_l[i] = 5'd31;                 //too quiet, silent
            else
                att_l[i] = sum_att_l[i][4:0];
            if (sum_att_r[i] > 7'd31)
                att_r[i] = 5'd31;
            else
                att_r[i] = sum_att_r[i][4:0];
        end
    end

    //lfo
    //channel 1 bends the pitch of channel 0
    logic        lfo_on;
    logic [1:0]  lfo_mode;
    logic [4:0]  lfo_data;
    logic signed [20:0] lfo_add;
    logic signed [20:0] ch0_step;
    logic signed [20:0] ch1_step;

    assign lfo_mode = lfo_ctrl[1:0];               //mode 0 is off
    assign lfo_on   = (lfo_mode != 2'd0);
    assign lfo_data = wave[32 + idx[1]];           //sample channel 1 is on

    //channel 1 sample minus 16, then shift by 0, 2 or 4
    always_comb begin
        lfo_add = $signed({16'd0, lfo_data}) - 21'sd16;   //center it on 0
        if (lfo_mode == 2'd2)
            lfo_add = lfo_add <<< 2;                       //times 4
        else if (lfo_mode == 2'd3)
            lfo_add = lfo_add <<< 4;                       //times 16
    end

    //channel 0 period with the lfo added
    always_comb begin
        if (lfo_on)
            ch0_step = per[0] + lfo_add;
        else
            ch0_step = per[0];
    end

    //channel 1 runs slower when it is the lfo
    assign ch1_step = per[1] * $signed({13'd0, lfo_freq});

    //register writes and playing the channels
    always_ff @(posedge clk) begin
        if (reset) begin
            sel      <= 3'd0;
            main_bal <= 8'd0;
            lfo_freq <= 8'd0;
            lfo_ctrl <= 8'd0;
            seed4    <= 18'd1;     //noise can not start at 0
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
            //one step every psg clock
            if (psg_ce) begin
                //normal channels
                //skips dda, noise, and channels 0 and 1 when the lfo is on
                for (int i = 0; i < 6; i++) begin
                    if (ctrl[i][7] && !ctrl[i][6] && !(i >= 4 && noise_ctl[i][7]) && !(lfo_on && i < 2)) begin
                        if (tick[i] <= 21'sd1) begin
                            tick[i] <= per[i];             //reload the counter
                            idx[i]  <= idx[i] + 5'd1;      //next sample
                        end
                        else begin
                            tick[i] <= tick[i] - 21'sd1;   //count down
                        end
                    end
                end

                //lfo mode
                if (lfo_on && ctrl[0][7] && !ctrl[0][6]) begin
                    //channel 0 uses the bent period
                    if (tick[0] <= 21'sd1) begin
                        tick[0] <= ch0_step;
                        idx[0]  <= idx[0] + 5'd1;
                    end
                    else begin
                        tick[0] <= tick[0] - 21'sd1;
                    end

                    //channel 1 steps slowly, bit 7 of $0809 holds it at 0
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

                //noise on channel 4
                //shift every 64 times (31 minus n) psg clocks
                if (ctrl[4][7] && noise_ctl[4][7]) begin
                    if (ncnt4 <= 12'sd1) begin
                        ncnt4 <= $signed({1'b0, ~noise_ctl[4][4:0], 6'd0});   //64 times (31 minus n)
                        seed4 <= {seed4[0] ^ seed4[1] ^ seed4[11] ^ seed4[12] ^ seed4[17], seed4[17:1]};   //shift with taps
                    end
                    else begin
                        ncnt4 <= ncnt4 - 12'sd1;
                    end
                end

                //noise on channel 5, same as channel 4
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

            //cpu writes, these come after so they win
            if (wr) begin
                //shared registers
                if (addr == 4'h0)
                    sel <= din[2:0];
                if (addr == 4'h1)
                    main_bal <= din;
                if (addr == 4'h8)
                    lfo_freq <= din;
                if (addr == 4'h9)
                    lfo_ctrl <= din;

                //channel registers, only channels 0 to 5 exist
                if (sel <= 3'd5) begin
                    if (addr == 4'h2)
                        freq[sel][7:0] <= din;            //low 8 bits of the period
                    if (addr == 4'h3)
                        freq[sel][11:8] <= din[3:0];      //high 4 bits of the period
                    if (addr == 4'h4) begin
                        //dda going from 1 to 0 resets the waveform index
                        if (ctrl[sel][6] && !din[6])
                            idx[sel] <= 5'd0;
                        //channel turning on restarts its counter
                        if (!ctrl[sel][7] && din[7])
                            tick[sel] <= $signed({9'd0, freq[sel]});
                        ctrl[sel] <= din;
                    end
                    if (addr == 4'h5)
                        bal[sel] <= din;
                    if (addr == 4'h6) begin
                        if (ctrl[sel][6]) begin
                            dda[sel] <= din[4:0];          //dda mode plays this value
                        end
                        else begin
                            //index only moves while the channel is off
                            if (!ctrl[sel][7])
                                idx[sel] <= idx[sel] + 5'd1;
                        end
                    end
                    if (addr == 4'h7)
                        noise_ctl[sel] <= din;
                end
            end
        end
    end

    //waveform memory writes
    //not in dda mode, goes to the slot idx points at
    always_ff @(posedge clk) begin
        if (wr && addr == 4'h6 && sel <= 3'd5 && !ctrl[sel][6])
            wave[sel * 32 + idx[sel]] <= din[4:0];
    end

    //sample each channel is playing right now
    logic [4:0] smp [0:5];

    always_comb begin
        for (int i = 0; i < 6; i++) begin
            if (i == 4 && noise_ctl[4][7])
                smp[i] = seed4[0] ? 5'd31 : 5'd0;    //noise is all hihg or low
            else if (i == 5 && noise_ctl[5][7])
                smp[i] = seed5[0] ? 5'd31 : 5'd0;
            else if (ctrl[i][6])
                smp[i] = dda[i];                     //da value
            else
                smp[i] = wave[i * 32 + idx[i]];      //waveform sample
        end
    end

    //stage 1
    //every psg clock save the sample and the volume of each side
    logic signed [5:0] s_q   [0:5];   //sample - 16
    logic [8:0]        lev_l [0:5];   //left volume
    logic [8:0]        lev_r [0:5];   //right volume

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
                    s_q[i]   <= $signed({1'b0, smp[i]}) - 6'sd16;   //16 is the middle
                    lev_l[i] <= vol_table[att_l[i]];
                    lev_r[i] <= vol_table[att_r[i]];
                end
                else begin
                    s_q[i]   <= 6'sd0;    //channel off is silent
                    lev_l[i] <= 9'd0;
                    lev_r[i] <= 9'd0;
                end
            end
        end
    end

    //stage 2
    //multiply each sample by its volume and add the 6 channels
    logic signed [15:0] sum_l, sum_r;

    always_comb begin
        sum_l = 16'sd0;
        sum_r = 16'sd0;
        for (int i = 0; i < 6; i++) begin
            sum_l = sum_l + s_q[i] * $signed({1'b0, lev_l[i]});
            sum_r = sum_r + s_q[i] * $signed({1'b0, lev_r[i]});
        end
    end

    //register the output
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
