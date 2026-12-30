// Run inside the real AppKit player with muted fixtures, isolated preferences,
// a private pasteboard and a throwaway export folder.
#define REVIEW_CHECK(c) do { if (!(c)) { NSLog(@"FAIL review: %s at %d",#c,__LINE__); exit(1); } } while (0)
- (NSEvent *)testKey:(NSString *)key code:(unsigned short)code flags:(NSEventModifierFlags)flags window:(NSWindow *)window {
    return [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:flags
        timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:window.windowNumber context:nil
        characters:key charactersIgnoringModifiers:key isARepeat:NO keyCode:code];
}
- (void)saveTestPanel:(NSView *)view name:(NSString *)name {
    if (!getenv("EMBER_REVIEW_UI")) return;
    NSBitmapImageRep *rep=[view bitmapImageRepForCachingDisplayInRect:view.bounds];
    [view cacheDisplayInRect:view.bounds toBitmapImageRep:rep];
    [[rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:[NSString stringWithFormat:@"build/%@.png",name] atomically:YES];
}
- (void)testReview {
    NSFileManager *fm=NSFileManager.defaultManager;
    NSURL *folder=[NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString] isDirectory:YES];
    REVIEW_CHECK([fm createDirectoryAtURL:folder withIntermediateDirectories:NO attributes:nil error:nil]);
    NSURL *(^file)(NSString *)=^NSURL *(NSString *name){ return [folder URLByAppendingPathComponent:name]; };
    NSURL *source=file(@"Take 2.mp4");
    NSURL *example=[NSURL fileURLWithPath:@"build/fixtures/Orbit.mp4"];
    for (NSString *name in @[@"Take 10.mp4",@"Take 2.mp4",@"Take 1.mp4"])
        REVIEW_CHECK([fm copyItemAtURL:example toURL:file(name) error:nil]);
    _testClipURL=file(@"Test.mov");
    __block NSInteger step=0;
    __block double since=CACurrentMediaTime(),start=0;
    __block ReelMedia *original=nil;
    __block NSUInteger query=0;
    __block BOOL expanded=NO;
    NSArray *queries=@[@"s",@"su",@"sum",@"summ",@"summe",@"summer",@"summer t",@"summer tr",
                       @"summer tri",@"summer trip",@"summer trip 1",@"summer trip 12"];
    NSMutableArray<NSNumber *> *latency=[NSMutableArray array];
    [NSTimer scheduledTimerWithTimeInterval:.012 repeats:YES block:^(NSTimer *timer){
        App *app=self;
        ReelMedia *m=app->_movie;
        EmberCommands *commands=app->_commands;
        double now=CACurrentMediaTime();
        if (now-since>6 || app->_fatal || m.error) {
            NSLog(@"FAIL review step %ld at %.3f, queue %ld, caption %@, toast %@, sheet %@",step,m.time,
                  app->_queueSize,app->_caption.stringValue,app->_toast.stringValue,app->_window.attachedSheet);
            exit(1);
        }
        switch (step) {
            case 0:
                [app files:@[source]]; break;
            case 1:
                if (!m.ready || m.time<.6 || m.subtitleTracks.count==0) return;
                Tap(@"pause"); Send(@"seek",4100,nil); break;
            case 2:
                if (m.playing || ![app->_caption.stringValue containsString:@"suitcase"]) return;
                original=m; Tap(@"list"); break;
            case 3:
                if (!expanded && app->_queueSize==1 && !app->_sidebar.hidden) {
                    REVIEW_CHECK(!app->_queueFolder.hidden);
                    expanded=YES; [app->_queueFolder performClick:nil]; return;
                }
                if (app->_queueSize!=3 || app->_rows.count!=3) return;
                REVIEW_CHECK(app->_queueFolder.hidden);
                REVIEW_CHECK(app->_index==1 && m==original && !m.playing && fabs(m.time-4.1)<.02);
                REVIEW_CHECK([app->_rows[2][2] hasSuffix:@"Take 10.mp4"]);
                Tap(@"escape"); Send(@"lineJump",1,nil); break;
            case 4:
                if (fabs(m.time-5.8)>.02 || m.playing) return;
                Tap(@"undoSeek"); break;
            case 5:
                if (fabs(m.time-4.1)>.02) return;
                Tap(@"lineLoop"); break;
            case 6:
                if (!m.playing || fabs(app->_line.loopIn-3)>.02 || fabs(app->_line.loopOut-5.4)>.02) return;
                Tap(@"pause"); Tap(@"lineLoop");
                Send(@"seek",3210,nil); Send(@"clipMark",-1,nil);
                Send(@"seek",5080,nil); Send(@"clipMark",1,nil);
                Tap(@"copyTranscript"); break;
            case 7: {
                NSString *text=[[app textPasteboard] stringForType:NSPasteboardTypeString];
                if (![text containsString:@"suitcase"] || !app->_line.selectionOnly) return;
                REVIEW_CHECK(![text containsString:@"sunrise"] && ![text containsString:@"stars"]);
                REVIEW_CHECK(fabs(app->_line.loopIn-3.21)<.005 && fabs(app->_line.loopOut-5.08)<.005);
                [app->_testBoard releaseGlobally]; app->_testBoard=nil;
                start=now;
                Tap(@"exportClip"); break;
            }
            case 8: {
                if (![fm fileExistsAtPath:app->_testClipURL.path] || app->_clip) return;
                REVIEW_CHECK([fm contentsEqualAtPath:source.path andPath:example.path]);
                NSLog(@"PASS folder expansion, navigation, undo, loop, selected transcript, clip saved in %.1f ms (12 ms polling)",1000*(now-start));
                app->_stills=[EmberStills new]; app->_stills.folder=folder;
                Tap(@"numberedFrame"); Tap(@"numberedFrame");
                Tap(@"clipMark"); Send(@"skipSetting",1,@"2"); Tap(@"back"); break;
            }
            case 9:
                if (![fm fileExistsAtPath:file(@"Frame 0002.png").path] || fabs(m.time-3.08)>.02) return;
                REVIEW_CHECK([fm fileExistsAtPath:file(@"Frame 0001.png").path]);
                REVIEW_CHECK([app->_buttons[@"back"].toolTip containsString:@"2 Seconds"]);
                REVIEW_CHECK([app key:[app testKey:@"k" code:40 flags:NSEventModifierFlagCommand window:app->_window]]);
                break;
            case 10: {
                NSWindow *sheet=app->_window.attachedSheet;
                if (!sheet || now-since<.24) return;
                NSSearchField *search=[commands valueForKey:@"search"];
                [app saveTestPanel:sheet.contentView name:@"commands-test"];
                // The palette's own sheet must not invalidate commands
                // that will open a different sheet after dismissal.
                for (NSString *name in @[@"Save Last 30 Seconds", @"Save Frame As"]) {
                    search.stringValue=name;
                    [search.delegate controlTextDidChange:[NSNotification notificationWithName:NSControlTextDidChangeNotification object:search]];
                    NSArray *matches=[commands valueForKey:@"matches"];
                    REVIEW_CHECK([[(NSMenuItem *)matches.firstObject title] hasPrefix:name]);
                }
                search.stringValue=@"mark in";
                [search.delegate controlTextDidChange:[NSNotification notificationWithName:NSControlTextDidChangeNotification object:search]];
                REVIEW_CHECK([app key:[app testKey:@"\r" code:36 flags:0 window:sheet]]);
                break;
            }
            case 11:
                if (app->_window.attachedSheet || fabs(app->_line.loopIn-3.08)>.02 || now-since<.25) return;
                Tap(@"bindings"); break;
            case 12: {
                NSWindow *sheet=app->_window.attachedSheet;
                if (!sheet || now-since<.24) return;
                NSSearchField *search=[commands valueForKey:@"search"];
                search.stringValue=@"mark out";
                [search.delegate controlTextDidChange:[NSNotification notificationWithName:NSControlTextDidChangeNotification object:search]];
                REVIEW_CHECK([app key:[app testKey:@"\r" code:36 flags:0 window:sheet]]);
                REVIEW_CHECK([app key:[app testKey:@"i" code:34 flags:0 window:sheet]]);
                REVIEW_CHECK([[commands item:@"clipMark" value:1].keyEquivalent isEqual:@"o"]);
                REVIEW_CHECK([app key:[app testKey:@"j" code:38 flags:0 window:sheet]]);
                REVIEW_CHECK([[commands item:@"clipMark" value:1].keyEquivalent isEqual:@"j"]);
                REVIEW_CHECK([app key:[app testKey:@"\e" code:53 flags:0 window:sheet]]);
                Send(@"seek",6700,nil);
                break;
            }
            case 13:
                if (app->_window.attachedSheet || now-since<.24) return;
                REVIEW_CHECK(![app key:[app testKey:@"o" code:31 flags:0 window:app->_window]]);
                REVIEW_CHECK([app key:[app testKey:@"j" code:38 flags:0 window:app->_window]]);
                break;
            case 14:
                if (fabs(app->_line.loopOut-6.7)>.01) return;
                NSLog(@"PASS numbered frame pair, custom seek, palette, conflict detection and new binding");
                [app files:@[source]]; break;
            case 15:
                if (!m.ready || m==original || app->_queueSize!=1) return;
                REVIEW_CHECK(!app->_stills && app->_line.loopIn<0 && !app->_savingPNGs);
                Tap(@"autoFolder"); break;
            case 16:
                if (app->_queueSize!=4 || !app->_sidebar.hidden) return;
                Tap(@"private"); [app files:@[file(@"Take 1.mp4")]]; break;
            case 17:
                if (!app->_private || !m.ready || now-since<.45) return;
                REVIEW_CHECK(app->_queueSize==1);
                NSLog(@"PASS optional folder queue, private playback exclusion and capture folder reset");
                // Only the first file is opened. The remaining names exercise the
                // whole worker-to-AppKit result path with no user library access.
                {
                    NSMutableArray *files=[NSMutableArray arrayWithObject:source];
                    for (NSInteger i=1;i<4000;i++) {
                        NSString *base=@[@"Screen Recording 2026-12-12 at 15.36.28 - Take",@"Summer Trip - Zermatt - Camera A",
                                         @"Workshop München - Session",@"Course 12 - Episode - Working with Sound"][i%4];
                        [files addObject:file([NSString stringWithFormat:@"%@ %ld.mov",base,i])];
                    }
                    [app files:files];
                }
                break;
            case 18:
                if (!m.ready || app->_queueSize!=4000) return;
                Tap(@"pause"); Tap(@"list"); break;
            case 19:
                if (app->_rows.count!=4000) return;
                start=CACurrentMediaTime();
                Send(@"query",0,queries[0]); break;
            case 20:
                if (app->_resultsAt<=start) return;
                [latency addObject:@(1000*(app->_resultsAt-start))];
                if (++query<queries.count) {
                    start=CACurrentMediaTime();
                    Send(@"query",0,queries[query]); return;
                }
                REVIEW_CHECK([app->_rows[0][1] integerValue]==121);
                [latency sortUsingSelector:@selector(compare:)];
                NSLog(@"PASS 4000-file queue · event to AppKit table reload, 12 queries, median %.3f ms, worst %.3f ms",
                    (latency[5].doubleValue+latency[6].doubleValue)/2,latency.lastObject.doubleValue);
                REVIEW_CHECK([app->_rows[0][2] isEqual:@"Summer Trip - Zermatt - Camera A 121.mov"]);
                Send(@"query",0,@"no-such-file"); break;
            case 21:
                if (app->_rows.count!=0) return;
                Send(@"query",0,@""); break;
            case 22:
                if (app->_rows.count!=4000) return;
                REVIEW_CHECK([app->_rows[0][2] isEqual:@"Take 2.mp4"]);
                REVIEW_CHECK([app->_rows[3999][1] integerValue]==3999);
                Send(@"query",0,@"summer trip 12"); break;
            case 23:
                if (app->_rows.count==4000) return;
                REVIEW_CHECK([app->_rows[0][1] integerValue]==121);
                NSLog(@"PASS empty matches, clear and refilter using original queue IDs");
                Tap(@"escape"); Tap(@"intervals"); break;
            case 24: {
                NSWindow *sheet=app->_window.attachedSheet;
                if (!sheet || now-since<.24) return;
                [app saveTestPanel:sheet.contentView name:@"gestures-test"];
                NSView *gestures=[commands valueForKey:@"gestures"];
                for (NSView *v in gestures.subviews) {
                    if ([v.identifier isEqual:@"doubleClick"]) {
                        NSPopUpButton *popup=(NSPopUpButton *)v;
                        [popup selectItemAtIndex:0];
                        [popup sendAction:popup.action to:popup.target];
                    }
                }
                REVIEW_CHECK(app->_stage.instantClick);
                REVIEW_CHECK([app key:[app testKey:@"\e" code:53 flags:0 window:sheet]]);
                Tap(@"home"); break;
            }
            case 25:
                if (m) return;
                [timer invalidate]; [fm removeItemAtURL:folder error:nil];
                [app->_prefs removePersistentDomainForName:[NSString stringWithFormat:@"dev.ember.test.%d",getpid()]];
                [NSApp terminate:nil]; return;
        }
        step++; since=now;
    }];
}
#undef REVIEW_CHECK
