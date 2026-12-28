#include <unistd.h>
#include <libavcodec/avcodec.h>
#include <libavformat/avformat.h>
#include <libproc.h>
#include <sys/resource.h>
#include <stdio.h>
#include <stdlib.h>
#include <time.h>
#define CLOCK() clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
#define CPU() clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID)
static int cmp(const void *a,const void *b) {
  uint64_t x=*(const uint64_t *)a,y=*(const uint64_t *)b;
  return (x>y)-(x<y);
}
static double mb(void) {
    struct rusage_info_v2 r;
    if (proc_pid_rusage(getpid(),RUSAGE_INFO_V2,(rusage_info_t *)&r)) exit(2);
    return r.ri_phys_footprint/1e6;
}
int main(int argc,char **argv) {
    if (argc<5) return 1;
    AVFormatContext *fmt=NULL;
    AVPacket *p=av_packet_alloc();
    AVFrame *frame=av_frame_alloc();
    uint64_t begin=CLOCK(),cpu=CPU(),deltas[4096];
    if (avformat_open_input(&fmt,argv[1],NULL,NULL)<0 || avformat_find_stream_info(fmt,NULL)<0) return 2;
    int vi=av_find_best_stream(fmt,AVMEDIA_TYPE_VIDEO,-1,-1,NULL,0);
    if (vi<0) return 2;
    AVCodecParameters *params=fmt->streams[vi]->codecpar;
    const AVCodec *codec=params->codec_id==AV_CODEC_ID_AV1?avcodec_find_decoder_by_name("libdav1d"):avcodec_find_decoder(params->codec_id);
    AVCodecContext *d=avcodec_alloc_context3(codec);
    if (!d || avcodec_parameters_to_context(d,params)<0) return 3;
    d->thread_count=atoi(argv[2]);
    AVDictionary *o=NULL;
    if(atoi(argv[3]))av_dict_set(&o,"max_frame_delay",argv[3],0);
    if (avcodec_open2(d,codec,&o)<0 || o) return 4;
    uint64_t t=CLOCK(),tcpu=CPU(),last=t;
    int n=0,limit=atoi(argv[4]);if(limit>4095)limit=4095;
    unsigned long long hash=1;
    double peak=0;
    while(n<limit) {
        int rc=av_read_frame(fmt,p);
        if(!rc && p->stream_index!=vi){av_packet_unref(p);continue;}
        if(avcodec_send_packet(d,rc<0?NULL:p)<0)return 6;
        av_packet_unref(p);
        while(n<limit && avcodec_receive_frame(d,frame)>=0) {
            for (int y=0; y<frame->height; y+=31)
                for (int x=0; x<frame->width; x+=23) hash=hash*33+frame->data[0][y*frame->linesize[0]+x];
            av_frame_unref(frame);
            if(!(n%15)){double m=mb();if(m>peak)peak=m;}
            uint64_t now=CLOCK();deltas[n++]=now-last;last=now;
        }
        if(rc<0)break;
    }
    uint64_t elapsed=CLOCK()-t,work=CPU()-tcpu;
    qsort(deltas,n,sizeof(*deltas),cmp);
    printf("%s,%s,%s,%s,%d,%.3f,%.3f,%.3f,%.3f,%.3f,%.3f,%.3f,%llx\n",strrchr(argv[1],'/')+1,codec->name,argv[2],argv[3],n,(t-begin)/1e6,(tcpu-cpu)/1e6,elapsed/1e6/n,work/1e6/n,deltas[(int)(.99*n)]/1e6,deltas[n-1]/1e6,peak,hash);
    av_packet_free(&p);av_frame_free(&frame);
    avcodec_free_context(&d);avformat_close_input(&fmt);
    return 0;
}
