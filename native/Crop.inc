#pragma mark - Smart crop

- (BOOL)cropped { return _crop.width>0 || _crop.height>0; }

- (void)resetCrop {
    ++_cropRequest;
    if (![self cropped]) return;
    _crop=NSZeroSize;
    [self updateWindowRefitting:YES];
}

- (void)smartCrop {
    if (!_movie.ready || _pip) return;
    if ([self cropped]) {
        [self resetCrop];
        _fill=NO; _pan=CGPointZero;
        [self setZoom:1];
        [self toast:@"Original framing"];
        return;
    }
    CVPixelBufferRef frame=[_movie copyPicture];
    if (!frame) { [self toast:@"No frame available"]; return; }
    __weak ReelMedia *source=_movie;
    NSUInteger request=++_cropRequest;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
        CGSize crop=EmberCropForPicture(frame);
        CVPixelBufferRelease(frame);
        dispatch_async(dispatch_get_main_queue(),^{
            if (request!=self->_cropRequest || !source || self->_movie!=source || self->_pip) return;
            if (CGSizeEqualToSize(crop,CGSizeZero)) { [self toast:@"No black bars detected"]; return; }
            self->_crop=crop;
            self->_fill=NO; self->_pan=CGPointZero;
            [self updateWindowRefitting:YES];
            [self setZoom:1];
            [self toast:@"Black bars cropped"];
        });
    });
}

// Use the cropped display dimensions for the fit, zoom and pan limits,
// but pass the original aspect ratio to AVSampleBufferDisplayLayer.
// Clip the matte at the visible edges even in a differently shaped window.
- (void)layoutVideo:(NSRect)film {
    BOOL cropped=[self cropped];
    _screen.masksToBounds=_screen.cornerRadius>0 || _zoom>1 || _fill || cropped;
    if (!_movie) return;
    CALayer *v=_movie.layer;
    CGFloat fw=NSWidth(film),fh=NSHeight(film);
    NSSize size=[self pictureSize];
    CGSize bounds=_angle%2?CGSizeMake(fh,fw):CGSizeMake(fw,fh);
    CGFloat scale=_zoom;
    if (size.width>0 && size.height>0) {
        CGFloat fit=MIN(fw/size.width,fh/size.height);
        if (_fill) scale*=MAX(fw/size.width,fh/size.height)/fit;
        CGFloat width=size.width*fit*scale,height=size.height*fit*scale;
        CGFloat dx=MAX(0,(width-fw)/2),dy=MAX(0,(height-fh)/2);
        _pan.x=MIN(dx,MAX(-dx,_pan.x)); _pan.y=MIN(dy,MAX(-dy,_pan.y));
        if (cropped) {
            bounds=CGSizeMake(_movie.size.width*fit,_movie.size.height*fit);
            fw=MIN(width,fw); fh=MIN(height,fh);
            _screen.frame=NSMakeRect(NSMidX(film)-fw/2,NSMidY(film)-fh/2,fw,fh);
        }
    }
    v.position=CGPointMake(fw/2+_pan.x,fh/2+_pan.y);
    v.bounds=(CGRect){CGPointZero,bounds};
    [v setAffineTransform:CGAffineTransformScale(CGAffineTransformMakeRotation(_angle*M_PI_2),scale,scale)];
}
