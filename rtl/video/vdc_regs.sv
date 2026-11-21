`timescale 1ns / 1ps

//vdc registers, cpu side of vram, status and irq1
module vdc_regs (
    input  logic        clk,
    input  logic        reset,

    //cpu bus
    input  logic        cs,
    input  logic        rd,
    input  logic        we,
    input  logic        stb,
    input  logic [1:0]  addr,
    input  logic [7:0]  din,
    output logic [7:0]  dout,
    output logic        irq,

    //vram port a
    output logic [14:0] a_addr,
    output logic        a_we,
    output logic [15:0] a_wdata,
    input  logic [15:0] a_rdata,

    //register values for the drawing side
    output logic [15:0] cr,
    output logic [9:0]  rcr,
    output logic [9:0]  bxr,
    output logic [8:0]  byr,
    output logic        byr_wr,
    output logic [7:0]  mwr,
    output logic [15:0] hsr,
    output logic [15:0] hdr,
    output logic [15:0] vpr,
    output logic [8:0]  vdw,
    output logic [7:0]  vcr,
    output logic [4:0]  dcr,
    output logic [15:0] dvssr,

    //sat dma request
    output logic        satb_pend,
    input  logic        satb_take,

    //events that set status bits
    input  logic        ev_vd,
    input  logic        ev_rr,
    input  logic        ev_ds,
    input  logic        ev_or,
    input  logic        ev_cr
);

    logic [4:0]  ar;
    logic [15:0] mawr, marr, vrr;
    logic [7:0]  vwr_lo;
    logic [15:0] cr_r, rcr_r, bxr_r, byr_r, mwr_r, vdw_r, vcr_r, dcr_r;
    logic [15:0] sour, desr, lenr;
    logic [5:0]  status;
    logic [15:0] inc;

    logic wr_stb, rd_stb;
    assign wr_stb = cs & we & stb;
    assign rd_stb = cs & rd & stb;

    //vram jobs waiting for port a
    logic        wr_pend, rd_pend, rd_wait;
    logic [15:0] wr_addr, wr_data, rd_addr;

    //vram to vram dma
    logic        dma_on, dma_phase, ev_dv;
    logic [15:0] dma_src, dma_dst, dma_len;

    always_comb begin
        case (cr_r[12:11])
            2'd0:    inc = 16'd1;
            2'd1:    inc = 16'd32;
            2'd2:    inc = 16'd64;
            default: inc = 16'd128;
        endcase
    end

    //port a: dma write, cpu write, cpu read, dma read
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
            a_we    = ~dma_dst[15];
            a_wdata = a_rdata;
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
            hsr       <= 16'h0202;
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
            byr_wr <= 1'b0;
            ev_dv  <= 1'b0;

            //port a bookkeeping
            if (do_cpu_wr) wr_pend <= 1'b0;
            if (do_cpu_rd) rd_pend <= 1'b0;
            rd_wait <= do_cpu_rd;
            if (rd_wait) vrr <= a_rdata;

            if (do_dma_rd) dma_phase <= 1'b1;
            if (do_dma_wr) begin
                dma_phase <= 1'b0;
                dma_src   <= dcr_r[2] ? dma_src - 16'd1 : dma_src + 16'd1;
                dma_dst   <= dcr_r[3] ? dma_dst - 16'd1 : dma_dst + 16'd1;
                if (dma_len == 16'd0) begin
                    dma_on <= 1'b0;
                    ev_dv  <= 1'b1;
                end
                else begin
                    dma_len <= dma_len - 16'd1;
                end
            end

            if (satb_take) satb_pend <= 1'b0;

            //cpu writes
            if (wr_stb) begin
                case (addr)
                    2'd0: ar <= din[4:0];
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
                    2'd3: begin
                        case (ar)
                            5'h00: mawr[15:8] <= din;
                            5'h01: begin
                                marr[15:8] <= din;
                                rd_addr    <= {din, marr[7:0]};
                                marr       <= {din, marr[7:0]} + inc;
                                rd_pend    <= 1'b1;
                            end
                            5'h02: begin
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
                                lenr[15:8] <= din;
                                dma_on     <= 1'b1;
                                dma_phase  <= 1'b0;
                                dma_src    <= sour;
                                dma_dst    <= desr;
                                dma_len    <= {din, lenr[7:0]};
                            end
                            5'h13: begin
                                dvssr[15:8] <= din;
                                satb_pend   <= 1'b1;
                            end
                            default: ;
                        endcase
                    end
                    default: ;
                endcase
            end

            //cpu reads with side effects
            if (rd_stb && addr == 2'd3 && ar == 5'h02) begin
                rd_addr <= marr;
                marr    <= marr + inc;
                rd_pend <= 1'b1;
            end

            //status, a read clears it, new events still land
            if (rd_stb && addr == 2'd0)
                status <= 6'd0;
            if (ev_vd && cr_r[3])  status[5] <= 1'b1;
            if (ev_dv && dcr_r[1]) status[4] <= 1'b1;
            if (ev_ds && dcr_r[0]) status[3] <= 1'b1;
            if (ev_rr && cr_r[2])  status[2] <= 1'b1;
            if (ev_or && cr_r[1])  status[1] <= 1'b1;
            if (ev_cr && cr_r[0])  status[0] <= 1'b1;
        end
    end

    always_comb begin
        case (addr)
            2'd0:    dout = {2'b00, status};
            2'd1:    dout = 8'h00;
            2'd2:    dout = vrr[7:0];
            default: dout = vrr[15:8];
        endcase
    end

    assign irq = |status;

    assign cr  = cr_r;
    assign rcr = rcr_r[9:0];
    assign bxr = bxr_r[9:0];
    assign byr = byr_r[8:0];
    assign mwr = mwr_r[7:0];
    assign vdw = vdw_r[8:0];
    assign vcr = vcr_r[7:0];
    assign dcr = dcr_r[4:0];

endmodule
