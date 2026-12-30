// SPDX-License-Identifier: BSD-3-Clause
// Self-contained minimal ABI matching RedNavi UAPI 15 (private P4) and UAPI 11 additive selectors.
#ifndef REDNAVI_MONITOR_UAPI_COMPAT_H
#define REDNAVI_MONITOR_UAPI_COMPAT_H

#include <stdint.h>
#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

#define RN_UC_TYPE_CONTROL 1u

enum {
    RN_UC_INFO          = 0,
    RN_UC_CAPS          = 30,
    RN_UC_SMU_TELEMETRY = 37,
    RN_UC_SMU_DPM_SET   = 38,
};

#define RN_CAP_GPU_CLOCK             (1u << 0)
#define RN_CAP_PRT                   (1u << 1)
#define RN_CAP_SHARE                 (1u << 2)
#define RN_CAP_SMU_TELEMETRY         (1u << 3)
#define RN_CAP_SMU_DPM_SET           (1u << 4)
#define RN_CAP_DISPLAY_ROLE          (1u << 5)
#define RN_CAP_DISPLAY_ROLE_ENFORCED (1u << 6)
#define RN_CAP_SHARED_SURFACE        (1u << 7)
#define RN_CAP_DCN_ASYNC_FENCE       (1u << 8)
#define RN_CAP_VA_MTYPE_UC           (1u << 9)
#define RN_CAP_COMPUTE_CHAIN         (1u << 10)
#define RN_CAP_SDMA                  (1u << 11)

#define RN_SMU_TELEMETRY_REFRESH_TABLES 1u

#define RN_SMU_TEL_METRICS     1u
#define RN_SMU_TEL_PPTABLE     2u
#define RN_SMU_TEL_OVERDRIVE   4u
#define RN_SMU_TEL_IF_VER_OK   8u
#define RN_SMU_TEL_QUARANTINED 16u
#define RN_SMU_TEL_DPM         32u

#define RN_SMU_DPM_SET_GFX_RANGE   1u
#define RN_SMU_DPM_SET_GOV_ENABLE  2u
#define RN_SMU_DPM_SET_GOV_DISABLE 3u
#define RN_SMU_DPM_SET_PPT_LIMIT   4u

struct rn_uc_caps {
    uint32_t caps;
    uint32_t pad;
    uint64_t reserved[3];
};

struct rn_uc_smu_telemetry_req {
    uint32_t flags;
    uint32_t pad;
};

struct rn_uc_smu_telemetry {
    uint32_t valid_mask;
    int32_t  metrics_rc;
    int32_t  pptable_rc;
    int32_t  overdrive_rc;

    uint32_t smu_version;
    uint32_t driver_if_version;
    uint32_t running_features_lo;
    uint32_t running_features_hi;
    uint32_t metrics_counter;
    uint32_t throttler_mask;

    // Current clocks (MHz)
    uint32_t curr_gfxclk_mhz;
    uint32_t curr_socclk_mhz;
    uint32_t curr_uclk_mhz;
    uint32_t curr_fclk_mhz;
    uint32_t curr_vclk0_mhz;
    uint32_t curr_dclk0_mhz;

    // Average clocks (MHz)
    uint16_t avg_gfxclk_target_mhz;
    uint16_t avg_gfxclk_pre_ds_mhz;
    uint16_t avg_gfxclk_post_ds_mhz;
    uint16_t avg_uclk_pre_ds_mhz;
    uint16_t avg_uclk_post_ds_mhz;
    uint16_t avg_fclk_pre_ds_mhz;

    // Activity (%), power (W), and voltage (mV)
    uint16_t gfx_activity_pct;
    uint16_t uclk_activity_pct;
    uint16_t vcn0_activity_pct;
    uint16_t vcn1_activity_pct;
    uint16_t avg_socket_power_w;
    uint16_t avg_board_power_w;
    uint16_t avg_vddgfx_mv;
    uint16_t avg_vddsoc_mv;
    uint16_t avg_vmemp_mv;

    // Temperatures (degrees C)
    uint16_t temp_edge_c;
    uint16_t temp_hotspot_c;
    uint16_t temp_mem_c;
    uint16_t temp_vrgfx_c;
    uint16_t temp_vrsoc_c;
    uint16_t temp_vrmem0_c;
    uint16_t temp_vrmem1_c;
    uint16_t temp_fan_intake_c;

    // Fan & PCIe
    uint16_t avg_fan_rpm;
    uint8_t  avg_fan_pwm_pct;
    uint8_t  pcie_rate;
    uint8_t  pcie_width;
    uint8_t  pad0;

