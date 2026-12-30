// SPDX-License-Identifier: BSD-3-Clause
// Privileged CLI helper bundled in RedNaviMonitor.app/Contents/Helpers/rednavi-dpm-ctl.
// Performs strictly validated RN_UC_SMU_DPM_SET calls over RN_UC_TYPE_CONTROL and prints JSON.
#include <IOKit/IOKitLib.h>
#include <errno.h>
#include <mach/mach.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "rn_uapi_compat.h"

static int parse_u32(const char *s, uint32_t *out) {
    if (!s || !*s) return 0;
    errno = 0;
    char *end = NULL;
    unsigned long v = strtoul(s, &end, 10);
    if (errno != 0 || end == s || *end != '\0' || v > 0xffffffffUL) return 0;
    *out = (uint32_t)v;
    return 1;
}

static void print_err_json(const char *code, uint32_t kr, const char *detail) {
    printf("{\"ok\":false,\"code\":\"%s\",\"kr\":%u,\"detail\":\"%s\"}\n",
           code, kr, detail ? detail : "");
}

static kern_return_t apply_dpm(io_connect_t conn, uint32_t flags, uint32_t min_val, uint32_t max_val,
                               struct rn_uc_smu_dpm_set_resp *resp) {
    struct rn_uc_smu_dpm_set_req req;
    memset(&req, 0, sizeof(req));
    req.flags = flags;
    req.min_mhz = min_val;
    req.max_mhz = max_val;
    memset(resp, 0, sizeof(*resp));
    size_t resp_size = sizeof(*resp);
    return IOConnectCallStructMethod(conn, RN_UC_SMU_DPM_SET, &req, sizeof(req), resp, &resp_size);
}

