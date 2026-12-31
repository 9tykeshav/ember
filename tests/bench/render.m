// Exercise the actual device callback without opening a sound device.
#import "../../native/EmberSound.m"
#import <assert.h>
#import <mach/mach_time.h>

static float samples[RingFrames*2],output[8192*2+2],expected[8192*2+2];

// Original scalar mixing rule. Keep the exact addition order of volume fades.
static void reference(Sound *s,UInt32 n) {
    memset(expected,0,sizeof(expected));
    if (!s->open) return;
    float gain=s->gain,step=(s->volume-gain)/fmaxf(1,fminf(n,480));
    int64_t frame=s->next;
    for (UInt32 i=0;i<n;i++,frame++) {
        if (i<480) gain+=step;
        if (frame<s->start || frame>=s->end) continue;
        const float *in=s->ring+2*(frame&(RingFrames-1));
        expected[i*2]=in[0]*gain;
        expected[i*2+1]=in[1]*gain;
    }
}
static int compare(const void *a,const void *b) {
    double x=*(double *)a,y=*(double *)b;
    return (x>y)-(x<y);
}
int main(void) {
    Sound s={.ring=samples};
    for (int i=0;i<RingFrames*2;i++) samples[i]=((i*37)%4001-2000)/2000.f;
    AudioBufferList list={1,{{2,sizeof(output),output}}};
    AudioUnitRenderActionFlags flags=0;
    const UInt32 lengths[]={0,1,3,4,7,32,129,479,480,481,512,1025,4096,8192};
    const float gains[]={0,.17f,.85f,1};
    const int offsets[]={-1000,-1,1,5,81,477,992,32767};
    int checked=0;
    for (int l=0;l<sizeof(lengths)/sizeof(*lengths);l++)
    for (int a=0;a<4;a++) for (int b=0;b<4;b++)
    for (int o=0;o<sizeof(offsets)/sizeof(*offsets);o++)
    for (int k=0;k<6;k++) {
        int64_t start=RingFrames-offsets[o];
        UInt32 count=lengths[l];
        s.open=k!=0; s.gain=gains[a]; s.volume=gains[b]; s.next=start;
        s.start=start+(k==2 ? 33 : k==3 ? count+1 : 0);
        s.end=k==4 ? start+count/2 : k==5 ? start-1 : s.start+10000;
        memset(output,0xaa,sizeof(output));
        reference(&s,count);
        flags=0;
        render(&s,&flags,NULL,0,count,&list);
        assert(s.next==start+(s.open?count:0) && s.gain==(s.open?s.volume:0));
        assert(flags==(s.open?0:kAudioUnitRenderAction_OutputIsSilence));
        assert(!memcmp(output,expected,sizeof(output)));
        checked++;
    }
    printf("PASS %d output, ramp, wraparound, underrun and closed-buffer checks\n",checked);
    s.open=true;
    volatile float checksum=0;
    for (int g=2;g<4;g++) for (int power=9;power<=12;power+=3) {
        UInt32 n=1<<power;
        s.gain=s.volume=gains[g];
        list.mBuffers[0].mDataByteSize=n*8;
        double times[21];
        for (int rep=0;rep<21;rep++) {
            uint64_t begin=clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
            for (int i=0;i<2048;i++) {
                s.start=s.next=(i*313u)&(RingFrames-1);
                s.end=s.start+n;
                render(&s,&flags,NULL,0,n,&list);
                checksum+=output[i%(n*2)];
            }
            times[rep]=(clock_gettime_nsec_np(CLOCK_UPTIME_RAW)-begin)/2048.;
        }
        qsort(times,21,sizeof(double),compare);
        printf("%u stereo frames, gain %.2f, median %.1f ns per callback\n",n,gains[g],times[10]);
    }
    printf("checksum %.7g\n",checksum);
}
