#import <CoreMedia/CoreMedia.h>
#import <VideoToolbox/VideoToolbox.h>
#import <libavcodec/avcodec.h>
#import <libavformat/avformat.h>

// The demuxer owns the input. Peeking ahead must never lose the first
// video frame, audio priming or an interleaved caption.
enum { EmberQueueLimit=64 };
typedef struct {
    AVPacket *packets[EmberQueueLimit];
    unsigned head, count;
    size_t bytes;
} EmberPacketQueue;

bool EmberHoldPacket(EmberPacketQueue *queue, AVPacket *p);
int EmberReadPacket(EmberPacketQueue *queue, AVFormatContext *f, AVPacket *p);
void EmberClearPackets(EmberPacketQueue *queue);

// A conservative fast probe still runs FFmpeg's timing and audio analysis.
int EmberInspectStreams(AVFormatContext *format, EmberPacketQueue *queue, bool *light);

// Shared by the playback renderer and the independent keyframe preview reader.
CMVideoFormatDescriptionRef EmberCopyPlaybackFormat(const AVCodecParameters *p) CF_RETURNS_RETAINED;
CMSampleBufferRef EmberCopyVideoSample(const AVPacket *p, CMVideoFormatDescriptionRef format,
                                      CMMemoryPoolRef pool, CMSampleTimingInfo timing) CF_RETURNS_RETAINED;
