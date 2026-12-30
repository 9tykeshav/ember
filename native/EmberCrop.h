#import <CoreVideo/CoreVideo.h>

// Detect centered bars from one decoded frame. The result is the fraction
// of each axis to remove, before rotation. No crop is CGSizeZero.
CGSize EmberCropForPicture(CVPixelBufferRef picture);
