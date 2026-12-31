// This is compiled only into the development test bundle, with its own
// defaults domain. Test the real Blood event loop, renderer and AppKit adapters.
- (void)measurePlayback {
    // Only two snapshots. A separate process samples CPU and footprint.
    double length=atof(getenv("EMBER_PLAYBACK_BENCH"));
    if (getenv("EMBER_PINNED")) _keepControls=YES;
    if (length<1 || length>300) exit(2);
    // Optional real preview and seek during warm-up, before either counter.
    __block BOOL previewed=getenv("EMBER_BENCH_PREVIEW")==NULL;
    if (!previewed) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC),dispatch_get_main_queue(),^{
            [self->_line.thumb request:5.5 completion:^(NSImage *still){ previewed=still.size.width>0; }];
            [self->_movie seek:10.5];
        });
    }
    if (getenv("EMBER_VISIBLE")) dispatch_async(dispatch_get_main_queue(), ^{ [self->_window orderFrontRegardless]; });
    for (int i=0;i<2;i++) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(4+i*length)*NSEC_PER_SEC),dispatch_get_main_queue(),^{
            ReelMedia *movie=self->_movie;
            double at=clock_gettime_nsec_np(CLOCK_REALTIME)/1e9, time=movie.time;
            if (!movie.playing || movie.error || !movie.ready || !previewed ||
                time<(getenv("EMBER_BENCH_PREVIEW") ? 12 : 2)) {
                NSLog(@"Playback failed at %.3f %@",time,movie.error); exit(1);
            }
            BOOL visible=(self->_window.occlusionState&NSWindowOcclusionStateVisible)!=0;
            AVSampleBufferVideoRenderer *renderer=movie.layer.sampleBufferRenderer;
            [renderer loadVideoPerformanceMetricsWithCompletionHandler:^(AVVideoPerformanceMetrics *m) {
                dispatch_async(dispatch_get_main_queue(),^{
                    printf("%.9f,%.6f,%d,%d,%ld,%ld,%ld,%f\n",at,time,visible,self->_hidden,
                        m?(long)m.totalNumberOfFrames:-1L,
                        m?(long)m.numberOfDroppedFrames:-1L,
                        m?(long)m.numberOfCorruptedFrames:-1L,
                        m?m.totalAccumulatedFrameDelay:-1.);
                    fflush(stdout);
                    if (i) {
                        CVPixelBufferRef frame=[movie copyPicture];
                        if (!frame) { NSLog(@"Missing last picture"); exit(1); }
                        if (getenv("EMBER_EXPECT_DIRECT") && !movie.usingDirectOutput) { NSLog(@"System path used"); exit(1); }
                        printf("%zux%zu\n",CVPixelBufferGetWidth(frame),CVPixelBufferGetHeight(frame));
                        CVPixelBufferRelease(frame);
                        [self->_prefs removePersistentDomainForName:[NSString stringWithFormat:@"dev.ember.test.%d",getpid()]];
                        fflush(stdout);
                        [NSApp performSelector:@selector(terminate:) withObject:nil afterDelay:0];
                    }
                });
            }];
        });
    }
}

// Explicit, visible, muted smoke test. Never open the system window during
// unattended CI, and never count the floating fallback as native PiP.
- (void)testPiP {
    [_window orderFrontRegardless];
    __block int phase=0;
    double start=CACurrentMediaTime();
    [NSTimer scheduledTimerWithTimeInterval:.1 repeats:YES block:^(NSTimer *timer){
        double seconds=CACurrentMediaTime()-start;
        if (seconds>9) { NSLog(@"FAIL PiP timeout, phase %d",phase); exit(1); }
        if (phase==0 && self->_movie.playing && self->_movie.time>.5) {
            Tap(@"pip"); phase=1;
        } else if (phase==1 && self->_mini) {
            NSLog(@"Fallback to floating window"); [self mini]; phase=4;
        } else if (phase==1 && self->_pip.pictureInPictureActive && !self->_startingPiP) {
            [self pictureInPictureController:self->_pip setPlaying:NO]; phase=2;
        } else if (phase==2 && !self->_movie.playing) {
            [self pictureInPictureController:self->_pip setPlaying:YES]; phase=3;
        } else if (phase==3 && self->_movie.playing && self->_movie.time>1.4) {
            NSLog(@"PASS native PiP active with pause and resume");
            Tap(@"pip"); phase=4;
        } else if (phase==4 && !self->_pip && !self->_mini) {
            [timer invalidate];
            [self->_prefs removePersistentDomainForName:[NSString stringWithFormat:@"dev.ember.test.%d",getpid()]];
            [NSApp terminate:nil];
        }
    }];
}

