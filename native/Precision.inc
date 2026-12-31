#pragma mark - Precision scrubbing

// Step against presentation timestamps, including long holds in phone video.
// Rapid presses accumulate relative to the paused position. A normal seek or
// play invalidates a pending reply without discarding the local frame cache.
- (void)cancelFrameRequest {
    _frameRequest++;
    _pendingSteps=0;
}
- (void)resolveFrame:(double)seconds step:(NSInteger)step {
    if (!_movie.ready || !_file || _movie.error) return;
    if (!_frameTimes) _frameTimes=[[EmberFrameTimes alloc] initWithURL:_file];
    _pendingSteps=step?MAX(-64,MIN(64,_pendingSteps+step)):0;
    NSUInteger request=++_frameRequest;
    NSInteger offset=_pendingSteps;
    [_frameTimes resolve:seconds step:offset completion:^(double actual){
        if (request!=self->_frameRequest || !self->_movie.ready) return;
        self->_pendingSteps=0;
        if (!isfinite(actual) || actual<0) {
            actual=seconds+offset/fmax(1,self->_movie.fps);
            [self toast:@"Frame timing unavailable · using estimated time"];
        }
        [self->_movie seek:actual];
        [self refresh:nil]; [self nowPlaying];
    }];
}