    // ComboPPTable / SkuTable thermal & fan baseline
    uint32_t pp_sku_version;
    uint16_t pp_format_id;
    uint16_t pp_table_size;
    uint16_t pp_sw_shutdown_temp_c;
    uint16_t pp_ppt_limit_ac_w;
    uint16_t pp_temp_limit_edge_c;
    uint16_t pp_temp_limit_hotspot_c;
    uint16_t pp_temp_limit_mem_c;
    uint16_t pp_hw_ctf_limit_c;
    uint16_t pp_fan_stop_temp_edge_c;
    uint16_t pp_fan_start_temp_edge_c;
    uint16_t pp_fan_stop_temp_hotspot_c;
    uint16_t pp_fan_start_temp_hotspot_c;
    uint16_t pp_fan_pwm_min;
    uint16_t pp_fan_max_rpm;
    uint16_t pp_acoustic_target_rpm;
    uint16_t pp_acoustic_limit_rpm;
    uint16_t pp_fan_target_temp_edge_c;
    uint16_t pp_fan_target_temp_hotspot_c;
    uint8_t  pp_format_rev;
    uint8_t  pp_table_rev;
    uint8_t  pp_fan_zero_rpm_en;
    uint8_t  pad1;

    // OverDriveTable fan baseline (read-only)
    uint32_t od_feature_mask;
    uint8_t  od_fan_pwm_points[6];
    uint8_t  od_fan_temp_points[6];
    uint16_t od_fan_min_pwm;
    uint16_t od_acoustic_target_rpm;
    uint16_t od_acoustic_limit_rpm;
    uint16_t od_fan_target_temp_c;
    uint8_t  od_fan_zero_rpm_en;
    uint8_t  od_fan_zero_rpm_stop_temp_c;
    uint8_t  od_fan_mode;
    uint8_t  od_max_op_temp_c;

    // Cached DPM min/max clock ranges (MHz) and active GFXCLK soft cap
    uint16_t dpm_gfx_min_mhz, dpm_gfx_max_mhz;
    uint16_t dpm_soc_min_mhz, dpm_soc_max_mhz;
    uint16_t dpm_uclk_min_mhz, dpm_uclk_max_mhz;
    uint16_t dpm_fclk_min_mhz, dpm_fclk_max_mhz;
    uint8_t  dpm_gfx_count, dpm_soc_count, dpm_uclk_count, dpm_fclk_count;
    uint16_t active_gfxclk_soft_min_mhz, active_gfxclk_soft_max_mhz;
    uint8_t  gov_enabled;
    uint8_t  gov_tier;
    uint8_t  gov_busy_pct;
    uint8_t  gov_pad;
    uint16_t gov_target_mhz;
    uint16_t gov_transitions;
};

struct rn_uc_smu_dpm_set_req {
    uint32_t flags;
    uint32_t min_mhz;
    uint32_t max_mhz;
    uint32_t pad;
};

struct rn_uc_smu_dpm_set_resp {
    int32_t  soft_min_rc;
    int32_t  soft_max_rc;
    uint32_t applied_min_mhz;
    uint32_t applied_max_mhz;
    uint32_t hw_min_mhz;
    uint32_t hw_max_mhz;
    uint32_t quarantined;
    uint32_t pad;
};

_Static_assert(sizeof(struct rn_uc_caps) == 32, "rn_uc_caps size");
_Static_assert(sizeof(struct rn_uc_smu_telemetry_req) == 8, "rn_uc_smu_telemetry_req size");
_Static_assert(sizeof(struct rn_uc_smu_telemetry) == 220, "rn_uc_smu_telemetry size");
_Static_assert(sizeof(struct rn_uc_smu_dpm_set_req) == 16, "rn_uc_smu_dpm_set_req size");
_Static_assert(sizeof(struct rn_uc_smu_dpm_set_resp) == 32, "rn_uc_smu_dpm_set_resp size");
_Static_assert(offsetof(struct rn_uc_smu_telemetry, avg_fan_rpm) == 110, "avg_fan_rpm offset");
_Static_assert(offsetof(struct rn_uc_smu_telemetry, pp_ppt_limit_ac_w) == 126, "pp_ppt_limit_ac_w offset");
_Static_assert(offsetof(struct rn_uc_smu_telemetry, od_fan_pwm_points) == 164, "od_fan_pwm_points offset");
_Static_assert(offsetof(struct rn_uc_smu_telemetry, gov_enabled) == 212, "gov_enabled offset");
_Static_assert(offsetof(struct rn_uc_smu_telemetry, gov_transitions) == 218, "gov_transitions offset");

#ifdef __cplusplus
}
#endif

#endif // REDNAVI_MONITOR_UAPI_COMPAT_H