- (void)checkMovieWindow:(CGFloat)aspect {
    NSRect frame=_window.frame, picture=_screen.frame;
    NSSize smaller=NSMakeSize(NSWidth(frame)-40,NSHeight(frame));
    [self windowWillStartLiveResize:[NSNotification notificationWithName:NSWindowWillStartLiveResizeNotification object:_window]];
    NSSize resize=[self windowWillResize:_window toSize:smaller];
    [self windowDidEndLiveResize:[NSNotification notificationWithName:NSWindowDidEndLiveResizeNotification object:_window]];
    if (!NSEqualSizes(frame.size,picture.size) || !NSEqualRects(picture,_stage.bounds) ||
        fabs(NSWidth(picture)-NSHeight(picture)*aspect)>1.5 ||
        fabs(resize.width-resize.height*aspect)>1.5) {
        NSLog(@"FAIL %@ window %@, picture %@, expected aspect %.3f",_file.lastPathComponent,
              NSStringFromRect(frame),NSStringFromRect(picture),aspect);
        exit(1);
    }
}

// Keep the offscreen window isolated from real tracking and focus events
// while the run loop waits for playback or an animation to finish.
- (void)simulatePointerEvents:(void (^)(void))events {
    __weak App *weak=self;
    _stage.pointerInside=^(BOOL inside){ [weak pointerInside:inside]; };
    events();
    _stage.pointerInside=nil;
}

- (void)movePointerInside:(BOOL)inside {
    NSEvent *event=[NSEvent enterExitEventWithType:inside?NSEventTypeMouseEntered:NSEventTypeMouseExited
        location:inside?NSMakePoint(10,10):NSMakePoint(-1,10) modifierFlags:0 timestamp:NSProcessInfo.processInfo.systemUptime
        windowNumber:_window.windowNumber context:nil eventNumber:1 trackingNumber:0 userData:NULL];
    if (inside) [_stage mouseEntered:event];
    else [_stage mouseExited:event];
}

- (void)checkPointerExit {
    NSRect picture=_screen.frame;
    [_line previewTimeAt:1];
    if (_hidden || _line.popover.hidden) { NSLog(@"FAIL expected visible controls and preview before exit"); exit(1); }
    [self movePointerInside:NO];
    if (!_hidden || !_line.popover.hidden ||
        ![_window standardWindowButton:NSWindowCloseButton].hidden || !NSEqualRects(picture,_screen.frame)) {
        NSLog(@"FAIL pointer exit left controls visible or moved the picture, playing=%d",_movie.playing); exit(1);
    }
}

- (NSEvent *)mouseEvent:(NSEventType)type at:(NSPoint)point {
    return [NSEvent mouseEventWithType:type location:point modifierFlags:0 timestamp:NSProcessInfo.processInfo.systemUptime
                          windowNumber:_window.windowNumber context:nil eventNumber:1 clickCount:1 pressure:1];
}

- (void)clickVideo {
    NSPoint center=NSMakePoint(NSMidX(_stage.bounds),NSMidY(_stage.bounds));
    [_stage mouseDown:[self mouseEvent:NSEventTypeLeftMouseDown at:center]];
    [_stage mouseUp:[self mouseEvent:NSEventTypeLeftMouseUp at:center]];
    if (_hidden || _buttons[@"toggle"].hiddenOrHasHiddenAncestor) { NSLog(@"FAIL click did not reveal controls"); exit(1); }
}