int main(int argc, char **argv) {
    if (argc < 2) {
        print_err_json("usage", 0, "Commands: probe | reset | gov-on [floor ceil] | gov-off | gfx-range <min> <max> | ppt <watts> | preset <silent|silent-fixed|balanced|perf|perf-fixed> <min_mhz> <max_mhz> <ppt_w>");
        return 2;
    }

    const char *cmd = argv[1];
    io_service_t svc = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("RedNaviProbe"));
    if (!svc) {
        print_err_json("no_service", 0, "RedNaviProbe service not found");
        return 1;
    }

    io_connect_t conn = MACH_PORT_NULL;
    kern_return_t kr = IOServiceOpen(svc, mach_task_self(), RN_UC_TYPE_CONTROL, &conn);
    IOObjectRelease(svc);
    if (kr != KERN_SUCCESS || conn == MACH_PORT_NULL) {
        print_err_json("open_failed", (uint32_t)kr, "IOServiceOpen(RN_UC_TYPE_CONTROL) failed");
        return 1;
    }

    struct rn_uc_caps caps;
    memset(&caps, 0, sizeof(caps));
    size_t caps_size = sizeof(caps);
    kr = IOConnectCallStructMethod(conn, RN_UC_CAPS, NULL, 0, &caps, &caps_size);
    if (kr != KERN_SUCCESS) {
        IOServiceClose(conn);
        print_err_json("caps_failed", (uint32_t)kr, "RN_UC_CAPS failed");
        return 1;
    }

    if (strcmp(cmd, "probe") == 0) {
        struct rn_uc_smu_telemetry_req treq;
        struct rn_uc_smu_telemetry tel;
        memset(&treq, 0, sizeof(treq));
        memset(&tel, 0, sizeof(tel));
        size_t tsize = sizeof(tel);
        kern_return_t tkr = IOConnectCallStructMethod(conn, RN_UC_SMU_TELEMETRY, &treq, sizeof(treq), &tel, &tsize);
        IOServiceClose(conn);
        printf("{\"ok\":true,\"caps\":%u,\"tel_kr\":%u,\"valid_mask\":%u,"
               "\"smu_ver\":%u,\"if_ver\":%u,\"gfx_mhz\":%u,\"hotspot_c\":%u,\"fan_rpm\":%u,"
               "\"gov_enabled\":%u,\"soft_min\":%u,\"soft_max\":%u,\"hw_min\":%u,\"hw_max\":%u,\"ppt_ac\":%u}\n",
               caps.caps, (uint32_t)tkr, tel.valid_mask,
               tel.smu_version, tel.driver_if_version,
               tel.curr_gfxclk_mhz, tel.temp_hotspot_c, tel.avg_fan_rpm,
               tel.gov_enabled, tel.active_gfxclk_soft_min_mhz, tel.active_gfxclk_soft_max_mhz,
               tel.dpm_gfx_min_mhz, tel.dpm_gfx_max_mhz, tel.pp_ppt_limit_ac_w);
        return 0;
    }

    if ((caps.caps & RN_CAP_SMU_DPM_SET) == 0u) {
        IOServiceClose(conn);
        print_err_json("unsupported", 0, "RN_CAP_SMU_DPM_SET is not enabled on this driver");
        return 1;
    }

    struct rn_uc_smu_dpm_set_resp resp;
    memset(&resp, 0, sizeof(resp));
    int ppt_attempted = 0;
    kern_return_t ppt_kr = KERN_SUCCESS;
    uint32_t ppt_applied = 0u;
    int32_t ppt_rc = 0;
    uint32_t ppt_resp = 0u;

    if (strcmp(cmd, "reset") == 0) {
        // Optional PPT restore if provided
        kr = apply_dpm(conn, RN_SMU_DPM_SET_GFX_RANGE, 0u, 0u, &resp);
        if (kr == KERN_SUCCESS && argc >= 3) {
            uint32_t w = 0u;
            if (parse_u32(argv[2], &w) && w >= 50u && w <= 220u) {
                struct rn_uc_smu_dpm_set_resp presp;
                ppt_attempted = 1;
                ppt_kr = apply_dpm(conn, RN_SMU_DPM_SET_PPT_LIMIT, w, 0u, &presp);
                ppt_applied = presp.applied_min_mhz;
                ppt_rc = presp.soft_min_rc;
                ppt_resp = (uint32_t)presp.soft_max_rc;
            }
        }
    } else if (strcmp(cmd, "gov-off") == 0) {
        kr = apply_dpm(conn, RN_SMU_DPM_SET_GOV_DISABLE, 0u, 0u, &resp);
    } else if (strcmp(cmd, "gov-on") == 0) {
        uint32_t fmin = 0u, fmax = 0u;
        if (argc >= 4) {
            if (!parse_u32(argv[2], &fmin) || !parse_u32(argv[3], &fmax)) {
                IOServiceClose(conn);
                print_err_json("bad_arg", 0, "Invalid governor floor/ceil MHz");
                return 2;
            }
            if ((fmin != 0u && (fmin < 200u || fmin > 3200u)) || (fmax != 0u && (fmax < 200u || fmax > 3200u))) {
                IOServiceClose(conn);
                print_err_json("bad_range", 0, "Governor frequency outside 200..3200 MHz");
                return 2;
            }
        }
        kr = apply_dpm(conn, RN_SMU_DPM_SET_GOV_ENABLE, fmin, fmax, &resp);
        if (kr == KERN_SUCCESS && argc >= 5) {
            uint32_t w = 0u;
            if (parse_u32(argv[4], &w) && w > 0u) {
                struct rn_uc_smu_dpm_set_resp presp;
                ppt_attempted = 1;
                ppt_kr = apply_dpm(conn, RN_SMU_DPM_SET_PPT_LIMIT, w, 0u, &presp);
                ppt_applied = presp.applied_min_mhz;
                ppt_rc = presp.soft_min_rc;
                ppt_resp = (uint32_t)presp.soft_max_rc;
            }
        }
    } else if (strcmp(cmd, "gfx-range") == 0 && argc >= 4) {
        uint32_t fmin = 0u, fmax = 0u;
        if (!parse_u32(argv[2], &fmin) || !parse_u32(argv[3], &fmax)) {
            IOServiceClose(conn);
            print_err_json("bad_arg", 0, "Invalid GFX range MHz");
            return 2;
        }
        if ((fmin != 0u && (fmin < 200u || fmin > 3200u)) || (fmax != 0u && (fmax < 200u || fmax > 3200u))) {
            IOServiceClose(conn);
            print_err_json("bad_range", 0, "GFX range outside 200..3200 MHz");
            return 2;
        }
        kr = apply_dpm(conn, RN_SMU_DPM_SET_GFX_RANGE, fmin, fmax, &resp);
        if (kr == KERN_SUCCESS && argc >= 5) {
            uint32_t w = 0u;
            if (parse_u32(argv[4], &w) && w > 0u) {
                struct rn_uc_smu_dpm_set_resp presp;
                ppt_attempted = 1;
                ppt_kr = apply_dpm(conn, RN_SMU_DPM_SET_PPT_LIMIT, w, 0u, &presp);
                ppt_applied = presp.applied_min_mhz;
                ppt_rc = presp.soft_min_rc;
                ppt_resp = (uint32_t)presp.soft_max_rc;
            }
        }
    } else if (strcmp(cmd, "ppt") == 0 && argc >= 3) {
        uint32_t w = 0u;
        if (!parse_u32(argv[2], &w) || w < 50u || w > 220u) {
            IOServiceClose(conn);
            print_err_json("bad_range", 0, "PPT limit outside 50..220 W");
            return 2;
        }
        ppt_attempted = 1;
        kr = apply_dpm(conn, RN_SMU_DPM_SET_PPT_LIMIT, w, 0u, &resp);
        ppt_kr = kr;
        ppt_applied = resp.applied_min_mhz;
        ppt_rc = resp.soft_min_rc;
        ppt_resp = (uint32_t)resp.soft_max_rc;
    } else {
        IOServiceClose(conn);
        print_err_json("unknown_cmd", 0, "Unknown command or missing arguments");
        return 2;
    }

    IOServiceClose(conn);
    const int ok = (kr == KERN_SUCCESS) && (!ppt_attempted || ppt_kr == KERN_SUCCESS);
    printf("{\"ok\":%s,\"cmd\":\"%s\",\"kr\":%u,\"soft_min_rc\":%d,\"soft_max_rc\":%d,"
           "\"applied_min\":%u,\"applied_max\":%u,\"hw_min\":%u,\"hw_max\":%u,"
           "\"quarantined\":%u,\"ppt_attempted\":%s,\"ppt_kr\":%u,\"ppt_applied\":%u,\"ppt_rc\":%d,\"ppt_resp\":%u}\n",
           ok ? "true" : "false", cmd, (uint32_t)kr,
           resp.soft_min_rc, resp.soft_max_rc,
           resp.applied_min_mhz, resp.applied_max_mhz,
           resp.hw_min_mhz, resp.hw_max_mhz,
           resp.quarantined,
           ppt_attempted ? "true" : "false",
           (uint32_t)ppt_kr, ppt_applied, ppt_rc, ppt_resp);
    return ok ? 0 : 1;
}
