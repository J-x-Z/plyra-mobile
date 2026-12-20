// SPDX-License-Identifier: MIT
#ifndef AV_FIELD_V1
#define AV_FIELD_V1
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif
#define AV_API __attribute__((visibility("default")))
// Scene indices follow scenes.json then classic/catalog.json. Signed samples
// are written only on success. Returns zero on success; pointers stay caller-owned.
AV_API int32_t av_sample_band(double seconds,int64_t scene,int64_t band,float out[4]);
AV_API int32_t av_sample_frame(double seconds,int64_t scene,float out[80]);
AV_API float av_time_effect(double seconds_in_local_hour);
#ifdef __cplusplus
}
#endif
#endif
