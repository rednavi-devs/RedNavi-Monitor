// SPDX-License-Identifier: BSD-3-Clause
#include "rednavi_telemetry.h"

#include <IOKit/IOKitLib.h>
#include <VideoToolbox/VideoToolbox.h>
#include <mach/mach.h>
#include <stdlib.h>
#include <string.h>

struct rn_tel_handle {
    io_connect_t conn;
    uint64_t entry_id;
};

rn_tel_handle_t *rn_tel_open(uint64_t entry_id, int32_t *out_kr) {
    CFMutableDictionaryRef matching = NULL;
    if (entry_id != 0) {
        matching = IORegistryEntryIDMatching(entry_id);
    } else {
        matching = IOServiceMatching("RedNaviProbe");
    }
    if (!matching) {
        if (out_kr) *out_kr = kIOReturnNoMemory;
        return NULL;
    }

    io_service_t svc = IOServiceGetMatchingService(kIOMainPortDefault, matching);
    if (!svc) {
        if (out_kr) *out_kr = kIOReturnNotFound;
        return NULL;
    }

    io_connect_t conn = MACH_PORT_NULL;
    kern_return_t kr = IOServiceOpen(svc, mach_task_self(), RN_UC_TYPE_CONTROL, &conn);
    IOObjectRelease(svc);
    if (kr != KERN_SUCCESS || conn == MACH_PORT_NULL) {
        if (out_kr) *out_kr = (int32_t)kr;
        return NULL;
    }

    rn_tel_handle_t *h = (rn_tel_handle_t *)calloc(1, sizeof(rn_tel_handle_t));
    if (!h) {
        IOServiceClose(conn);
        if (out_kr) *out_kr = kIOReturnNoMemory;
        return NULL;
    }
    h->conn = conn;
    h->entry_id = entry_id;
    if (out_kr) *out_kr = KERN_SUCCESS;
    return h;
}

void rn_tel_close(rn_tel_handle_t *h) {
    if (!h) return;
    if (h->conn != MACH_PORT_NULL) {
        IOServiceClose(h->conn);
        h->conn = MACH_PORT_NULL;
    }
    free(h);
}

int32_t rn_tel_caps(rn_tel_handle_t *h, struct rn_uc_caps *out_caps) {
    if (!h || h->conn == MACH_PORT_NULL || !out_caps) return kIOReturnBadArgument;
    memset(out_caps, 0, sizeof(*out_caps));
    size_t out_size = sizeof(*out_caps);
    kern_return_t kr = IOConnectCallStructMethod(h->conn, RN_UC_CAPS, NULL, 0, out_caps, &out_size);
    if (kr == KERN_SUCCESS && out_size != sizeof(*out_caps)) {
        return kIOReturnBadArgument;
    }
    return (int32_t)kr;
}

int32_t rn_tel_smu_read(rn_tel_handle_t *h, uint32_t refresh_tables, struct rn_uc_smu_telemetry *out_tel) {
    if (!h || h->conn == MACH_PORT_NULL || !out_tel) return kIOReturnBadArgument;
    struct rn_uc_smu_telemetry_req req;
    memset(&req, 0, sizeof(req));
    req.flags = refresh_tables ? RN_SMU_TELEMETRY_REFRESH_TABLES : 0u;
    memset(out_tel, 0, sizeof(*out_tel));
    size_t out_size = sizeof(*out_tel);
    kern_return_t kr = IOConnectCallStructMethod(
        h->conn, RN_UC_SMU_TELEMETRY,
        &req, sizeof(req),
        out_tel, &out_size);
    if (kr == KERN_SUCCESS && out_size != sizeof(*out_tel)) {
        return kIOReturnBadArgument;
    }
    return (int32_t)kr;
}

int32_t rn_vt_is_hw_decode_supported(uint32_t codec_fourcc) {
    return VTIsHardwareDecodeSupported((CMVideoCodecType)codec_fourcc) ? 1 : 0;
}
