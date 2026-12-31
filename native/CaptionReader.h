#import "ReelMedia.h"
#import <libavformat/avformat.h>
#import <libavcodec/avcodec.h>
#import <stdatomic.h>

static BOOL textTrack(enum AVCodecID c) {
    return c == AV_CODEC_ID_SUBRIP || c == AV_CODEC_ID_WEBVTT || c == AV_CODEC_ID_TEXT ||
           c == AV_CODEC_ID_ASS || c == AV_CODEC_ID_SSA || c == AV_CODEC_ID_MOV_TEXT;
}
static int64_t captionMS(double seconds) {
    return llround(fmin(31536000,fmax(0,seconds))*1000);
}

// Both playback and folder search use the same packet limits, MOV clear
// events, track order and presentation clock. The caller owns the reader.
static void EmberReadCaptions(AVFormatContext *f, NSArray<NSNumber *> *indices, double origin,
                              atomic_bool *closed, void (^publish)(NSData *batch)) {
    for (unsigned i=0; i<f->nb_streams; ++i) if (![indices containsObject:@(i)]) f->streams[i]->discard = AVDISCARD_ALL;
    AVPacket *p = av_packet_alloc();
    NSMutableData *batch = [NSMutableData data];
    NSUInteger count = 0, bytes = 0, lines = 0;
    // Map stream index to caption track without allocating one NSNumber
    // for every interleaved audio or video packet.
    uint16_t tracks[256];
    memset(tracks,0xff,sizeof(tracks));
    for (NSUInteger i=0;i<indices.count;i++) {
        NSUInteger stream=indices[i].unsignedIntegerValue;
        if (stream<256) tracks[stream]=(uint16_t)i;
    }
    while (p && !*closed && count < 100000 && bytes < 16*1024*1024 && av_read_frame(f,p) >= 0) {
        unsigned index=(unsigned)p->stream_index;
        if (index<256 && index<f->nb_streams && tracks[index]!=UINT16_MAX && p->pts!=AV_NOPTS_VALUE &&
            p->size>0 && p->size<=65536 && p->data && bytes+p->size<=16*1024*1024) {
            AVStream *s=f->streams[index];
            enum AVCodecID codec=s->codecpar->codec_id;
            // MOV text tracks also carry two-byte clear events. Their
            // timing is already represented by the previous cue duration.
            if (codec==AV_CODEC_ID_MOV_TEXT && (p->size<2 || !(p->data[0]|p->data[1]))) {
                av_packet_unref(p);
                continue;
            }
            uint16_t kind=codec==AV_CODEC_ID_MOV_TEXT ? 1 :
                (codec==AV_CODEC_ID_ASS || codec==AV_CODEC_ID_SSA ? 2 : 0);
            double scale=av_q2d(s->time_base);
            double t=p->pts*scale-origin;
            double end=t+(p->duration>0 ? p->duration*scale : 3);
            if (isfinite(t) && isfinite(end)) {
                EmberCueHeader header={(uint32_t)p->size,tracks[index],kind,captionMS(t),captionMS(end)};
                [batch appendBytes:&header length:sizeof(header)];
                [batch appendBytes:p->data length:p->size];
                bytes+=p->size;
                count++;
                lines++;
                if (count==1 || lines==64 || batch.length>=65536) {
                    // Transfer ownership. Never mutate a published batch.
                    publish(batch);
                    batch=[[NSMutableData alloc] init];
                    lines=0;
                }
            }
        }
        av_packet_unref(p);
    }
    if (batch.length) publish(batch);
    av_packet_free(&p);
}
