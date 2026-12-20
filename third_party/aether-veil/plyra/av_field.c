// SPDX-License-Identifier: MIT
#include "av_field.h"
extern int32_t loom_field(double,float *);
extern int32_t loom_seal(double,float *);
extern int32_t desktop_field(double,int32_t,int32_t *,float *,float *);
extern float loom_chime(double);
extern double fmod(double,double);
typedef struct {
    int valid,scene;
    double phase;
    float lanes[80];
} Sample;
// All 20 bands requested from one render thread use the same QFT.
static _Thread_local Sample previous;
static int prepare(double seconds,int64_t scene){
    if(scene<0||scene>=22||!__builtin_isfinite(seconds)||seconds<0.)return 1;
    double phase=fmod(seconds,scene<13?120.:scene==13?40.:2048.);
    if(previous.valid&&previous.scene==scene&&previous.phase==phase)return 0;
    previous.valid=0;
    float *out=previous.lanes;
    if(scene>=14){
        for(int i=16;i<80;i++)out[i]=0;
        int32_t cursor=-1;
        float cache[32]={0};
        if(desktop_field(phase,14,&cursor,cache,out)<0)return 2;
    }else if((scene==13?loom_seal(phase,out):loom_field(phase,out))!=0)return 2;
    previous.scene=(int)scene;previous.phase=phase;previous.valid=1;
    return 0;
}
int32_t av_sample_band(double seconds,int64_t scene,int64_t band,float out[4]){
    if(!out||band<0||band>=(scene>=14?4:20))return 1;
    int status=prepare(seconds,scene);if(status)return status;
    for(int i=0;i<4;i++)out[i]=previous.lanes[4*band+i];
    return 0;
}
int32_t av_sample_frame(double seconds,int64_t scene,float out[80]){
    if(!out)return 1;
    int status=prepare(seconds,scene);if(status)return status;
    for(int i=0;i<80;i++)out[i]=previous.lanes[i];
    return 0;
}
float av_time_effect(double seconds_in_local_hour){return loom_chime(seconds_in_local_hour);}
