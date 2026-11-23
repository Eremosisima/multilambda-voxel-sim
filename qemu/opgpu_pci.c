/*
 * QEMU Virtual PCIe Device: Open Photonic GPU (OPGPU-TX)
 * Ubicación recomendada en árbol de código QEMU: hw/misc/opgpu_pci.c
 * Licencia: CC0 1.0 / GPLv2+ (compatible con QEMU)
 */

#include "qemu/osdep.h"
#include "hw/pci/pci_device.h"
#include "hw/qdev-properties.h"
#include "qemu/error-report.h"
#include "qemu/log.h"
#include "qom/object.h"

#define TYPE_OPGPU_PCI "opgpu-pci"
OBJECT_DECLARE_SIMPLE_TYPE(OpgpuPciState, OPGPU_PCI)

#define OPGPU_VENDOR_ID 0x1209
#define OPGPU_DEVICE_ID 0x0901

/* Mapa de Registros BAR0 */
#define REG_SYS_STATUS     0x00
#define REG_ODD_DESC       0x04
#define REG_OMCC_RING      0x08
#define REG_LASER_PID      0x0C
#define REG_MEM_AUX_CTRL   0x10
#define REG_MULTI_HOST_ARB 0x18

struct OpgpuPciState {
    PCIDevice parent_obj;
    MemoryRegion mmio;

    /* Registros internos */
    uint32_t sys_status;
    uint32_t odd_desc;
    uint32_t omcc_ring;
    uint32_t laser_pid;
    uint32_t mem_aux_ctrl;
    uint32_t multi_host_arb;

    /* Propiedades configurables por CLI de QEMU */
    bool tank_connected;
    uint32_t custom_odd;
};

static uint64_t opgpu_mmio_read(void *opaque, hwaddr addr, unsigned size)
{
    OpgpuPciState *s = opaque;

    switch (addr) {
    case REG_SYS_STATUS:
        return s->sys_status;
    case REG_ODD_DESC:
        return s->odd_desc;
    case REG_OMCC_RING:
        return s->omcc_ring;
    case REG_LASER_PID:
        return s->laser_pid;
    case REG_MEM_AUX_CTRL:
        return s->mem_aux_ctrl;
    case REG_MULTI_HOST_ARB:
        return s->multi_host_arb;
    default:
        qemu_log_mask(LOG_GUEST_ERROR, "OPGPU: Lectura fuera de rango en 0x%" HWADDR_PRIx "\n", addr);
        return 0;
    }
}

static void opgpu_mmio_write(void *opaque, hwaddr addr, uint64_t val, unsigned size)
{
    OpgpuPciState *s = opaque;

    switch (addr) {
    case REG_OMCC_RING:
        s->omcc_ring = (uint32_t)val;
        qemu_log_mask(LOG_TRACE, "OPGPU: Cola DMA OMCC actualizada -> 0x%08x\n", s->omcc_ring);
        break;
    case REG_LASER_PID:
        s->laser_pid = (uint32_t)val;
        break;
    case REG_MEM_AUX_CTRL:
        /* Bloqueo de seguridad: ignorar láseres auxiliares si no hay tanque */
        if (s->sys_status == 0x01) {
            s->mem_aux_ctrl = (uint32_t)(val & 0x03);
            info_report("OPGPU: Láseres auxiliares -> 638nm(Sb2S3)=%d, 365nm(M3)=%d",
                        s->mem_aux_ctrl & 1, (s->mem_aux_ctrl >> 1) & 1);
        } else {
            warn_report("OPGPU: Intento de encender láseres auxiliares sin tanque activo");
        }
        break;
    case REG_MULTI_HOST_ARB:
        s->multi_host_arb = (uint32_t)val;
        break;
    default:
        qemu_log_mask(LOG_GUEST_ERROR, "OPGPU: Escritura inválida o Read-Only en 0x%" HWADDR_PRIx "\n", addr);
        break;
    }
}

static const MemoryRegionOps opgpu_mmio_ops = {
    .read = opgpu_mmio_read,
    .write = opgpu_mmio_write,
    .endianness = DEVICE_LITTLE_ENDIAN,
    .valid = {
        .min_access_size = 4,
        .max_access_size = 4,
    },
};

static void opgpu_pci_realize(PCIDevice *pci_dev, Error **errp)
{
    OpgpuPciState *s = OPGPU_PCI(pci_dev);

    /* Simular autodescubrimiento óptico pasivo (ODD) al encender */
    if (s->tank_connected) {
        s->sys_status = 0x01; /* ST_NORMAL_TANK */
        s->odd_desc   = s->custom_odd;
    } else {
        s->sys_status = 0x02; /* ST_CROSS_LOOPBACK */
        s->odd_desc   = 0xDEADBEEF;
    }

    memory_region_init_io(&s->mmio, OBJECT(s), &opgpu_mmio_ops, s, "opgpu-bar0", 4096);
    pci_register_bar(pci_dev, 0, PCI_BASE_ADDRESS_SPACE_MEMORY, &s->mmio);
}

static Property opgpu_properties[] = {
    DEFINE_PROP_BOOL("tank", OpgpuPciState, tank_connected, true),
    /* Por defecto: 8 láminas (0x08), Membranas FP (1), Acordeón (1), 16.5dB (0x42) */
    DEFINE_PROP_UINT32("odd", OpgpuPciState, custom_odd, 0x07420811),
    DEFINE_PROP_END_OF_LIST(),
};

static void opgpu_class_init(ObjectClass *klass, void *data)
{
    DeviceClass *dc = DEVICE_CLASS(klass);
    PCIDeviceClass *k = PCI_DEVICE_CLASS(klass);

    k->realize   = opgpu_pci_realize;
    k->vendor_id = OPGPU_VENDOR_ID;
    k->device_id = OPGPU_DEVICE_ID;
    k->revision  = 0x01;
    k->class_id  = PCI_CLASS_PROCESSOR_CO; /* Coprocesador */

    dc->desc = "Open Photonic GPU Transducer Card (OPGPU-TX)";
    device_class_set_props(dc, opgpu_properties);
}

static const TypeInfo opgpu_info = {
    .name          = TYPE_OPGPU_PCI,
    .parent        = TYPE_PCI_DEVICE,
    .instance_size = sizeof(OpgpuPciState),
    .class_init    = opgpu_class_init,
    .interfaces    = (InterfaceInfo[]) {
        { INTERFACE_PCIE_DEVICE },
        { }
    },
};

static void opgpu_register_types(void)
{
    type_register_static(&opgpu_info);
}

type_init(opgpu_register_types)
