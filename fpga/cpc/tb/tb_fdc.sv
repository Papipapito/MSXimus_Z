// tb_fdc.sv — banco del disco del perfil CPC sin CPU: el u765 del core + cpc_fdd_axi + una DDR de mentira (axi_ddr_model.sv). El banco hace de ARM
// (monta las imagenes escribiendo el bloque de control en la "DDR") y de Z80 (manda al u765 las ordenes de un uPD765 por sus puertos de datos y
// de estado). Comprueba:
//   1. el montaje de A: el estado de cpc_fdd_axi dice 'FDC1' y la generacion vista;
//   2. RECALIBRATE, SEEK y SENSE INTERRUPT STATUS, y READ DATA de varios sectores (directorio, otras pistas, id intercalados): los 512 bytes de cada
//      uno coinciden con los del fichero .DSK, y el resultado (ST0 ST1 ST2 C H R N) es el de una lectura normal;
//   3. WRITE DATA de un sector: la DDR cambia (los 512 bytes y nada mas), el estado cuenta la escritura con su lba minima y maxima, y READ DATA
//      devuelve lo escrito; y el acuse del ARM pone el rango a cero;
//   4. el montaje de B con otra imagen: READ DATA de la unidad 1; y la expulsion de A (tamano 0): READ DATA da error de unidad no lista.
// Plusargs: +FAST (el u765 en modo "Fast", sin esperas de giro: mucho mas deprisa); sin el, tiempos de disquetera de verdad.
`timescale 1ns/1ps
module tb_fdc;
    reg clk = 1'b0;    always #9.259 clk = ~clk;         // 54 MHz
    reg rst_n = 1'b0;
    // ce 8 MHz = 54 x 4 / 27
    reg [5:0] acc = 6'd0; reg ce = 1'b0;
    wire [5:0] acc_n = acc + 6'd4;
    always @(posedge clk) begin if (acc_n >= 6'd27) begin acc <= acc_n - 6'd27; ce <= 1'b1; end else begin acc <= acc_n; ce <= 1'b0; end end

    reg a0 = 1'b0, nRD = 1'b1, nWR = 1'b1; reg [7:0] din = 8'd0; wire [7:0] dout;
    wire [31:0] sd_lba; wire [1:0] sd_rd, sd_wr; wire sd_ack; wire [8:0] sd_buff_addr; wire [7:0] sd_buff_dout, sd_buff_din; wire sd_buff_wr;
    wire [1:0] img_mounted, ready; wire [31:0] img_size; wire img_wp; wire [31:0] dbg;
    reg fast = 1'b0;
    u765 #(.CYCLES(20'd4000)) fdc (
        .reset(~rst_n), .clk_sys(clk), .ce(ce), .fast(fast), .a0(a0), .ready(ready), .motor(2'b11), .available(2'b11),
        .nRD(nRD), .nWR(nWR), .din(din), .dout(dout),
        .img_mounted(img_mounted), .img_wp(img_wp), .img_size(img_size),
        .sd_lba(sd_lba), .sd_rd(sd_rd), .sd_wr(sd_wr), .sd_ack(sd_ack),
        .sd_buff_addr(sd_buff_addr), .sd_buff_dout(sd_buff_dout), .sd_buff_din(sd_buff_din), .sd_buff_wr(sd_buff_wr)
    );
    wire [5:0] awid, wid, arid; wire [31:0] awaddr, araddr; wire [3:0] awlen, arlen; wire [2:0] awsize, arsize, awprot, arprot; wire [1:0] awburst, arburst, awlock, arlock;
    wire [3:0] awcache, arcache, awqos, arqos; wire awvalid, awready, wlast, wvalid, wready, bready, bvalid, arvalid, arready, rready, rvalid, rlast; wire [63:0] wdata, rdata; wire [7:0] wstrb;
    cpc_fdd_axi #(.CB(32'h1FA0_0000), .PERIOD(2000)) fdd (
        .clk(clk), .rst_n(rst_n),
        .sd_lba(sd_lba), .sd_rd(sd_rd), .sd_wr(sd_wr), .sd_ack(sd_ack), .sd_buff_addr(sd_buff_addr), .sd_buff_dout(sd_buff_dout), .sd_buff_din(sd_buff_din),
        .sd_buff_wr(sd_buff_wr), .img_mounted(img_mounted), .img_size(img_size), .img_wp(img_wp), .ready(ready), .dbg(dbg),
        .M_AWID(awid), .M_AWADDR(awaddr), .M_AWLEN(awlen), .M_AWSIZE(awsize), .M_AWBURST(awburst), .M_AWLOCK(awlock), .M_AWCACHE(awcache), .M_AWPROT(awprot),
        .M_AWQOS(awqos), .M_AWVALID(awvalid), .M_AWREADY(awready),
        .M_WID(wid), .M_WDATA(wdata), .M_WSTRB(wstrb), .M_WLAST(wlast), .M_WVALID(wvalid), .M_WREADY(wready),
        .M_BID(6'd0), .M_BRESP(2'b00), .M_BVALID(bvalid), .M_BREADY(bready),
        .M_ARID(arid), .M_ARADDR(araddr), .M_ARLEN(arlen), .M_ARSIZE(arsize), .M_ARBURST(arburst), .M_ARLOCK(arlock), .M_ARCACHE(arcache), .M_ARPROT(arprot),
        .M_ARQOS(arqos), .M_ARVALID(arvalid), .M_ARREADY(arready),
        .M_RID(6'd0), .M_RDATA(rdata), .M_RRESP(2'b00), .M_RLAST(rlast), .M_RVALID(rvalid), .M_RREADY(rready)
    );
    axi_ddr_model #(.LAT(12)) ddr (
        .clk(clk), .araddr(araddr), .arlen(arlen), .arvalid(arvalid), .arready(arready), .rdata(rdata), .rlast(rlast), .rvalid(rvalid), .rready(rready),
        .awaddr(awaddr), .awlen(awlen), .awvalid(awvalid), .awready(awready), .wdata(wdata), .wstrb(wstrb), .wlast(wlast), .wvalid(wvalid), .wready(wready),
        .bvalid(bvalid), .bready(bready)
    );

    // ------------------------------------------------------------------ el fichero y la DDR
    reg [7:0] img [0:262143];  integer imgsz = 0;
    reg [7:0] img2 [0:262143]; integer img2sz = 0;
    integer errs = 0;
    function automatic [7:0] ddr_byte(input integer drv, input integer off);
        reg [63:0] w;
        begin w = drv ? ddr.dsk1[off >> 3] : ddr.dsk0[off >> 3]; ddr_byte = w >> ((off & 7) * 8); end
    endfunction
    task automatic ddr_put(input integer drv, input integer off, input [7:0] b);
        reg [63:0] w;
        begin
            w = drv ? ddr.dsk1[off >> 3] : ddr.dsk0[off >> 3];
            w[(off & 7) * 8 +: 8] = b;
            if (drv) ddr.dsk1[off >> 3] = w; else ddr.dsk0[off >> 3] = w;
        end
    endtask
    task automatic carga(input string nombre, input integer drv);
        integer fd, n, i;
        begin
            fd = $fopen(nombre, "rb");
            if (fd == 0) begin $display("  MAL: no se puede abrir %s", nombre); $finish; end
            if (drv == 0) n = $fread(img, fd); else n = $fread(img2, fd);
            $fclose(fd);
            if (drv == 0) imgsz = n; else img2sz = n;
            for (i = 0; i < n; i = i + 1) ddr_put(drv, i, drv == 0 ? img[i] : img2[i]);
            $display("[arm] %s: %0d bytes en la DDR de la unidad %0d", nombre, n, drv);
        end
    endtask
    integer gen_a = 0, gen_b = 0, ack_a = 0, ack_b = 0, size_a = 0, size_b = 0;
    task automatic ctl_pon;                               // el ARM escribe el bloque de control
        begin
            ddr.ctl[1] = {size_a[31:0], 32'h1F80_0000};
            ddr.ctl[2] = {size_b[31:0], 32'h1F90_0000};
            ddr.ctl[3] = {ack_b[15:0], ack_a[15:0], 32'h0};
            ddr.ctl[0] = {gen_b[15:0], gen_a[15:0], 32'hFDC0_C7A1};
        end
    endtask

    // ------------------------------------------------------------------ puertos del uPD765
    reg [7:0] st_v;
    task automatic rd_status;
        begin a0 = 1'b0; #50; nRD = 1'b0; #300; st_v = dout; nRD = 1'b1; #200; end
    endtask
    task automatic sendb(input [7:0] b);
        integer n;
        begin
            n = 0;
            rd_status;
            while ((st_v & 8'hC0) != 8'h80 && n < 3000000) begin #500; rd_status; n = n + 1; end
            if (n >= 3000000) begin errs = errs + 1; $display("  MAL: sendb(%02x): el u765 no acepta bytes, estado %02x", b, st_v); $display("TB_FAIL (bus)"); $finish; end
            a0 = 1'b1; din = b; #50; nWR = 1'b0; #300; nWR = 1'b1; #200;
        end
    endtask
    reg [7:0] rb;
    task automatic readb;
        integer n;
        begin
            n = 0;
            rd_status;
            while ((st_v & 8'hC0) != 8'hC0 && n < 3000000) begin #500; rd_status; n = n + 1; end
            if (n >= 3000000) begin errs = errs + 1; $display("  MAL: readb: el u765 no da bytes, estado %02x; u765: state=%0d scan=%0d ready=%b sector_search=%0d tinfo_lock=%b", st_v, fdc.fdc.state, fdc.fdc.image_scan_state[0], fdc.fdc.image_ready[0], fdc.fdc.sector_search_state, fdc.tinfo_lock); $display("TB_FAIL (bus)"); $finish; end
            a0 = 1'b1; #50; nRD = 1'b0; #300; rb = dout; nRD = 1'b1; #200;
        end
    endtask
    reg [7:0] res [0:6];
    task automatic result7; integer i; begin for (i = 0; i < 7; i = i + 1) begin readb; res[i] = rb; end end endtask
    task automatic sense_int(output [7:0] st0, output [7:0] pcn);
        begin sendb(8'h08); readb; st0 = rb; pcn = 8'hFF; if (rb != 8'h80) begin readb; pcn = rb; end end    // sin interrupcion pendiente contesta un solo byte (80h)
    endtask
    task automatic recal(input integer d);
        reg [7:0] s0, p;
        integer n;
        begin
            sendb(8'h07); sendb(d);
            n = 0; s0 = 0;
            while (n < 50 && s0[5] == 1'b0) begin #200000; sense_int(s0, p); n = n + 1; end     // espera al fin de la busqueda (ST0 bit 5)
            $display("[fdc] RECALIBRATE unidad %0d: ST0 = %02x, PCN = %0d", d, s0, p);
            if (s0[7:6] != 2'b00 || p != 0) begin errs = errs + 1; $display("  MAL: recalibrado"); end
        end
    endtask
    task automatic seek(input integer d, input integer t);
        reg [7:0] s0, p;
        integer n;
        begin
            sendb(8'h0F); sendb(d); sendb(t);
            n = 0; s0 = 0;
            while (n < 50 && s0[5] == 1'b0) begin #200000; sense_int(s0, p); n = n + 1; end
            $display("[fdc] SEEK unidad %0d pista %0d: ST0 = %02x, PCN = %0d", d, t, s0, p);
            if (s0[7:6] != 2'b00 || p != t) begin errs = errs + 1; $display("  MAL: busqueda"); end
        end
    endtask
    reg [7:0] sec [0:511];
    task automatic read_sec(input integer d, input integer c, input integer r);
        integer i;
        begin
            sendb(8'h46); sendb(d); sendb(c); sendb(0); sendb(r); sendb(2); sendb(r); sendb(8'h2A); sendb(8'hFF);
            for (i = 0; i < 512; i = i + 1) begin readb; sec[i] = rb; end
            result7;
        end
    endtask
    task automatic write_sec(input integer d, input integer c, input integer r);
        integer i, n;
        begin
            sendb(8'h45); sendb(d); sendb(c); sendb(0); sendb(r); sendb(2); sendb(r); sendb(8'h2A); sendb(8'hFF);
            for (i = 0; i < 512; i = i + 1) sendb(sec[i]);
            result7;
        end
    endtask
    // posicion fisica de un sector en la pista (intercalado de mk_dsk.py: C1 C6 C2 C7 C3 C8 C4 C9 C5)
    function automatic integer pos_de(input integer r);
        case (r - 8'hC1) 0: pos_de = 0; 5: pos_de = 1; 1: pos_de = 2; 6: pos_de = 3; 2: pos_de = 4; 7: pos_de = 5; 3: pos_de = 6; 8: pos_de = 7; default: pos_de = 8; endcase
    endfunction
    function automatic integer off_sec(input integer t, input integer r);
        off_sec = 256 + t * 4864 + 256 + pos_de(r) * 512;
    endfunction
    task automatic comprueba_lectura(input string que, input integer drv, input integer t, input integer r);
        integer i, bad;
        reg [7:0] e;
        begin
            read_sec(drv, t, r);
            bad = 0;
            for (i = 0; i < 512; i = i + 1) begin e = drv ? img2[off_sec(t, r) + i] : img[off_sec(t, r) + i]; if (sec[i] !== e) bad = bad + 1; end
            $display("[fdc] %s (unidad %0d, pista %0d, sector %02x): ST0 ST1 ST2 = %02x %02x %02x, C H R N = %02x %02x %02x %02x, %0d bytes distintos de 512", que, drv, t, r,
                     res[0], res[1], res[2], res[3], res[4], res[5], res[6], bad);
            if (bad != 0) begin errs = errs + 1; $display("  MAL: %s: los datos no coinciden con el .DSK", que); end
            if (res[0] != (8'h40 | drv) || res[1] != 8'h80 || res[2] != 8'h00 || res[3] != t || res[5] != r || res[6] != 8'h02) begin errs = errs + 1; $display("  MAL: %s: resultado distinto de una lectura normal (fin de cilindro, sin TC)", que); end
        end
    endtask

    // ------------------------------------------------------------------ guion
    integer i, n, bad, t0;
    reg [31:0] st_w;
    initial begin
        fast = $test$plusargs("FAST");
        #200 rst_n = 1'b1;
        carga("prueba.dsk", 0);
        carga("prueba2.dsk", 1);
        size_a = imgsz; gen_a = 1; size_b = 0; gen_b = 0;
        ctl_pon;
        // 1. el montaje de A
        t0 = $time;
        wait (ddr.ctl[8][31:0] == 32'h3143_4446 && ddr.ctl[8][47:32] == 16'd1);
        $display("[arm] montaje de A visto por el PL a los %0d us: estado %016x, ready = %b", ($time - t0) / 1000, ddr.ctl[8], ready);
        if (ready != 2'b01) begin errs = errs + 1; $display("  MAL: ready de las unidades"); end
        #200000;
        // 2. lecturas
        recal(0);
        comprueba_lectura("directorio", 0, 0, 8'hC1);
        comprueba_lectura("directorio", 0, 0, 8'hC4);
        comprueba_lectura("datos del programa", 0, 0, 8'hC5);
        seek(0, 3);
        comprueba_lectura("otra pista", 0, 3, 8'hC7);
        comprueba_lectura("otra pista", 0, 3, 8'hC9);
        // 3. escritura
        seek(0, 1);
        for (i = 0; i < 512; i = i + 1) sec[i] = (i ^ 8'h5A) & 8'hFF;
        write_sec(0, 1, 8'hC3);
        $display("[fdc] WRITE DATA pista 1 sector C3: ST0 ST1 ST2 = %02x %02x %02x", res[0], res[1], res[2]);
        if (res[0] != 8'h40 || res[1] != 8'h80) begin errs = errs + 1; $display("  MAL: la escritura da error (se espera el fin de cilindro de siempre, sin TC)"); end
        #300000;
        bad = 0;
        for (i = 0; i < 512; i = i + 1) if (ddr_byte(0, off_sec(1, 8'hC3) + i) !== ((i ^ 8'h5A) & 8'hFF)) bad = bad + 1;
        $display("[ddr] el sector escrito en la DDR: %0d bytes distintos de 512", bad);
        if (bad != 0) begin errs = errs + 1; $display("  MAL: la DDR no tiene lo escrito"); end
        bad = 0;                                           // y nada mas ha cambiado: el resto de la imagen sigue igual que el fichero
        for (i = 0; i < imgsz; i = i + 1) if (!(i >= off_sec(1, 8'hC3) && i < off_sec(1, 8'hC3) + 512) && ddr_byte(0, i) !== img[i]) bad = bad + 1;
        $display("[ddr] bytes de fuera del sector escrito que han cambiado: %0d", bad);
        if (bad != 0) begin errs = errs + 1; $display("  MAL: la escritura ha tocado otros sectores"); end
        $display("[estado] escrituras A = %0d, B = %0d; lba A minima = %0d, maxima = %0d (el sector cae en los bloques de 512 bytes %0d a %0d)", ddr.ctl[9][31:0], ddr.ctl[9][63:32],
                 ddr.ctl[10][31:0], ddr.ctl[10][63:32], off_sec(1, 8'hC3) / 512, (off_sec(1, 8'hC3) + 511) / 512);
        if (ddr.ctl[9][31:0] != (off_sec(1, 8'hC3) + 511) / 512 - off_sec(1, 8'hC3) / 512 + 1) begin errs = errs + 1; $display("  MAL: cuenta de escrituras de A"); end
        if (ddr.ctl[10][31:0] != off_sec(1, 8'hC3) / 512 || ddr.ctl[10][63:32] != (off_sec(1, 8'hC3) + 511) / 512) begin errs = errs + 1; $display("  MAL: rango de lba escrito"); end
        read_sec(0, 1, 8'hC3);
        bad = 0; for (i = 0; i < 512; i = i + 1) if (sec[i] !== ((i ^ 8'h5A) & 8'hFF)) bad = bad + 1;
        $display("[fdc] lectura del sector escrito: %0d bytes distintos", bad);
        if (bad != 0) begin errs = errs + 1; $display("  MAL: la lectura no devuelve lo escrito"); end
        ack_a = 1; ctl_pon; #6000000;                      // el ARM acusa: el rango sucio vuelve a cero
        $display("[estado] tras el acuse: lba A minima = %08x, maxima = %08x", ddr.ctl[10][31:0], ddr.ctl[10][63:32]);
        if (ddr.ctl[10][31:0] != 32'hFFFF_FFFF || ddr.ctl[10][63:32] != 32'd0) begin errs = errs + 1; $display("  MAL: el acuse no pone a cero el rango"); end
        // 4. la unidad B y la expulsion de A
        size_b = img2sz; gen_b = 1; ctl_pon;
        wait (ddr.ctl[8][63:48] == 16'd1);
        $display("[arm] montaje de B visto; ready = %b", ready);
        if (ready != 2'b11) begin errs = errs + 1; $display("  MAL: ready de las unidades tras montar B"); end
        #200000;
        recal(1);
        comprueba_lectura("directorio de B", 1, 0, 8'hC2);
        size_a = 0; gen_a = 2; ctl_pon;
        wait (ddr.ctl[8][47:32] == 16'd2);
        #200000;
        $display("[arm] A expulsada; ready = %b", ready);
        if (ready != 2'b10) begin errs = errs + 1; $display("  MAL: ready tras expulsar A"); end
        $display("[fdc] fin");
        if (errs == 0) $display("TB_OK"); else $display("TB_FAIL (%0d)", errs);
        $finish;
    end
    initial begin #(60000.0e6); $display("  MAL: tiempo agotado"); $display("TB_FAIL (tiempo)"); $finish; end
endmodule
