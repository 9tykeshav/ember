// Validate both the metadata and *every* packet in the optimized files
// against the normal FFmpeg stream analysis. Include all audio timestamps.
#import "VideoPackets.h"
#import "ember.h"

// Some demuxers fill the first audio duration only once the decoder is
// open. Playback uses the coded sample count in either case. Never infer
// a video duration or substitute a timestamp in this comparison.
static int64_t audioDuration(AVFormatContext *f, AVPacket *p) {
    AVStream *s=f->streams[p->stream_index];
    AVCodecParameters *a=s->codecpar;
    if (p->duration || a->codec_type!=AVMEDIA_TYPE_AUDIO ||
        a->frame_size<=0 || a->sample_rate<=0) return p->duration;
    return av_rescale_q(a->frame_size,(AVRational){1,a->sample_rate},s->time_base);
}

static int compareProbe(const char *path) {
    AVFormatContext *full=NULL,*fast=NULL;
    AVPacket *x=av_packet_alloc(), *y=av_packet_alloc();
    int result=1, packets=0;
    bool light=false;
    EmberPacketQueue held={0};
    #define REQUIRE(expr) do { if (!(expr)) { fprintf(stderr,"FAIL %s packet %d: %s\n",path,packets,#expr); goto done; } } while (0)
    REQUIRE(x && y && avformat_open_input(&full,path,NULL,NULL)==0 &&
            avformat_open_input(&fast,path,NULL,NULL)==0);
    REQUIRE(avformat_find_stream_info(full,NULL)>=0 && EmberInspectStreams(fast,&held,&light)>=0);
    REQUIRE(light && full->nb_streams==fast->nb_streams && full->duration==fast->duration &&
            full->start_time==fast->start_time);
    for (unsigned i=0;i<full->nb_streams;i++) {
        AVStream *u=full->streams[i], *v=fast->streams[i];
        AVCodecParameters *a=u->codecpar,*b=v->codecpar;
        REQUIRE(av_cmp_q(u->time_base,v->time_base)==0 && u->duration==v->duration && u->start_time==v->start_time);
        REQUIRE(a->codec_id==b->codec_id && a->format==b->format && a->profile==b->profile);
        REQUIRE(a->sample_rate==b->sample_rate && a->ch_layout.nb_channels==b->ch_layout.nb_channels);
        if (a->codec_type!=AVMEDIA_TYPE_VIDEO) continue;
        REQUIRE(a->width==b->width && a->height==b->height && a->level==b->level);
        REQUIRE(a->bits_per_raw_sample==b->bits_per_raw_sample && a->field_order==b->field_order);
        REQUIRE(a->color_range==b->color_range && a->color_primaries==b->color_primaries &&
                a->color_space==b->color_space && a->color_trc==b->color_trc && a->chroma_location==b->chroma_location);
        REQUIRE(a->video_delay==b->video_delay && a->video_delay>0 && a->video_delay<=4);
        REQUIRE(av_cmp_q(av_guess_sample_aspect_ratio(full,u,NULL),av_guess_sample_aspect_ratio(fast,v,NULL))==0);
        REQUIRE(av_cmp_q(av_guess_frame_rate(full,u,NULL),av_guess_frame_rate(fast,v,NULL))==0);
    }
    int64_t order[]={AV_NOPTS_VALUE,AV_NOPTS_VALUE,AV_NOPTS_VALUE,AV_NOPTS_VALUE};
    for (;;) {
        int first=av_read_frame(full,x),second=EmberReadPacket(&held,fast,y);
        REQUIRE(first==second);
        if (first==AVERROR_EOF) break;
        REQUIRE(first==0);
        REQUIRE(x->stream_index==y->stream_index && x->pts==y->pts && audioDuration(full,x)==audioDuration(fast,y));
        REQUIRE(x->flags==y->flags && x->size==y->size && (!x->size || !memcmp(x->data,y->data,x->size)));
        int64_t dts=y->dts;
        if (dts==AV_NOPTS_VALUE && !y->stream_index)
            dts=ember_order_time(order,fast->streams[0]->codecpar->video_delay,y->pts);
        REQUIRE(x->dts==dts);
        av_packet_unref(x);
        av_packet_unref(y);
        packets++;
    }
    REQUIRE(packets>180);
    fprintf(stderr,"PASS %s metadata and all %d packets matched full analysis\n",path,packets);
    result=0;
done:
    #undef REQUIRE
    EmberClearPackets(&held);
    av_packet_free(&x);
    av_packet_free(&y);
    avformat_close_input(&full);
    avformat_close_input(&fast);
    return result;
}
