import numpy as np
import matplotlib.pyplot as plt
from scipy.linalg import eigh_tridiagonal

# Configuración estética para gráficas de publicación científica
plt.rcParams.update({
    'font.size': 10,
    'axes.titlesize': 11,
    'axes.labelsize': 10,
    'figure.dpi': 150
})

def simular_opgpu():
    fig, axes = plt.subplots(1, 3, figsize=(15, 4.5))
    fig.suptitle('Validación Computacional Open Photonic GPU (OPGPU) - Física y Óptica',
                 fontsize=13, fontweight='bold', y=1.02)

    # =========================================================================
    # PANEL 1: INTERDIFUSIÓN FICKIANA Y PERFIL DE ÍNDICE GRADUAL (GRIN)
    # =========================================================================
    ax1 = axes[0]
    z = np.linspace(-6, 6, 500)  # Eje vertical en micrómetros (um)
    D_eff = 2.5e-12 * 1e12       # Coeficiente de difusión en um^2/s (2.5 um^2/s)
    n_clad = 1.40                # Índice PDMS
    delta_n = 0.12               # Contraste máximo del núcleo fluorado (n_core = 1.52)

    tiempos = [1.0, 4.0, 16.0]   # Tiempos de reposo previos al disparo UV/Vis (s)
    colores = ['#1f77b4', '#2ca02c', '#d62728']

    for t, col in zip(tiempos, colores):
        sigma_z = np.sqrt(2 * D_eff * t)
        # Perfil gaussiano de concentración del complejo EDA [D...A]
        n_profile = n_clad + delta_n * np.exp(-0.5 * (z / sigma_z)**2)
        ax1.plot(z, n_profile, label=f'$t_{{diff}} = {t:.0f}\\,$s ($\\delta_z \\approx {2*sigma_z:.1f}\\,\\mu$m)',
                 color=col, linewidth=2)

    ax1.axhline(1.48, color='gray', linestyle=':', linewidth=1, label='Índice fibra SMF-28 (1.48)')
    ax1.set_title('1. Perfil GRIN por Fotopolimerización EDA')
    ax1.set_xlabel('Posición vertical $z$ ($\\mu$m)')
    ax1.set_ylabel('Índice de refracción $n(z)$')
    ax1.grid(True, alpha=0.3)
    ax1.legend(fontsize=8.5, loc='upper right')

    # =========================================================================
    # PANEL 2: CONFINAMIENTO MODAL EN BANDA C (1550 nm) - GUÍA DE 4 um
    # =========================================================================
    ax2 = axes[1]
    lam = 1.550                  # Longitud de onda en um (1550 nm)
    k0 = 2 * np.pi / lam
    dz = z[1] - z[0]

    # Perfil de índice para t_diff = 2.0 s (Núcleo ~ 4.5 um)
    sigma_opt = np.sqrt(2 * D_eff * 2.0)
    n_z = n_clad + delta_n * np.exp(-0.5 * (z / sigma_opt)**2)

    # Resolución de ecuación de Helmholtz 1D por diferencias finitas
    diag = (k0 * n_z)**2 - 2.0 / (dz**2)
    off_diag = np.ones(len(z) - 1) / (dz**2)

    # Calcular los 2 modos más altos (fundamental TE0 y primer orden TE1)
    eigvals, eigvecs = eigh_tridiagonal(diag, off_diag, select='i',
                                        select_range=(len(z)-2, len(z)-1))

    mode_0 = eigvecs[:, 1] / np.max(np.abs(eigvecs[:, 1]))
    n_eff_0 = np.sqrt(eigvals[1]) / k0

    ax2_twin = ax2.twinx()
    ax2.plot(z, mode_0**2, color='#0055aa', linewidth=2.2, label=f'Intensidad $|E_0|^2$ ($n_{{eff}}={n_eff_0:.3f}$)')
    ax2.fill_between(z, 0, mode_0**2, color='#0055aa', alpha=0.15)
    ax2_twin.plot(z, n_z, color='#ff7f0e', linestyle='--', linewidth=1.5, label='Perfil $n(z)$')

    ax2.set_title('2. Confinamiento Óptico (@ 1550 nm)')
    ax2.set_xlabel('Posición vertical $z$ ($\\mu$m)')
    ax2.set_ylabel('Intensidad Normalizada $|E|^2$', color='#0055aa')
    ax2_twin.set_ylabel('Índice $n(z)$', color='#ff7f0e')
    ax2.set_ylim(0, 1.1)
    ax2_twin.set_ylim(1.38, 1.55)
    ax2.grid(True, alpha=0.3)
    ax2.legend(loc='upper left', fontsize=8.5)

    # =========================================================================
    # PANEL 3: LÓGICA TERNARIA CONSERVATIVA EN CAVIDAD FABRY-PÉROT
    # =========================================================================
    ax3 = axes[2]
    d_cav = np.linspace(0.1, 3.5, 1000) # Desplazamiento membrana en um
    n_eff = 1.48
    R = 0.65                            # Reflectividad efectiva de micro-membrana
    F = 4 * R / (1 - R)**2              # Coeficiente de Finesse

    # Desfase óptico (Ecuación Sección 3.2)
    dphi = (4 * np.pi * n_eff * d_cav) / lam

    # Transmitancia de Airy en cavidad Fabry-Pérot
    T_fp = 1.0 / (1.0 + F * np.sin(dphi / 2.0)**2)

    # Zona de acoplamiento evanescente (decae exponencialmente fuera de 2*lambda)
    coupling_envelope = np.exp(-np.maximum(0, d_cav - 1.5) / 0.6)
    T_eff = 1.0 - coupling_envelope * (1.0 - T_fp)

    ax3.plot(d_cav, T_eff, color='#6a0dad', linewidth=2)

    # Marcar puntos operativos de Lógica Ternaria (+1, -1, 0/Z)
    d_plus1  = 2 * lam / (2 * n_eff)       # ~1.05 um (Constructiva)
    d_minus1 = 3 * lam / (4 * n_eff)       # ~0.78 um (Destructiva)
    d_zero   = 3.2                         # > 2*lambda (Bypass transparente)

    ax3.scatter([d_plus1, d_minus1, d_zero], [1.0, 0.075, 0.99],
                color=['#2ca02c', '#d62728', '#1f77b4'], zorder=5, s=60)

    ax3.annotate('+1 (Alto)\nConstructiva', xy=(d_plus1, 1.0), xytext=(d_plus1+0.15, 0.85),
                 arrowprops=dict(arrowstyle='->', color='#2ca02c'), fontsize=8.5, fontweight='bold', color='#2ca02c')
    ax3.annotate('-1 (Bajo)\nDestructiva', xy=(d_minus1, 0.08), xytext=(d_minus1+0.25, 0.15),
                 arrowprops=dict(arrowstyle='->', color='#d62728'), fontsize=8.5, fontweight='bold', color='#d62728')
    ax3.annotate('0 / Z (Bypass)\nFuera de campo', xy=(d_zero, 0.98), xytext=(2.2, 0.72),
                 arrowprops=dict(arrowstyle='->', color='#1f77b4'), fontsize=8.5, fontweight='bold', color='#1f77b4')

    ax3.set_title('3. Lógica Ternaria por Membrana FP')
    ax3.set_xlabel('Distancia de cavidad $d$ ($\\mu$m)')
    ax3.set_ylabel('Transmitancia Óptica $T(d)$')
    ax3.set_ylim(-0.05, 1.15)
    ax3.grid(True, alpha=0.3)

    plt.tight_layout()
    plt.savefig('opgpu_validation_plots.png', bbox_inches='tight', dpi=300)
    print("Gráfica generada con éxito: opgpu_validation_plots.png")

if __name__ == '__main__':
    simular_opgpu()
