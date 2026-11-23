// ============================================================================
// Proyecto: Open Photonic GPU (OPGPU-TX-v1)
// Archivo: rtl/tb_opgpu_odd_controller_v2.tb
// Licencia: CC0 1.0 Universal (Dominio Público / Prior Art)
// Version: 2 — Testbench para opgpu_odd_controller_v2.v
// ============================================================================

timescale 1ns / 1ps

module tb_opgpu_odd_controller_v2;

    reg         clk;
    reg         rst_n;
    reg  [7:0]  bar0_addr;
    reg  [31:0] bar0_wdata;
    reg         bar0_we;
    wire [31:0] bar0_rdata;

    wire        odd_pilot_pulse;
    reg         odd_rx_valid;
    reg  [31:0] odd_rx_descriptor;
    wire        cross_loopback_en;
    wire        laser_main_en;
    wire        laser_vis_en;
    wire        laser_uv_en;

    // Instancia con timeout acelerado (100 ciclos) para simulación rápida
    opgpu_odd_controller_v2 #(
        .CLK_FREQ_HZ(100_000),
        .TIMEOUT_MS(1)         // 100 ciclos de reloj
    ) dut (
        .clk(clk),
        .rst_n(rst_n),
        .bar0_addr(bar0_addr),
        .bar0_wdata(bar0_wdata),
        .bar0_we(bar0_we),
        .bar0_rdata(bar0_rdata),
        .odd_pilot_pulse(odd_pilot_pulse),
        .odd_rx_valid(odd_rx_valid),
        .odd_rx_descriptor(odd_rx_descriptor),
        .cross_loopback_en(cross_loopback_en),
        .laser_main_en(laser_main_en),
        .laser_vis_en(laser_vis_en),
        .laser_uv_en(laser_uv_en)
    );

    // Generador de reloj de 100 MHz (periodo 10 ns)
    always #5 clk = ~clk;

    initial begin
        $dumpfile("opgpu_sim.vcd");
        $dumpvars(0, tb_opgpu_odd_controller_v2);

        // Inicialización
        clk = 0; rst_n = 0;
        bar0_addr = 0; bar0_wdata = 0; bar0_we = 0;
        odd_rx_valid = 0; odd_rx_descriptor = 32'd0;

        $display("=== INICIO SIMULACION OPGPU-TX FIRMWARE ===");

        // --- ESCENARIO A: Arranque sin tanque conectado ---
        #20 rst_n = 1;
        #1200; // Esperar a que venza el timeout (1000 ns)
        bar0_addr = 8'h00; #10;
        $display("[ESCENARIO A - Sin Tanque] REG_SYS_STATUS = 2'b%b | CrossLoopback = %b",
                 bar0_rdata[1:0], cross_loopback_en);

        // --- ESCENARIO B: Reinicio con Tanque de 8 Láminas conectado ---
        rst_n = 0; #20; rst_n = 1;
        wait(odd_pilot_pulse == 1'b1);
        #50; // Simular tiempo de vuelo de la fibra (50 ns)
        // Trama ODD: Flags=0x07, LinkBudget=16.5dB (0x42), Sheets=8 (0x08), Logic=FP(1), Arch=Acordeon(1)
        odd_rx_descriptor = 32'h0742_0811;
        odd_rx_valid = 1'b1;
        #30;

        // Leer Descriptor ODD por BAR0 (0x04)
        bar0_addr = 8'h04; #10;
        $display("[ESCENARIO B - Tanque OK]  REG_ODD_DESC   = 0x%h | Laminas = %0d",
                 bar0_rdata, bar0_rdata[15:8]);

        // Habilitar láser auxiliar de escritura Sb2S3 (Bit 0 en 0x10)
        bar0_addr = 8'h10; bar0_wdata = 32'h0000_0001; bar0_we = 1'b1; #10;
        bar0_we = 1'b0; #10;
        $display("[ESCENARIO B - Memoria M1] Laser Principal = %b | Laser 638nm (Sb2S3) = %b",
                 laser_main_en, laser_vis_en);

        // --- ESCENARIO C: Desconexión repentina de fibra (Hot-Unplug) ---
        odd_rx_valid = 1'b0;
        #20;
        bar0_addr = 8'h00; #10;
        $display("[ESCENARIO C - Corte Fibra] REG_SYS_STATUS = 2'b%b | Laser Principal = %b | Laser 638nm = %b",
                 bar0_rdata[1:0], laser_main_en, laser_vis_en);

        $display("=== FIN DE SIMULACION ===");
        $finish;
    end

endmodule
