// ============================================================================
// Proyecto: Open Photonic GPU (OPGPU-TX-v1)
// Archivo: rtl/opgpu_odd_controller_v2.v
// Licencia: CC0 1.0 Universal (Dominio Público / Prior Art)
// Version: 2 — Firmware propuesto (mapa BAR0 con 0x18 REG_MULTI_HOST_ARB)
// ============================================================================

timescale 1ns / 1ps

module opgpu_odd_controller_v2 #(
    parameter CLK_FREQ_HZ = 100_000_000, // Reloj base de 100 MHz
    parameter TIMEOUT_MS  = 10           // 10 ms de espera según especificación
)(
    input  wire        clk,
    input  wire        rst_n,

    // Interfaz simplificada de Registros PCIe BAR0
    input  wire [7:0]  bar0_addr,
    input  wire [31:0] bar0_wdata,
    input  wire        bar0_we,
    output reg  [31:0] bar0_rdata,

    // Control del Front-End Óptico y Matriz de Conmutación
    output reg         odd_pilot_pulse,    // Pulso piloto de interrogación FBG
    input  wire        odd_rx_valid,       // Señal de retorno óptico detectado
    input  wire [31:0] odd_rx_descriptor,  // Trama de 32 bits leída desde el tanque
    output reg         cross_loopback_en,  // 0: Modo Normal (Tanque), 1: TX1->RX2
    output reg         laser_main_en,      // Habilitación láseres Banda C (1550 nm)
    output reg         laser_vis_en,       // Bit 0 REG_MEM_AUX_CTRL (638 nm Sb2S3)
    output reg         laser_uv_en         // Bit 1 REG_MEM_AUX_CTRL (365 nm M3)
);

    // Cálculo de ciclos para el timeout de 10 ms
    localparam integer TIMEOUT_CYCLES = (CLK_FREQ_HZ / 1000) * TIMEOUT_MS;

    // Estados de la Máquina de Estados (REG_SYS_STATUS[1:0])
    localparam [1:0] ST_INIT           = 2'b00;
    localparam [1:0] ST_NORMAL_TANK    = 2'b01;
    localparam [1:0] ST_CROSS_LOOPBACK = 2'b10;
    localparam [1:0] ST_SAFETY_CUTOFF  = 2'b11;

    reg [1:0]  sys_status;
    reg [31:0] reg_odd_desc;
    reg [31:0] reg_omcc_ring;
    reg [31:0] reg_laser_pid;
    reg [31:0] reg_mem_aux_ctrl;
    reg [31:0] reg_multi_host_arb;
    reg [31:0] timeout_cnt;

    // Decodificación rápida de campos ODD para validación
    wire [7:0] sheet_count = odd_rx_descriptor[15:8];

    // 1. Máquina de Estados Principal y Seguridad Óptica
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            sys_status        <= ST_INIT;
            reg_odd_desc      <= 32'h0000_0000;
            timeout_cnt       <= 32'd0;
            odd_pilot_pulse   <= 1'b0;
            cross_loopback_en <= 1'b0;
            laser_main_en     <= 1'b0;
        end else begin
            case (sys_status)
                ST_INIT: begin
                    // Emitir pulso piloto de interrogación en los primeros ciclos
                    odd_pilot_pulse <= (timeout_cnt < 32'd10) ? 1'b1 : 1'b0;

                    if (odd_rx_valid && (sheet_count >= 8'd1) && (sheet_count <= 8'd32)) begin
                        // Firma ODD válida detectada -> Entrar a Modo Normal
                        reg_odd_desc      <= odd_rx_descriptor;
                        sys_status        <= ST_NORMAL_TANK;
                        cross_loopback_en <= 1'b0;
                        laser_main_en     <= 1'b1;
                    end else if (timeout_cnt >= TIMEOUT_CYCLES) begin
                        // Sin respuesta tras 10 ms -> Conmutar a Modo Prueba Cross-Loopback
                        // Nota: 0x04 REG_ODD_DESC es de solo lectura (R) según especificación
                        sys_status        <= ST_CROSS_LOOPBACK;
                        cross_loopback_en <= 1'b1;
                        laser_main_en     <= 1'b1; // Potencia segura atenuada (12 dB)
                    end else begin
                        timeout_cnt <= timeout_cnt + 1'b1;
                    end
                end

                ST_NORMAL_TANK: begin
                    odd_pilot_pulse <= 1'b0;
                    // Monitoreo continuo de enlace: corte inmediato si se desconecta fibra
                    if (!odd_rx_valid) begin
                        sys_status    <= ST_SAFETY_CUTOFF;
                        laser_main_en <= 1'b0;
                    end
                end

                ST_CROSS_LOOPBACK: begin
                    odd_pilot_pulse <= 1'b0;
                    // Permanece en autodiagnóstico hasta reinicio o comando por BAR0
                end

                ST_SAFETY_CUTOFF: begin
                    // Estado enclavado de seguridad ocular y térmica
                    laser_main_en     <= 1'b0;
                    cross_loopback_en <= 1'b0;
                end
            endcase
        end
    end

    // 2. Escritura de Registros PCIe BAR0
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            reg_omcc_ring      <= 32'd0;
            reg_laser_pid      <= 32'd0;
            reg_mem_aux_ctrl   <= 32'd0;
            reg_multi_host_arb <= 32'd0;
        end else if (bar0_we) begin
            case (bar0_addr)
                8'h08: reg_omcc_ring      <= bar0_wdata;
                8'h0C: reg_laser_pid      <= bar0_wdata;
                8'h10: reg_mem_aux_ctrl   <= bar0_wdata;
                8'h18: reg_multi_host_arb <= bar0_wdata;
                default: ; // Registros 0x00 y 0x04 son de solo lectura (R)
            endcase
        end
    end

    // Salidas de láseres auxiliares bloqueadas si hay corte de seguridad
    always @(*) begin
        if (sys_status == ST_NORMAL_TANK) begin
            laser_vis_en = reg_mem_aux_ctrl[0]; // 638 nm para escritura Sb2S3
            laser_uv_en  = reg_mem_aux_ctrl[1]; // 365 nm para calibración M3
        end else begin
            laser_vis_en = 1'b0;
            laser_uv_en  = 1'b0;
        end
    end

    // 3. Lectura Combinacional de Registros PCIe BAR0
    always @(*) begin
        case (bar0_addr)
            8'h00: bar0_rdata = {30'd0, sys_status};
            8'h04: bar0_rdata = reg_odd_desc;
            8'h08: bar0_rdata = reg_omcc_ring;
            8'h0C: bar0_rdata = reg_laser_pid;
            8'h10: bar0_rdata = reg_mem_aux_ctrl;
            8'h18: bar0_rdata = reg_multi_host_arb;
            default: bar0_rdata = 32'h0000_0000;
        endcase
    end

endmodule
