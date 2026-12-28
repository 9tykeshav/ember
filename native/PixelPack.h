// The host owns source AVFrames and destination IOSurfaces. Only describe
// bytes up to the last sample in each plane, excluding final row padding.
#pragma once
#include <libavutil/frame.h>
#include <libavutil/pixfmt.h>
#include "ember.h"

static inline size_t planeSamples(size_t stride, size_t w, size_t h) {
    return (h - 1) * stride + w;
}

static inline bool packPlanar10(const AVFrame *f, uint8_t *const dst[4], const int pitch[4]) {
    if (f->format != AV_PIX_FMT_YUV420P10LE) return false;
    int w = f->width, h = f->height;
    if (w <= 0 || h <= 0 || w > 8192 || h > 4320) return false;
    int cw = (w + 1) / 2, ch = (h + 1) / 2;
    const int *s = f->linesize;
    if (!f->data[0] || !f->data[1] || !f->data[2] || !dst[0] || !dst[1] ||
        s[0] < w*2 || s[1] < cw*2 || s[2] < cw*2 ||
        pitch[0] < w*2 || pitch[1] < cw*4) return false;
    if (((uintptr_t)f->data[0] | (uintptr_t)f->data[1] | (uintptr_t)f->data[2] |
         (uintptr_t)dst[0] | (uintptr_t)dst[1] | s[0] | s[1] | s[2] | pitch[0] | pitch[1]) & 1) return false;
    return ember_y10((const uint16_t *)f->data[0], planeSamples(s[0]/2,w,h), s[0]/2,
                     (uint16_t *)dst[0], planeSamples(pitch[0]/2,w,h), pitch[0]/2,w,h) &&
           ember_uv10((const uint16_t *)f->data[1], planeSamples(s[1]/2,cw,ch),
                      (const uint16_t *)f->data[2], planeSamples(s[2]/2,cw,ch), s[1]/2,s[2]/2,
                      (uint16_t *)dst[1], planeSamples(pitch[1]/2,2*cw,ch), pitch[1]/2,cw,ch);
}