- (void)beginTests {
    if (getenv("EMBER_REVIEW")) { [self testReview]; return; }
    if (getenv("EMBER_LONG")) { [self testLongTimeline]; return; }
    NSSize homeSize=_window.frame.size;
    __block NSInteger step=0;
    __block double since=CACurrentMediaTime();
    __block BOOL preview=NO;
    __block double started=0;
    NSString *base=[NSFileManager.defaultManager.currentDirectoryPath stringByAppendingPathComponent:@"build/fixtures"];
    NSURL *(^file)(NSString *)=^NSURL *(NSString *n){ return [NSURL fileURLWithPath:[base stringByAppendingPathComponent:n]]; };
    [NSTimer scheduledTimerWithTimeInterval:0.025 repeats:YES block:^(NSTimer *timer){
        double elapsed=CACurrentMediaTime()-since;
        if (elapsed>6 || self->_fatal) {
            NSLog(@"FAIL App test %ld, t=%.3f, err=%@, rows=%lu, caption=%@, anchor=%.3f, playing=%d, track=%ld",step,self->_movie.time,self->_movie.error,self->_rows.count,self->_caption.stringValue,self->_line.anchor,self->_movie.playing,self->_selectedTrack);
            exit(1);
        }
        App *app=self;
        ReelMedia *m=self->_movie;
        switch (step) {
            case 0:
                if (app->_open.hidden || app->_art.hidden) return;
                [app files:@[[NSURL fileURLWithPath:@"tests/media/Film.mkv"]]];break;
            case 1:
                if (!m.playing || m.time<.6 || ![app->_caption.stringValue containsString:@"sunrise"]) return;
                if (m.audioTracks.count!=1 || m.subtitleTracks.count!=2) { NSLog(@"FAIL bundled tracks");exit(1); }
                step=21; since=CACurrentMediaTime(); return;
            case 21:
                if (!app->_hidden || ![app->_caption.stringValue containsString:@"suitcase"]) return;
                step=22; since=CACurrentMediaTime(); return;
            case 22:
                if (m.time<5.5 || !app->_caption.hidden) return;
                if (!app->_hidden || app->_hiddenUpdates>6 || app->_hiddenUpdates<2) {
                    NSLog(@"FAIL hidden controls refreshed %u times",app->_hiddenUpdates); exit(1);
                }
                NSLog(@"PASS subtitle appeared and cleared with %u timed UI updates while hidden",app->_hiddenUpdates);
                Tap(@"pause"); Send(@"seek",4110,nil); step=2; since=CACurrentMediaTime(); return;
            case 2:
                if (m.playing || fabs(m.time-4.11)>.01 || ![app->_caption.stringValue containsString:@"suitcase"]) return;
                [app->_line.thumb request:3.5 completion:^(NSImage *im){preview=im.size.width>=100;}];
                Tap(@"find");break;
            case 3:
                if (!preview || app->_rows.count!=7 || app->_sidebar.hidden) return;
                Send(@"query",0,@"SUITcase");break;
            case 4:
                if (app->_rows.count!=2) return;
                [app->_table selectRowIndexes:[NSIndexSet indexSetWithIndex:0] byExtendingSelection:NO];break;
            case 5:
                if (fabs(app->_line.anchor-4.11)>.01 || !m.playing || m.time<2 || m.time>3.5) return;
                [app->_table selectRowIndexes:[NSIndexSet indexSetWithIndex:1] byExtendingSelection:NO];break;
            case 6:
                if (m.time<7 || m.time>9 || fabs(app->_line.anchor-4.11)>.01) return;
                Tap(@"escape");break;
            case 7:
                if (m.playing || !app->_sidebar.hidden || fabs(m.time-4.11)>.01) return;
                Send(@"secondTrack",1,nil); Send(@"adjustRate",5,nil);
                Send(@"fit",1,nil); Send(@"zoom",1,nil); Tap(@"precise"); Tap(@"keepControls");
                step=30; since=CACurrentMediaTime(); return;
            case 30:
                if (app->_secondTrack!=1 || app->_secondCaption.hidden || ![app->_secondCaption.stringValue containsString:@"maleta"] ||
                    ![app->_caption.stringValue containsString:@"suitcase"] || fabs(m.speed-1.05)>.001 ||
                    !app->_fill || app->_zoom<1.1 || !app->_line.precise || !app->_keepControls) return;
                if (NSIntersectsRect(app->_secondCaption.frame,app->_caption.frame) ||
                    NSIntersectsRect(app->_line.frame,app->_screen.frame)) exit(1);
                Tap(@"copyLine"); step=60; since=CACurrentMediaTime(); return;
            case 60: {
                NSString *text=[[app textPasteboard] stringForType:NSPasteboardTypeString];
                if (![text containsString:@"suitcase"] || ![text containsString:@"maleta"]) return;
                Tap(@"copyTranscript"); step=61; since=CACurrentMediaTime(); return;
            }
            case 61: {
                NSString *text=[[app textPasteboard] stringForType:NSPasteboardTypeString];
                if (![text containsString:@"sunrise"] || ![text containsString:@"maleta"] || ![text containsString:@"[00:"]) return;
                [app->_testBoard releaseGlobally]; app->_testBoard=nil;
                NSLog(@"PASS copy current line and timestamped bilingual transcript on isolated pasteboard");
                Send(@"secondDelay",2000,nil); step=37; since=CACurrentMediaTime(); return;
            }
            case 37:
                if (app->_secondDelay!=2000 || app->_caption.hidden || [app->_secondCaption.stringValue containsString:@"maleta"]) return;
                Tap(@"swapTracks"); step=38; since=CACurrentMediaTime(); return;
            case 38:
                if (app->_selectedTrack!=1 || app->_delay!=2000 || app->_secondTrack!=0 || app->_secondDelay!=0 ||
                    ![app->_secondCaption.stringValue containsString:@"suitcase"]) return;
                Tap(@"swapTracks"); Send(@"secondDelay",-2000,nil);
                Tap(@"captions"); Send(@"zoom",0,nil); Send(@"rate",100,nil); Tap(@"precise"); Tap(@"keepControls");
                step=31; since=CACurrentMediaTime(); return;
            case 31:
                if (!app->_caption.hidden || !app->_secondCaption.hidden || app->_zoom!=1 || app->_fill ||
                    app->_line.precise || app->_keepControls || m.speed!=1) return;
                Tap(@"captions"); Send(@"chapter",1,nil); step=32; since=CACurrentMediaTime(); return;
            case 32:
                if (fabs(m.time-8)>.01 || m.playing) return;
                Send(@"chapter",-1,nil); step=33; since=CACurrentMediaTime(); return;
            case 33:
                if (fabs(m.time-4)>.01 || m.playing) return;
                NSLog(@"PASS simultaneous English and Spanish, visibility, zoom, fit, precision, fine speed and chapters");
                Send(@"seek",4110,nil); Send(@"track",1,nil); step=20; since=CACurrentMediaTime(); return;
            case 20:
                if (app->_secondTrack!=-1 || !app->_secondCaption.hidden || ![app->_caption.stringValue containsString:@"maleta"]) return;
                Send(@"track",0,nil);Tap(@"captions");Tap(@"replay");step=8;since=CACurrentMediaTime();return;
            case 8:
                if (!m.playing || app->_selectedTrack!=-1 || ![app->_caption.stringValue containsString:@"sunrise"]) return;
                NSLog(@"PASS film, thumbnail, embedded captions, search, preview twice, restore paused position, replay");
                [app files:@[file(@"Orbit.mkv"),file(@"Orbit.mp4"),file(@"Orbit.webm")]];break;
            case 9:
                if (!m.playing || m.audioTracks.count!=2 || m.time<.2) return;
                Send(@"audio",1,nil);Tap(@"pause");Send(@"seek",6500,nil);Tap(@"pin");Tap(@"persist");break;
            case 10:
                if (m.audioIndex!=1 || m.playing || fabs(m.time-6.5)>.05 || ![app history][@"marks"] || [[app history][@"ms"] integerValue]!=6500) return;
                [app files:@[file(@"Extra.srt")]];break;
            case 11:
                if (![app->_caption.stringValue containsString:@"totale"]) return;
                Tap(@"list");break;
            case 12:
                if (app->_rows.count!=3) return;
                app->_search.stringValue=@"mp4 ORBIT";
                [app controlTextDidChange:[NSNotification notificationWithName:NSControlTextDidChangeNotification object:app->_search]];
                step=62; since=CACurrentMediaTime(); return;
            case 62:
                if (app->_rows.count!=1 || [app->_rows[0][1] integerValue]!=1) return;
                [app control:app->_search textView:[NSTextView new] doCommandBySelector:@selector(moveDown:)];
                if (app->_index!=0 || app->_table.selectedRow!=0) exit(1);
                [app control:app->_search textView:[NSTextView new] doCommandBySelector:@selector(insertNewline:)];
                step=13; since=CACurrentMediaTime(); return;
            case 13:
                if (![app->_file.pathExtension isEqual:@"mp4"] || !m.playing || m.time<.1 || !m.subtitleTracks.count) return;
                if (app->_queueSize!=3 || app->_index!=1) return;
                Tap(@"pause"); Send(@"seek",2250,nil); Tap(@"airplay"); step=35; since=CACurrentMediaTime(); return;
            case 35:
                if (!app->_route || !app->_window.attachedSheet || elapsed<.5 || m.playing) return;
                [app->_route close]; step=36; since=CACurrentMediaTime(); return;
            case 36:
                if (app->_route || app->_window.attachedSheet || m.playing || fabs(m.time-2.25)>.05) return;
                NSLog(@"PASS paused AirPlay sheet handoff and return");
                Send(@"queueMode",2,nil); Tap(@"end"); step=34; since=CACurrentMediaTime(); return;
            case 34:
                if (app->_queueMode!=2 || !m.playing || app->_index!=1 || m.time>.2) return;
                Send(@"queueMode",0,nil); Tap(@"next"); step=14; since=CACurrentMediaTime(); return;
            case 14:
                if (![app->_file.pathExtension isEqual:@"webm"] || !m.playing || m.time<.1) return;
                Send(@"choose",0,nil);break;
            case 15:
                if (![app->_file.pathExtension isEqual:@"mkv"] || !m.playing || m.time<6.49 || m.audioIndex!=1) return;
                Tap(@"pause"); Send(@"seek",2010,nil);Tap(@"loop"); Send(@"seek",3010,nil);Tap(@"loop"); Tap(@"play");break;
            case 16:
                if (!m.playing || m.time<2 || m.time>2.8 || app->_line.loopOut<3) return;
                Tap(@"loop"); Tap(@"private");Send(@"seek",5800,nil);Tap(@"persist"); Tap(@"home");break;
            case 17:
                if (m || !app->_private || app->_open.hidden) return;
                if ([[[app->_prefs dictionaryForKey:@"history"][file(@"Orbit.mkv").path] objectForKey:@"ms"] integerValue]!=6500) exit(1);
                NSLog(@"PASS queue, app resume, bookmark, track switch, sidecar file, MP4, MKV, VP9 WebM, loop and private playback");
                [app files:@[file(@"missing.mkv")]];break;
            case 18:
                if (!m.error || app->_status.hidden) return;
                started=CACurrentMediaTime();[app files:@[file(@"Orbit.mp4")]];break;
            case 19: {
                if (!m.playing || !m.ready) return;
                CVPixelBufferRef p=[m copyPicture];
                if (!p) return;
                CVPixelBufferRelease(p);
                NSLog(@"PASS unreadable file recovery, displayed frame after %.0f ms",1000*(CACurrentMediaTime()-started));
                [app simulatePointerEvents:^{
                    [app movePointerInside:YES];
                    [app checkPointerExit];
                    [app clickVideo];
                }];
                step=50; since=CACurrentMediaTime(); return;
            }
            case 50: {
                if (m.playing) return;
                [app simulatePointerEvents:^{ [app checkPointerExit]; }];
                break;
            }
            case 51: {
                if (elapsed<.3) return;
                if (!app->_buttons[@"toggle"].hiddenOrHasHiddenAncestor) { NSLog(@"FAIL paused controls did not fade out"); exit(1); }
                [app simulatePointerEvents:^{
                    [app movePointerInside:YES];
                    [app windowDidResignKey:[NSNotification notificationWithName:NSWindowDidResignKeyNotification object:app->_window]];
                    if (!app->_hidden) { NSLog(@"FAIL controls stayed visible on focus loss"); exit(1); }
                    [app movePointerInside:YES];
                    NSPoint start=[app->_line convertPoint:NSMakePoint(18,10) toView:nil];
                    [app->_line mouseDown:[app mouseEvent:NSEventTypeLeftMouseDown at:start]];
                    [app->_line mouseUp:[app mouseEvent:NSEventTypeLeftMouseUp at:NSMakePoint(-10,start.y)]];
                }];
                break;
            }
            case 52: {
                if (elapsed<.3) return;
                if (m.playing || !app->_controls.hidden || !app->_line.popover.hidden) {
                    NSLog(@"FAIL releasing a scrub outside left the paused overlay visible"); exit(1);
                }
                [app simulatePointerEvents:^{
                    [app clickVideo];
                    [app movePointerInside:NO]; // Leave before the delayed single click resumes playback.
                }];
                break;
            }
            case 53: {
                if (!m.playing || elapsed<.3) return;
                if (!app->_hidden || !app->_controls.hidden) { NSLog(@"FAIL resume revealed controls after exit"); exit(1); }
                [app simulatePointerEvents:^{
                    [app movePointerInside:YES];
                    [app hideControls];
                    [app movePointerInside:YES]; // Reverse an in-flight idle fade.
                }];
                break;
            }
            case 54: {
                if (elapsed<.3) return;
                NSPoint center=NSMakePoint(NSMidX(app->_stage.bounds),NSMidY(app->_stage.bounds));
                if (!m.playing || app->_hidden || app->_controls.hidden || app->_controls.alphaValue<.99 ||
                    [app->_stage hitTest:center]!=app->_stage) {
                    NSLog(@"FAIL re-entry did not restore controls and video clicks"); exit(1);
                }
                NSLog(@"PASS pointer exit playing and paused, focus loss, outside scrub release, click to pause/resume and re-entry");
                [app files:@[file(@"Small.mp4"),file(@"Portrait.mp4")]];
                step=40; since=CACurrentMediaTime(); return;
            }
            case 40: {
                if (!m.playing || ![app->_file.lastPathComponent isEqual:@"Small.mp4"]) return;
                NSRect frame=app->_window.frame;
                if (!NSEqualSizes(frame.size,NSMakeSize(320,240))) { NSLog(@"FAIL small window %@",NSStringFromRect(frame)); exit(1); }
                [app checkMovieWindow:4./3];
                [app hideControls];
                if (!app->_hidden || !NSEqualRects(frame,app->_window.frame)) exit(1);
                [app checkMovieWindow:4./3];
                [app showControls];
                if (app->_hidden || !NSEqualRects(frame,app->_window.frame)) exit(1);
                [app checkMovieWindow:4./3];
                [app->_line previewTimeAt:1];
                if (!NSContainsRect(app->_stage.bounds,app->_line.popover.frame) ||
                    NSIntersectsRect(app->_line.popover.frame,app->_line.frame)) exit(1);
                [app->_line exit];
                Tap(@"find"); break;
            }
            case 41:
                if (app->_sidebar.hidden) return;
                if (NSWidth(app->_window.frame)<620) exit(1);
                Tap(@"escape"); break;
            case 42:
                if (!app->_sidebar.hidden) return;
                if (!NSEqualSizes(app->_window.frame.size,NSMakeSize(320,240))) exit(1);
                [app checkMovieWindow:4./3];
                Tap(@"next"); break;
            case 43:
                if (!m.playing || ![app->_file.lastPathComponent isEqual:@"Portrait.mp4"]) return;
                if (app->_angle%2!=1) { NSLog(@"FAIL portrait rotation"); exit(1); }
                [app checkMovieWindow:9./16];
                Tap(@"rotate"); break;
            case 44:
                if (app->_angle%2) return;
                [app checkMovieWindow:16./9];
                Tap(@"home"); break;
            case 45:
                if (m || app->_open.hidden) return;
                if (!NSEqualSizes(homeSize,app->_window.frame.size)) {
                    NSLog(@"FAIL home window size"); exit(1);
                }
                NSLog(@"PASS small window, stable controls, portrait metadata, manual rotation and Home");
                [timer invalidate];[app->_prefs removePersistentDomainForName:[NSString stringWithFormat:@"dev.ember.test.%d",getpid()]];
                [NSApp terminate:nil];return;
        }
        step++; since=CACurrentMediaTime();
    }];
}

