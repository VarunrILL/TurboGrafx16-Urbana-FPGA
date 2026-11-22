`timescale 1ns / 1ps

//vdc regs
//registers of the video chip, the cpu side of vram, the status bits and irq1
//the cpu writes a register number to $0 and then the data to $2 (low) and $3 (high)

module vdc_regs (
    input  logic        clk,         //cpu clock
    input  logic        reset,       //reset

    //cpu bus
    input  logic        cs,          //cpu is talking to the vdc
    input  logic        rd,          //read
    input  logic        we,          //write
    input  logic        stb,         //one clock strobe
    input  logic [1:0]  addr,        //$0 to $3
    input  logic [7:0]  din,         //data from the cpu
    output logic [7:0]  dout,        //data to the cpu
    output logic        irq,         //interrupt to the cpu

    //vram port a
    output logic [14:0] a_addr,      //word address
    output logic        a_we,        //write
    output logic [15:0] a_wdata,     //word to write
    input  logic [15:0] a_rdata,     //word read

    //register values for the drawing side
    output logic [15:0] cr,          //control
    output logic [9:0]  rcr,         //raster compare
    output logic [9:0]  bxr,         //x scroll
    output logic [8:0]  byr,         //y scroll
    output logic        byr_wr,      //y scroll was just written
    output logic [7:0]  mwr,         //map size
    output logic [15:0] hsr,         //horizontal sync
    output logic [15:0] hdr,         //horizontal display
    output logic [15:0] vpr,         //vertical sync
    output logic [8:0]  vdw,         //vertical display
    output logic [7:0]  vcr,         //vertical display end
    output logic [4:0]  dcr,         //dma control
    output logic [15:0] dvssr,       //sprite table address in vram

    //sprite table copy request
    output logic        satb_pend,   //copy is waiting
    input  logic        satb_take,   //sprite side started the copy

    //events that set status bits
    input  logic        ev_vd,       //vblank
    input  logic        ev_rr,       //raster compare hit
    input  logic        ev_ds,       //sprite table copy done
    input  logic        ev_or,       //too many sprites on a line
    input  logic        ev_cr        //sprite 0 hit another sprite
);

    logic [4:0]  ar;                 //register number the cpu picked
    logic [15:0] mawr;               //vram write address
    logic [15:0] marr;               //vram read address
    logic [15:0] vrr;                //vram read data
    logic [7:0]  vwr_lo;             //low byte of vram write data
    logic [15:0] cr_r, rcr_r, bxr_r, byr_r, mwr_r, vdw_r, vcr_r, dcr_r;   //full 16 bit registers
    logic [15:0] sour;               //dma source
    logic [15:0] desr;               //dma destination
    logic [15:0] lenr;               //dma length
    logic [5:0]  status;             //status bits
    logic [15:0] inc;                //address step after each vram access

    logic wr_stb;                    //cpu write this clock
    logic rd_stb;                    //cpu read this clock
    assign wr_stb = cs & we & stb;
    assign rd_stb = cs & rd & stb;

    //vram jobs waiting for port a
    logic        wr_pend;            //cpu write waiting
    logic        rd_pend;            //cpu read waiting
    logic        rd_wait;            //cpu read data comes back this clock
    logic [15:0] wr_addr, wr_data;   //cpu write job
    logic [15:0] rd_addr;            //cpu read job

    //vram to vram dma
    logic        dma_on;             //dma running
    logic        dma_phase;          //0 read, 1 write
    logic        ev_dv;              //dma finished
    logic [15:0] dma_src, dma_dst, dma_len;

    //address step from cr bits 12:11
    always_comb begin
        if (cr_r[12:11] == 2'd0)
            inc = 16'd1;
        else if (cr_r[12:11] == 2'd1)
            inc = 16'd32;
        else if (cr_r[12:11] == 2'd2)
            inc = 16'd64;
        else
            inc = 16'd128;
    end

    //who gets port a this clock
    //dma write first, then cpu write, then cpu read, then dma read
    logic do_dma_wr, do_cpu_wr, do_cpu_rd, do_dma_rd;

    always_comb begin
        do_dma_wr = dma_on && dma_phase;
        do_cpu_wr = !do_dma_wr && wr_pend;
        do_cpu_rd = !do_dma_wr && !wr_pend && rd_pend;
        do_dma_rd = !do_dma_wr && !wr_pend && !rd_pend && dma_on && !dma_phase;

        a_we    = 1'b0;
        a_addr  = 15'd0;
        a_wdata = 16'd0;
        if (do_dma_wr) begin
            a_addr  = dma_dst[14:0];
            a_we    = ~dma_dst[15];          //addresses above 32K do not exist
            a_wdata = a_rdata;               //word the dma just read
        end
        else if (do_cpu_wr) begin
            a_addr  = wr_addr[14:0];
            a_we    = ~wr_addr[15];
            a_wdata = wr_data;
        end
        else if (do_cpu_rd) begin
            a_addr  = rd_addr[14:0];
        end
        else if (do_dma_rd) begin
            a_addr  = dma_src[14:0];
        end
    end

    always_ff @(posedge clk) begin
        if (reset) begin
            ar        <= 5'd0;
            mawr      <= 16'd0;
            marr      <= 16'd0;
            vrr       <= 16'd0;
            vwr_lo    <= 8'd0;
            cr_r      <= 16'h0000;
            rcr_r     <= 16'h0000;
            bxr_r     <= 16'h0000;
            byr_r     <= 16'h0000;
            mwr_r     <= 16'h0000;
            hsr       <= 16'h0202;           //normal tv timing at reset
            hdr       <= 16'h041F;
            vpr       <= 16'h0F02;
            vdw_r     <= 16'h00EF;
            vcr_r     <= 16'h0004;
            dcr_r     <= 16'h0000;
            sour      <= 16'd0;
            desr      <= 16'd0;
            lenr      <= 16'd0;
            dvssr     <= 16'd0;
            satb_pend <= 1'b0;
            status    <= 6'd0;
            byr_wr    <= 1'b0;
            wr_pend   <= 1'b0;
            rd_pend   <= 1'b0;
            rd_wait   <= 1'b0;
            wr_addr   <= 16'd0;
            wr_data   <= 16'd0;
            rd_addr   <= 16'd0;
            dma_on    <= 1'b0;
            dma_phase <= 1'b0;
            dma_src   <= 16'd0;
            dma_dst   <= 16'd0;
            dma_len   <= 16'd0;
            ev_dv     <= 1'b0;
        end
        else begin
            byr_wr <= 1'b0;                  //one clock pulses
            ev_dv  <= 1'b0;

            //port a jobs that finished
            if (do_cpu_wr)
                wr_pend <= 1'b0;
            if (do_cpu_rd)
                rd_pend <= 1'b0;
            rd_wait <= do_cpu_rd;
            if (rd_wait)
                vrr <= a_rdata;              //save the read data

            //dma
            if (do_dma_rd)
                dma_phase <= 1'b1;           //read done, write next
            if (do_dma_wr) begin
                dma_phase <= 1'b0;           //write done, read next
                //source goes down or up
                if (dcr_r[2])
                    dma_src <= dma_src - 16'd1;
                else
                    dma_src <= dma_src + 16'd1;
                //destination goes down or up
                if (dcr_r[3])
                    dma_dst <= dma_dst - 16'd1;
                else
                    dma_dst <= dma_dst + 16'd1;
                //length counts down to 0
                if (dma_len == 16'd0) begin
                    dma_on <= 1'b0;
                    ev_dv  <= 1'b1;
                end
                else begin
                    dma_len <= dma_len - 16'd1;
                end
            end

            if (satb_take)
                satb_pend <= 1'b0;           //sprite side took the copy

            //cpu writes
            if (wr_stb) begin
                case (addr)
                    //register number
                    2'd0: ar <= din[4:0];

                    //low byte of the register
                    2'd2: begin
                        case (ar)
                            5'h00: mawr[7:0]  <= din;
                            5'h01: marr[7:0]  <= din;
                            5'h02: vwr_lo     <= din;
                            5'h05: cr_r[7:0]  <= din;
                            5'h06: rcr_r[7:0] <= din;
                            5'h07: bxr_r[7:0] <= din;
                            5'h08: begin
                                byr_r[7:0] <= din;
                                byr_wr     <= 1'b1;
                            end
                            5'h09: mwr_r[7:0] <= din;
                            5'h0A: hsr[7:0]   <= din;
                            5'h0B: hdr[7:0]   <= din;
                            5'h0C: vpr[7:0]   <= din;
                            5'h0D: vdw_r[7:0] <= din;
                            5'h0E: vcr_r[7:0] <= din;
                            5'h0F: dcr_r[7:0] <= din;
                            5'h10: sour[7:0]  <= din;
                            5'h11: desr[7:0]  <= din;
                            5'h12: lenr[7:0]  <= din;
                            5'h13: dvssr[7:0] <= din;
                            default: ;
                        endcase
                    end

                    //high byte of the register
                    2'd3: begin
                        case (ar)
                            5'h00: mawr[15:8] <= din;
                            5'h01: begin
                                //read address done, start the read
                                marr[15:8] <= din;
                                rd_addr    <= {din, marr[7:0]};
                                marr       <= {din, marr[7:0]} + inc;
                                rd_pend    <= 1'b1;
                            end
                            5'h02: begin
                                //write data done, start the write
                                wr_addr <= mawr;
                                wr_data <= {din, vwr_lo};
                                wr_pend <= 1'b1;
                                mawr    <= mawr + inc;
                            end
                            5'h05: cr_r[15:8]  <= din;
                            5'h06: rcr_r[15:8] <= din;
                            5'h07: bxr_r[15:8] <= din;
                            5'h08: begin
                                byr_r[15:8] <= din;
                                byr_wr      <= 1'b1;
                            end
                            5'h09: mwr_r[15:8] <= din;
                            5'h0A: hsr[15:8]   <= din;
                            5'h0B: hdr[15:8]   <= din;
                            5'h0C: vpr[15:8]   <= din;
                            5'h0D: vdw_r[15:8] <= din;
                            5'h0E: vcr_r[15:8] <= din;
                            5'h0F: dcr_r[15:8] <= din;
                            5'h10: sour[15:8]  <= din;
                            5'h11: desr[15:8]  <= din;
                            5'h12: begin
                                //length done, start the dma
                                lenr[15:8] <= din;
                                dma_on     <= 1'b1;
                                dma_phase  <= 1'b0;
                                dma_src    <= sour;
                                dma_dst    <= desr;
                                dma_len    <= {din, lenr[7:0]};
                            end
                            5'h13: begin
                                //sprite table address done, copy it at the next vblank
                                dvssr[15:8] <= din;
                                satb_pend   <= 1'b1;
                            end
                            default: ;
                        endcase
                    end

                    default: ;
                endcase
            end

            //reading the high byte of vram data starts the next read
            if (rd_stb && addr == 2'd3 && ar == 5'h02) begin
                rd_addr <= marr;
                marr    <= marr + inc;
                rd_pend <= 1'b1;
            end

            //status bits
            //reading $0 clears them but new events still get in
            if (rd_stb && addr == 2'd0)
                status <= 6'd0;
            if (ev_vd && cr_r[3])
                status[5] <= 1'b1;           //vblank
            if (ev_dv && dcr_r[1])
                status[4] <= 1'b1;           //vram dma done
            if (ev_ds && dcr_r[0])
                status[3] <= 1'b1;           //sprite copy done
            if (ev_rr && cr_r[2])
                status[2] <= 1'b1;           //raster compare
            if (ev_or && cr_r[1])
                status[1] <= 1'b1;           //sprite overflow
            if (ev_cr && cr_r[0])
                status[0] <= 1'b1;           //sprite 0 collision
        end
    end

    //reads
    always_comb begin
        if (addr == 2'd0)
            dout = {2'b00, status};          //status
        else if (addr == 2'd1)
            dout = 8'h00;
        else if (addr == 2'd2)
            dout = vrr[7:0];                 //vram data low
        else
            dout = vrr[15:8];                //vram data high
    end

    assign irq = (status != 6'd0);           //any status bit makes an interrupt

    //only the bits that are used
    assign cr  = cr_r;
    assign rcr = rcr_r[9:0];
    assign bxr = bxr_r[9:0];
    assign byr = byr_r[8:0];
    assign mwr = mwr_r[7:0];
    assign vdw = vdw_r[8:0];
    assign vcr = vcr_r[7:0];
    assign dcr = dcr_r[4:0];

endmodule
