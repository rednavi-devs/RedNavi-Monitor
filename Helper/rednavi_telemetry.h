// SPDX-License-Identifier: BSD-3-Clause
#ifndef REDNAVI_TELEMETRY_BRIDGE_H
#define REDNAVI_TELEMETRY_BRIDGE_H

#include <stdint.h>
#include "rn_uapi_compat.h"

#ifdef __cplusplus
extern "C" {
#endif

typedef struct rn_tel_handle rn_tel_handle_t;

// Open a lightweight RN_UC_TYPE_CONTROL connection to a specific RedNaviProbe IORegistry entry
// (pass entry_id = 0 to match the first RedNaviProbe). Returns NULL on error with *out_kr set.
rn_tel_handle_t *rn_tel_open(uint64_t entry_id, int32_t *out_kr);
void rn_tel_close(rn_tel_handle_t *h);

// Query RN_UC_CAPS (returns KERN_SUCCESS / 0 on success).
int32_t rn_tel_caps(rn_tel_handle_t *h, struct rn_uc_caps *out_caps);

// Query live RN_UC_SMU_TELEMETRY (returns KERN_SUCCESS / 0 on success).
int32_t rn_tel_smu_read(rn_tel_handle_t *h, uint32_t refresh_tables, struct rn_uc_smu_telemetry *out_tel);

// Check live hardware decode/encode support via VideoToolbox (C bridge avoids Swift CF bridging boilerplate).
int32_t rn_vt_is_hw_decode_supported(uint32_t codec_fourcc);

#ifdef __cplusplus
}
#endif

#endif // REDNAVI_TELEMETRY_BRIDGE_H
