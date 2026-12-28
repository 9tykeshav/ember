// Time packing on repeatedly used decoded pictures and output buffers. No file
// I/O or decoding in the timed regions. Alternate order in each round.
#include <libavcodec/avcodec.h>
#include <libavformat/avformat.h>
#include <libswscale/swscale.h>
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include <time.h>
#include "PixelPack.h"

static void run(const char *file) {
    enum { N = 4, repeats = 12 };
    AVFormatContext *demux = NULL;
    if (avformat_open_input(&demux,file,NULL,NULL) < 0 || avformat_find_stream_info(demux,NULL)<0) exit(2);
    int vi = av_find_best_stream(demux, AVMEDIA_TYPE_VIDEO,-1,-1,NULL,0);
    if (vi < 0) exit(2);
    AVCodecParameters *params = demux->streams[vi]->codecpar;
    const AVCodec *codec = params->codec_id == AV_CODEC_ID_AV1 ?
        avcodec_find_decoder_by_name("libdav1d") : avcodec_find_decoder(params->codec_id);
    AVCodecContext *d = avcodec_alloc_context3(codec);
    if (!d || avcodec_parameters_to_context(d,params)<0 || avcodec_open2(d,codec,NULL)<0) exit(2);
    AVFrame *src[N];
    AVPacket *p = av_packet_alloc();
    for (int i=0; i<N; i++) {
        src[i] = av_frame_alloc();
        while (avcodec_receive_frame(d,src[i])<0) {
            if (av_read_frame(demux,p)<0) exit(2);
            if (p->stream_index == vi && avcodec_send_packet(d,p)<0) exit(2);
            av_packet_unref(p);
        }
    }
    av_packet_free(&p);
    avcodec_free_context(&d);
    avformat_close_input(&demux);
    int w = src[0]->width, h = src[0]->height, ten = src[0]->format == AV_PIX_FMT_YUV420P10LE;
    if (!ten) { fprintf(stderr,"Expected software 10-bit 4:2:0\n"); exit(2); }
    int row = ((w*(ten+1)+63)/64)*64;
    int pitch[4] = {row,row,0,0};
    uint8_t *out[N][4] = {0};
    for (int i=0;i<N;i++) {
        out[i][0] = calloc(h,row);
        out[i][1] = calloc((h+1)/2,row);
    }
    struct SwsContext *s = sws_getCachedContext(NULL,w,h,src[0]->format,w,h,
                                ten ? AV_PIX_FMT_P010LE : AV_PIX_FMT_NV12,SWS_BILINEAR,NULL,NULL,NULL);
    if (!s) exit(3);
    const char *name = strrchr(file,'/');
    for (int run=0; run<=16; run++) for (int mode=0; mode<2; mode++) {
        int blood = (run+mode)%2;
        uint64_t begin = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID);
        for (int n=0; n<repeats; n++) for (int i=0; i<N; i++) {
            if (blood) {
                if (!packPlanar10(src[i],out[i],pitch)) exit(4);
            } else if (sws_scale(s,(const uint8_t *const *)src[i]->data,src[i]->linesize,
                               0,h,out[i],pitch) != h) exit(5);
        }
        double us = (clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)-begin)/1e3/(N*repeats);
        if (run) printf("%s,%d,%d,%d,%d,%s,%.3f\n",name?name+1:file,w,h,ten?10:8,run,
                        blood?"Blood":"swscale",us);
    }
    for (int i=0;i<N;i++) {
        av_frame_free(&src[i]);
        free(out[i][0]);
        free(out[i][1]);
    }
    sws_freeContext(s);
}

int main(int argc,char **argv) {
    if (argc<2) return 1;
    puts("clip,width,height,depth,run,method,thread_us_per_picture");
    for (int i=1;i<argc;i++) run(argv[i]);
    return 0;
}