// Exercise the real app on both remuxes. The last distinctive line is at
// 1:59:56. Playback begins at 42:18 and must return there after the preview.
- (void)testLongTimeline {
    __block NSInteger step=0, container=0;
    __block double since=CACurrentMediaTime(), opened=0;
    NSArray *names=@[@"Long.mkv",@"Long.mp4"];
    [NSTimer scheduledTimerWithTimeInterval:.01 repeats:YES block:^(NSTimer *timer){
        NSString *file=names[container];
        NSURL *url=[NSURL fileURLWithPath:[@"build/fixtures" stringByAppendingPathComponent:file]];
        ReelMedia *m=self->_movie;
        double elapsed=CACurrentMediaTime()-since;
        if (elapsed>12 || self->_fatal || m.error) {
            NSLog(@"FAIL %@ step %ld t=%.3f error=%@ results=%lu caption=%@ audio=%ld rate=%.2f",file,step,m.time,m.error,self->_rows.count,self->_caption.stringValue,m.audioIndex,m.speed);
            exit(1);
        }
        switch (step) {
            case 0:
                opened=CACurrentMediaTime();
                [self files:@[url]]; break;
            case 1:
                if (!m.playing || m.duration<7190 || m.audioTracks.count!=2 || m.chapters.count!=12 || m.size.width!=3840) return;
                Tap(@"pause"); Send(@"audio",1,nil); Send(@"rate",125,nil); Send(@"seek",2538000,nil); Tap(@"find"); break;
            case 2:
                if (m.playing || self->_rows.count!=3612 || fabs(m.time-2538)>.01 || m.audioIndex!=1) return;
                NSLog(@"%@ ready with all 3600 lines and 12 chapters after %.0f ms",file,1000*(CACurrentMediaTime()-opened));
                Send(@"query",0,@"last lighthouse"); break;
            case 3:
                if (self->_rows.count!=1 || ![self->_rows[0][2] isEqual:@"Last lighthouse"]) return;
                NSLog(@"%@ query to result list in %.1f ms (10 ms polling)",file,elapsed*1000);
                [self->_table selectRowIndexes:[NSIndexSet indexSetWithIndex:0] byExtendingSelection:NO]; break;
            case 4: {
                if (!m.playing || m.time<7196 || ![self->_caption.stringValue isEqual:@"Last lighthouse"]) return;
                CVPixelBufferRef frame=[m copyPicture];
                if (!frame) return;
                CVPixelBufferRelease(frame);
                Tap(@"persist"); Tap(@"escape"); break;
            }
            case 5:
                if (m.playing || fabs(m.time-2538)>.01 || !self->_sidebar.hidden || [[self history][@"ms"] integerValue]!=2538000) return;
                Tap(@"scrubStart"); Send(@"scrub",3141000,nil); Send(@"scrubEnd",4179000,nil); break;
            case 6:
                if (m.playing || fabs(m.time-4179)>.01) return;
                Tap(@"undoSeek"); break;
            case 7:
                if (m.playing || fabs(m.time-2538)>.01) return;
                Tap(@"home"); break;
            case 8:
                if (m) return;
                Send(@"rate",100,nil); [self files:@[url]]; break;
            case 9:
                if (!m.playing || m.time<2538.1 || m.time>2540 || m.audioIndex!=1 || fabs(m.speed-1.25)>.001) return;
                Send(@"seek",7199350,nil); break;
            case 10:
                if (!m.ended || m.playing || [[self history][@"ms"] integerValue]!=0) return;
                NSLog(@"PASS %@ track and speed, search near end, preview, resume protection, undo scrub, reopen, EOF",file);
                Tap(@"home"); break;
            case 11:
                if (m) return;
                if (++container<2) { step=0; since=CACurrentMediaTime();return; }
                [timer invalidate];
                [self->_prefs removePersistentDomainForName:[NSString stringWithFormat:@"dev.ember.test.%d",getpid()]];
                [NSApp terminate:nil];return;
        }
        step++; since=CACurrentMediaTime();
    }];
}

// Wall time starts in the parent immediately before spawning the app. The
// renderer is offscreen. This cannot measure display scanout or audible sound.
- (void)measureOpen {
    __block BOOL polled=NO;
    [NSTimer scheduledTimerWithTimeInterval:.003 repeats:YES block:^(NSTimer *timer){
        if (!polled && self->_movie) { measure("polling renderer"); polled=YES; }
        CVPixelBufferRef frame=[self->_movie copyPicture];
        if (!frame) return;
        CVPixelBufferRelease(frame);
        [timer invalidate];
        measure("frame");
        puts("frame");
        fflush(stdout);
        [self->_prefs removePersistentDomainForName:[NSString stringWithFormat:@"dev.ember.test.%d",getpid()]];
        [NSApp terminate:nil];
    }];
}

#include "ReviewTest.inc"
#include "ToolsTest.inc"
#include "LibraryTest.inc"
