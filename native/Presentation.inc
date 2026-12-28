#pragma mark - Framing and navigation

- (void)setZoom:(CGFloat)scale {
    if (!_movie || !isfinite(scale)) return;
    _zoom=MAX(1,MIN(4,scale));
    _buttons[@"framing"].selected=_fill || _zoom>1;
    [self layout];
}
- (void)framingMenu {
    NSMenu *menu=[NSMenu new];
    [self menuItem:menu title:@"Fit to Window" event:@"fit" value:0 shortcut:@"" checked:!_fill && _zoom==1];
    [self menuItem:menu title:@"Fill Window" event:@"fit" value:1 shortcut:@"" checked:_fill && _zoom==1];
    [menu addItem:NSMenuItem.separatorItem];
    [self menuItem:menu title:@"Zoom In" event:@"zoom" value:1 shortcut:@"" checked:NO];
    [self menuItem:menu title:@"Zoom Out" event:@"zoom" value:-1 shortcut:@"" checked:NO];
    [self menuItem:menu title:@"Reset Zoom" event:@"zoom" value:0 shortcut:@"" checked:NO];
    [self menuItem:menu title:@"Rotate Right" event:@"rotate" value:0 shortcut:@"" checked:NO];
    [self present:menu button:_buttons[@"framing"]];
}
- (void)moveChapter:(NSInteger)delta {
    double now=_movie.time;
    NSDictionary *target=nil;
    for (NSDictionary *item in _movie.chapters) {
        double t=[item[@"time"] doubleValue];
        if (delta>0 && t>now+.05) { target=item; break; }
        if (delta<0 && t<now-1) target=item;
    }
    if (!target && delta>0) { [self toast:@"Last chapter"]; return; }
    Send(@"seek",Millis([target[@"time"] doubleValue]),nil);
    [self toast:target[@"title"] ?: @"Start"];
}

#pragma mark - Picture in Picture

- (void)closePiP {
    AVPictureInPictureController *controller=_pip;
    _pip=nil; _startingPiP=NO;
    controller.delegate=nil;
    [controller stopPictureInPicture];
    controller.contentSource=nil;
    if (controller) [_buttons[@"pip"] icon:@"pip.enter" size:16];
}
- (void)startPiP:(AVPictureInPictureController *)controller attempts:(int)attempts {
    if (controller!=_pip || !_startingPiP) return;
    if (controller.pictureInPicturePossible) { [controller startPictureInPicture]; return; }
    if (attempts==0) { [self closePiP]; [self mini]; return; }
    // The sample buffer timebase can attach asynchronously after opening.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,100*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
        [self startPiP:controller attempts:attempts-1];
    });
}
- (void)pictureInPicture {
    if (!_movie.ready || _route) return;
    if (_pip) { if (_startingPiP) [self closePiP]; else [_pip stopPictureInPicture]; return; }
    if (_mini || !AVPictureInPictureController.isPictureInPictureSupported) { [self mini]; return; }
    AVPictureInPictureControllerContentSource *source=[[AVPictureInPictureControllerContentSource alloc]
        initWithSampleBufferDisplayLayer:_movie.layer playbackDelegate:self];
    _pip=[[AVPictureInPictureController alloc] initWithContentSource:source];
    _pip.delegate=self; _startingPiP=YES;
    [self startPiP:_pip attempts:12];
}
- (void)pictureInPictureControllerDidStartPictureInPicture:(AVPictureInPictureController *)controller {
    if (controller!=_pip) return;
    _startingPiP=NO;
    [_buttons[@"pip"] icon:@"pip.exit" size:16];
}
- (void)pictureInPictureController:(AVPictureInPictureController *)controller failedToStartPictureInPictureWithError:(NSError *)error {
    if (controller!=_pip) return;
    [self closePiP];
    [self mini];
}
- (void)pictureInPictureControllerDidStopPictureInPicture:(AVPictureInPictureController *)controller {
    if (controller!=_pip) return;
    _pip.delegate=nil; _pip=nil; _startingPiP=NO;
    [_buttons[@"pip"] icon:@"pip.enter" size:16];
}
- (void)pictureInPictureController:(AVPictureInPictureController *)controller restoreUserInterfaceForPictureInPictureStopWithCompletionHandler:(void (^)(BOOL))done {
    if (controller==_pip) [_window makeKeyAndOrderFront:nil];
    done(controller==_pip);
}
- (void)pictureInPictureController:(AVPictureInPictureController *)controller setPlaying:(BOOL)playing {
    if (controller==_pip) Tap(playing?@"play":@"pause");
}
- (CMTimeRange)pictureInPictureControllerTimeRangeForPlayback:(AVPictureInPictureController *)controller {
    return CMTimeRangeMake(kCMTimeZero,CMTimeMakeWithSeconds(_movie.duration,60000));
}
- (BOOL)pictureInPictureControllerIsPlaybackPaused:(AVPictureInPictureController *)controller { return !_movie.playing; }
- (void)pictureInPictureController:(AVPictureInPictureController *)controller didTransitionToRenderSize:(CMVideoDimensions)size {}
- (void)pictureInPictureController:(AVPictureInPictureController *)controller skipByInterval:(CMTime)interval completionHandler:(void (^)(void))done {
    if (controller==_pip && CMTIME_IS_NUMERIC(interval)) Send(@"seek",Millis(_movie.time+CMTimeGetSeconds(interval)),nil);
    done();
}

#pragma mark - Optional system playback

- (void)closeRoute {
    EmberRoute *route=_route;
    _route=nil;
    [route close];
}
- (void)routeVideo {
    if (!_movie.ready || _route || _pip || _window.attachedSheet) return;
    BOOL playing=_movie.playing;
    Tap(@"pause");
    _route=[EmberRoute new];
    __weak App *weak=self;
    __weak EmberRoute *current=_route;
    [_route presentIn:_window url:_file time:_movie.time volume:_movie.volume rate:_movie.speed playing:playing
           completion:^(double seconds,BOOL resume,NSString *error) {
        App *app=weak;
        if (!app || !app->_route || app->_route!=current) return;
        app->_route=nil;
        if (!error) Send(@"seek",Millis(seconds),nil);
        if (resume) Tap(@"play");
        if (error) [app toast:error];
    }];
}
