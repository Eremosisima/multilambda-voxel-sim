// ============================================================================
// Proyecto: Open Photonic GPU (OPGPU-TX-v1)
// Archivo: rtl/opgpu_thermal_comp.v
// Licencia: CC0 1.0 Universal (Dominio Público / Prior Art)
// Version: 1
// ============================================================================

timescale 1ns / 1ps

module opgpu_thermal_comp (
    input  wire               clk,
    input  wire               rst_n,
    
    // Entradas del Tono Piloto WDM (muestreadas cada 10-100 us desde ADC)
    input  wire               pilot_valid,
    input  wire signed [15:0] cos_dphi,      // cos(Delta_Phi) en formato Q2.14 (1.0 = 16384)
    input  wire signed [15:0] sin_dphi,      // sin(Delta_Phi) en formato Q2.14

    // Flujo de Datos del Tensor Entrante (AXI-Stream simplificado)
    input  wire               s_axis_valid,
    input  wire signed [15:0] s_axis_w_real, // Componente en fase (Peso / Dato)
    input  wire signed [15:0] s_axis_w_imag, // Componente en cuadratura (0 para intensidad pura)

    // Flujo Compensado hacia Moduladores PAM-4 / WDM
    output reg                m_axis_valid,
    output reg  signed [15:0] m_axis_w_comp
);

    // Registros de retención para los coeficientes de la matriz inversa C^-1(dphi)
    reg signed [15:0] reg_cos;
    reg signed [15:0] reg_sin;

    // Productos intermedios de 32 bits (Q2.14 * Q2.14 = Q4.28)
    wire signed [31:0] prod_cos;
    wire signed [31:0] prod_sin;
    wire signed [31:0] sum_comp;

    // 1. Actualización del estado de deriva térmica desde el lazo PID / Tono Piloto
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            reg_cos <= 16'sd16384; // cos(0) = 1.0 (Identidad inicial)
            reg_sin <= 16'sd0;     // sin(0) = 0.0
        end else if (pilot_valid) begin
            reg_cos <= cos_dphi;
            reg_sin <= sin_dphi;
        end
    end

    // 2. Multiplicación Matricial Inversa (Pre-distorsión en dominio complejo)
    //    m = W_r * cos + W_i * sin  (rotación inversa por Delta_Phi, preservando +1/-1)
    assign prod_cos = s_axis_w_real * reg_cos;
    assign prod_sin = s_axis_w_imag * reg_sin;
    assign sum_comp = prod_cos + prod_sin;

    // 3. Truncamiento y saturación de Q4.28 de vuelta a Q2.14 (16 bits)
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            m_axis_valid  <= 1'b0;
            m_axis_w_comp <= 16'sd0;
        end else begin
            m_axis_valid <= s_axis_valid;
            if (s_axis_valid) begin
                // Desplazamiento de 14 bits para normalizar punto fijo
                m_axis_w_comp <= sum_comp[29:14];
            end
        end
    end

endmodule
