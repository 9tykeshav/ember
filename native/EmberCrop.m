#import "EmberCrop.h"
#import "ember.h"
#import <VideoToolbox/VideoToolbox.h>

// Compressed IOSurfaces cannot be sampled as ordinary rows. Materialize
// one luma-readable surface on demand, never on the playback thread.
static CVPixelBufferRef copyLinear(CVPixelBufferRef source) {
    VTPixelTransferSessionRef transfer=NULL;
    if (VTPixelTransferSessionCreate(NULL,&transfer)) return NULL;
    CVPixelBufferRef dst=NULL;
    NSDictionary *attributes=@{(id)kCVPixelBufferIOSurfacePropertiesKey:@{}};
    if (CVPixelBufferCreate(NULL,CVPixelBufferGetWidth(source),CVPixelBufferGetHeight(source),
                            kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
                            (__bridge CFDictionaryRef)attributes,&dst) ||
        VTPixelTransferSessionTransferImage(transfer,source,dst)) {
        CVPixelBufferRelease(dst);
        dst=NULL;
    }
    CFRelease(transfer);
    return dst;
}

CGSize EmberCropForPicture(CVPixelBufferRef picture) {
    if (!picture || CVPixelBufferGetWidth(picture)>8192 || CVPixelBufferGetHeight(picture)>8192) return CGSizeZero;
    size_t sample=1;
    uint8_t black=16;
    CVPixelBufferRef converted=NULL;
    switch (CVPixelBufferGetPixelFormatType(picture)) {
        case kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange: break;
        case kCVPixelFormatType_420YpCbCr8BiPlanarFullRange: black=0; break;
        case kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange: sample=2; break;
        case kCVPixelFormatType_420YpCbCr10BiPlanarFullRange: sample=2; black=0; break;
        default:
            converted=copyLinear(picture);
            if (!converted) return CGSizeZero;
            picture=converted;
    }
    CGSize crop=CGSizeZero;
    if (CVPixelBufferIsPlanar(picture) && !CVPixelBufferLockBaseAddress(picture,kCVPixelBufferLock_ReadOnly)) {
        size_t w=CVPixelBufferGetWidthOfPlane(picture,0), h=CVPixelBufferGetHeightOfPlane(picture,0);
        size_t stride=CVPixelBufferGetBytesPerRowOfPlane(picture,0);
        const uint8_t *y=CVPixelBufferGetBaseAddressOfPlane(picture,0);
        if (y && w && h && stride>=w*sample) {
            size_t bytes=(h-1)*stride+w*sample;
            crop.width=2.*ember_black_bar(y,bytes,stride,w,h,sample,black,true)/w;
            crop.height=2.*ember_black_bar(y,bytes,stride,w,h,sample,black,false)/h;
        }
        CVPixelBufferUnlockBaseAddress(picture,kCVPixelBufferLock_ReadOnly);
    }
    CVPixelBufferRelease(converted);
    return crop;
}
