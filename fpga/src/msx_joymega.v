/*
--
-- msx_joymega.v
-- JOYMEGA emulation by Ducasp (github.com/ducasp), adapted for MSXimus.
--
-- Original: "Joymega emulation" block of top.sv
--   MC2P Original TOP by Victor Trucco
--   MC2P 3.9 Top by Ducasp
--   https://github.com/ducasp/MSX-Development/blob/50f70be7bcd2415b30b7b309293f77dc89e95127/FPGA/ocm-pld%20v3.9x/ocm_sm/init_mc2p/src_addons/top.sv#L311-L548
--
-- All rights reserved
--
-- Redistribution and use in source and synthezised forms, with or without
-- modification, are permitted provided that the following conditions are met:
--
-- Redistributions of source code must retain the above copyright notice,
-- this list of conditions and the following disclaimer.
--
-- Redistributions in synthesized form must reproduce the above copyright
-- notice, this list of conditions and the following disclaimer in the
-- documentation and/or other materials provided with the distribution.
--
-- Neither the name of the author nor the names of other contributors may
-- be used to endorse or promote products derived from this software without
-- specific prior written permission.
--
-- THIS CODE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS"
-- AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO,
-- THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR
-- PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE AUTHOR OR CONTRIBUTORS BE
-- LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR
-- CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF
-- SUBSTITUTE GOODS OR SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS
-- INTERRUPTION) HOWEVER CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN
-- CONTRACT, STRICT LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE)
-- ARISING IN ANY WAY OUT OF THE USE OF THIS SOFTWARE, EVEN IF ADVISED OF THE
-- POSSIBILITY OF SUCH DAMAGE.
--
-- You are responsible for any legal issues arising from your use of this code.
--
*/
// ============================================================================
//  QUE HACE (MSXimus, 14/12/2026)
//
//  Un mando USB (palabra SNES de 12 bits del companion) se ve en un puerto de
//  joystick del MSX como un mando de Mega Drive de 3 o 6 botones enchufado con
//  un JOYMEGA (adaptador pasivo de FRS: pin 8 del MSX -> inversor -> TH del
//  mando). Una instancia por puerto.
//
//  Con el pin 8 a 0 (reposo) el puerto es un joystick MSX normal: la cruceta y
//  B/C del Mega Drive como disparos 1/2. Cada flanco del pin 8 avanza el
//  estado (tabla de abajo); la firma "izquierda + derecha a la vez" con el pin
//  8 a 1 es lo que delata al mando Mega Drive.
//
//    estado  pin 8   R#14 b0..b3 (U D L R)   b4 TrigA   b5 TrigB
//    0,2,4     0       U  D  L  R              B          C
//    1,3       1       U  D  pul pul           A          Start
//    5         1       pul pul pul pul         A          Start   (solo 6 botones)
//    6         0       Z  Y  X  Mode           B          C       (solo 6 botones)
//    7         1       -  -  -  -              A          Start   (solo 6 botones)
//  ("pul" = se ve pulsado; "-" = suelto)
//
//  Con 6 botones el estado da la vuelta 7 -> 0 y un temporizador de 1,6 ms
//  devuelve la maquina al reposo (0 o 1 segun el nivel del pin 8), como el
//  mando de verdad. Con 3 botones solo alterna 0 / 1.
//
//  Cambios respecto al original de ducasp:
//   - un puerto por instancia, sin la lectura del mando Mega Drive por DB9
//     (aqui los botones llegan ya leidos del USB) ni el caso Master System;
//   - el temporizador se calcula con CLK_HZ (1,6 ms a 54 MHz = 17 bits);
//   - el temporizador arranca en el primer flanco desde CUALQUIER estado de
//     reposo (el original solo desde el estado 0): si un programa deja el pin
//     8 a 1, la maquina vuelve a sincronizarse igual;
//   - mode = 0 apaga la emulacion (el top usa el joystick MSX de siempre).
//
//  Mapeo SNES -> Mega Drive (activo alto en la entrada). El boton que en el
//  modo MSX es el disparo A sigue siendo el disparo A en reposo:
//    MD B (TrigA) <- SNES A     MD C (TrigB) <- SNES B     MD A <- SNES Y
//    MD X <- SNES L             MD Y <- SNES X             MD Z <- SNES R
//    MD Start <- Start          MD Mode <- Select
// ============================================================================
`default_nettype none

module msx_joymega #(
    parameter integer CLK_HZ = 54_000_000
) (
    input  wire        clk,
    input  wire        rst_n,
    input  wire [1:0]  mode,      // 0 = apagado, 1 = 3 botones, 2/3 = 6 botones
    input  wire        strobe,    // pin 8 del puerto (R#15 bit 4 o bit 5)
    input  wire [11:0] snes,      // bit 11 R, 10 L, 9 X, 8 A, 7 der, 6 izq, 5 abajo, 4 arriba, 3 Start, 2 Select, 1 Y, 0 B
    output reg  [5:0]  r14        // {TrigB, TrigA, der, izq, abajo, arriba}, activo BAJO (orden de R#14)
);
    localparam integer TIMECLK = (CLK_HZ / 1000) * 16 / 10;   // 1,6 ms
    localparam integer TW = $clog2(TIMECLK + 1);

    // --- botones del Mega Drive, activo alto -------------------------------
    wire md_u = snes[4],  md_d = snes[5],  md_l = snes[6],  md_r = snes[7];
    wire md_a = snes[1],  md_b = snes[8],  md_c = snes[0];
    wire md_x = snes[10], md_y = snes[9],  md_z = snes[11];
    wire md_s = snes[3],  md_m = snes[2];

    wire six = mode[1];
    wire on  = (mode != 2'd0);

    reg [2:0]    state = 3'd0;
    reg          str_j = 1'b0;
    reg          frst  = 1'b0;      // temporizador en marcha
    reg [TW-1:0] delay = {TW{1'b0}};
    reg [1:0]    mode_q = 2'd0;

    always @(posedge clk) begin
        mode_q <= mode;
        if (!rst_n || !on || mode != mode_q) begin
            // reposo: el estado sigue al nivel del pin 8
            state <= {2'b00, strobe};
            str_j <= strobe;
            frst  <= 1'b0;
            delay <= {TW{1'b0}};
        end else begin
            if (delay != {TW{1'b0}})
                delay <= delay - 1'b1;

            if (six && frst && delay == {TW{1'b0}}) begin
                // fin del plazo: vuelta al reposo sin contar esto como flanco
                frst  <= 1'b0;
                state <= {2'b00, strobe};
            end else if (str_j != strobe) begin
                if (six) begin
                    if (!frst) begin
                        delay <= TIMECLK[TW-1:0];
                        frst  <= 1'b1;
                    end
                    state <= state + 3'd1;          // 7 -> 0 solo
                end else begin
                    state <= {2'b00, ~state[0]};
                end
            end
            str_j <= strobe;
        end
    end

    // --- salida (activo alto aqui; se niega al final) ----------------------
    reg [5:0] o;  // {TrigB, TrigA, R, L, D, U}
    always @(*) begin
        case (state)
            3'd0, 3'd2, 3'd4: o = {md_c, md_b, md_r, md_l, md_d, md_u};
            3'd1, 3'd3:       o = {md_s, md_a, 1'b1, 1'b1, md_d, md_u};
            3'd5:             o = {md_s, md_a, 1'b1, 1'b1, 1'b1, 1'b1};
            3'd6:             o = {md_c, md_b, md_m, md_x, md_y, md_z};
            default:          o = {md_s, md_a, 1'b0, 1'b0, 1'b0, 1'b0};
        endcase
    end

    always @(posedge clk)
        r14 <= ~o;

endmodule

`default_nettype wire
