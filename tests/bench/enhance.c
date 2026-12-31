// Build after ./scripts/build-core.sh with
// clang -O2 -Ibuild -Wl,-dead_strip tests/bench/enhance.c build/libember.a -o build/bench-enhance
// Optionally pass a path to dump each mode's output and state for byte comparison.
#include "ember.h"
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

enum { Frames = 48000, Trials = 31, Packet = 1024 };
static float source[Frames*2], work[Frames*2];

static int compare(const void *a, const void *b) {
    double d=*(const double *)a-*(const double *)b;
    return (d>0)-(d<0);
}

int main(int argc, char **argv) {
    // One second of modulated stereo, with a shared midrange, a quiet
    // lead-in and louder peaks to exercise normalization and limiting.
    for (int i=0;i<Frames;i++) {
        double t=i*(2*M_PI/Frames);
        double envelope=i<4800?0:(.19+.17*sin(3*t));
        double shared=envelope*(sin(196*t)+.45*sin(1600*t)+.35*sin(8123*t));
        source[2*i]=(float)(shared+envelope*sin(550*t));
        source[2*i+1]=(float)(shared+envelope*cos(411*t));
    }
    FILE *file=argc==2?fopen(argv[1],"wb"):NULL;
    if (argc>2 || (argc==2 && !file)) return 1;
    const char *labels[]={"EQ","dialogue","normalize","dialogue+normalize","all"};
    for (int mode=0;mode<5;mode++) {
        int eq=mode==0 || mode==4;
        int flags=mode==4?3:mode;
        double samples[Trials];
        for (int j=-2;j<Trials;j++) {
            memcpy(work,source,sizeof work);
            float state[18]={0};
            uint64_t start=clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
            for (int frame=0;frame<Frames;frame+=Packet) {
                int n=Frames-frame<Packet?Frames-frame:Packet;
                ember_enhance(work+frame*2,n*2,state,18,2,Frames,flags,3*eq,-2*eq,4*eq);
            }
            uint64_t elapsed=clock_gettime_nsec_np(CLOCK_UPTIME_RAW)-start;
            if (j>=0) samples[j]=elapsed*1e-6;
            if (j==0 && file && (fwrite(work,sizeof work,1,file)!=1 ||
                    fwrite(state,sizeof state,1,file)!=1)) return 1;
        }
        qsort(samples,Trials,sizeof *samples,compare);
        printf("%s median %.4f ms\n",labels[mode],samples[Trials/2]);
    }
    return file && fclose(file)!=0;
}
