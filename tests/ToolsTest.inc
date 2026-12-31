// Real AppKit controls, muted files and isolated preferences.
#define TOOLS_CHECK(x) do { if (!(x)) { NSLog(@"FAIL tools %s at %d",#x,__LINE__); exit(1); } } while (0)
- (void)testTools {
    NSFileManager *fm=NSFileManager.defaultManager;
    NSURL *root=[NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString] isDirectory:YES];
    TOOLS_CHECK([fm createDirectoryAtURL:root withIntermediateDirectories:NO attributes:nil error:nil]);
    NSURL *(^file)(NSString *)=^NSURL *(NSString *name){ return [root URLByAppendingPathComponent:name isDirectory:NO]; };
    NSURL *a=file(@"Séance 1.mp4"), *b=file(@"Séance 2.mp4"), *c=file(@"Séance 10.mp4");
    for (NSURL *url in @[a,b,c]) TOOLS_CHECK([fm copyItemAtURL:[NSURL fileURLWithPath:@"build/fixtures/Orbit.mp4"] toURL:url error:nil]);
    NSURL *relative=file(@"Relative.m3u8");
    NSString *list=@"\uFEFF#EXTM3U\r\nSéance 2.mp4\r\nhttps://invalid.example/URL.mp4\nOther.m3u\nMissing.mp4\nSéance 1.mp4\n";
    TOOLS_CHECK([list writeToURL:relative atomically:YES encoding:NSUTF8StringEncoding error:nil]);
    NSUInteger skipped=0;
    NSArray *read=readPlaylist(relative,&skipped);
    TOOLS_CHECK(skipped==3 && read.count==2 && [[read[0] path] isEqual:b.path] && [[read[1] path] isEqual:a.path]);
    _testPlaylist=file(@"Saved.m3u8");
    __block NSInteger step=0;
    __block CFTimeInterval since=CACurrentMediaTime();
    __block ReelMedia *initial=nil;
    __block NSArray *before=nil;
    [NSTimer scheduledTimerWithTimeInterval:.02 repeats:YES block:^(NSTimer *timer){
        App *app=self;
        ReelMedia *m=app->_movie;
        double now=CACurrentMediaTime();
        if (now-since>8 || m.error || app->_fatal) {
            NSLog(@"FAIL tools step %ld at %.6f index %ld playing %d, %@, %@",step,m.time,app->_index,m.playing,m.error,app->_toast.stringValue);
            exit(1);
        }
        switch (step) {
            case 0:
                [app files:@[root]]; break;
            case 1:
                if (!m.ready || !m.playing || app->_queueSize!=3 || m.time<.08) return;
                TOOLS_CHECK([app->_file.path isEqual:a.path]);
                Tap(@"next"); break;
            case 2:
                if (app->_index!=1 || !m.ready || !m.playing || m.time<.08) return;
                initial=m;
                Tap(@"pause"); Send(@"seek",4100,nil); Tap(@"list"); break;
            case 3: {
                if (m.playing || app->_rows.count!=3 || fabs(m.time-4.1)>.01) return;
                TOOLS_CHECK([app canMoveQueue] && !app->_queueSave.hidden);
                TOOLS_CHECK([app tableView:app->_table pasteboardWriterForRow:1]!=nil);
                NSEvent *up=[app testKey:@"\uF700" code:126 flags:NSEventModifierFlagOption window:app->_window];
                TOOLS_CHECK([app key:up]); break;
            }
            case 4:
                if (app->_index!=0 || app->_table.selectedRow!=0) return;
                TOOLS_CHECK(initial==m && !m.playing && fabs(m.time-4.1)<.01);
                TOOLS_CHECK([app->_rows[0][2] isEqual:b.lastPathComponent]);
                Tap(@"savePlaylist"); break;
            case 5: {
                if (![app->_queueSource isEqual:app->_testPlaylist.path]) return;
                NSArray *items=readPlaylist(app->_testPlaylist,NULL);
                TOOLS_CHECK(items.count==3 && [[items[0] path] isEqual:b.path] && [[items[1] path] isEqual:a.path]);
                [app files:@[root]]; break;
            }
            case 6:
                if (m==initial || app->_index!=1 || !m.ready || !m.playing || m.time<4) return;
                TOOLS_CHECK([app->_file.path isEqual:b.path]);
                NSLog(@"PASS local playlist round trip, keyboard reorder in place, natural folder resume");
                initial=m;
                [app files:@[app->_testPlaylist]]; break;
            case 7:
                if (m==initial || !m.ready || !m.playing) return;
                TOOLS_CHECK(app->_index==0 && app->_queueSize==3 && [app->_file.path isEqual:b.path]);
                Tap(@"next"); break;
            case 8:
                if (app->_index!=1 || !m.ready || !m.playing) return;
                initial=m;
                [app files:@[app->_testPlaylist]]; break;
            case 9:
                if (m==initial || !m.ready || !m.playing) return;
                TOOLS_CHECK(app->_index==1 && [app->_file.path isEqual:a.path]);
                Tap(@"scrubStart"); Send(@"scrubFrame",4154,nil); break;
            case 10:
                if (m.playing || fabs(m.time-99./24)>.0001) return;
                Send(@"frame",1,nil); Send(@"frame",1,nil); break;
            case 11:
                if (fabs(m.time-101./24)>.0001) return;
                Send(@"frame",-1,nil); break;
            case 12:
                if (fabs(m.time-100./24)>.0001) return;
                Send(@"frame",1,nil); Send(@"seek",3000,nil); Tap(@"hud"); break;
            case 13: {
                NSTextField *stats=[app->_hud valueForKey:@"resources"];
                if (![stats.stringValue containsString:@"MB"] || now-since<.25) return;
                TOOLS_CHECK(fabs(m.time-3)<.001 && !m.playing && ![app->_hud hitTest:NSZeroPoint]);
                [app saveTestPanel:app->_hud name:@"performance-test"];
                NSLog(@"PASS playlist resume, frame snap, rapid forward and reverse steps, seek supersession, live HUD");
                Tap(@"hud"); Tap(@"enhance"); break;
            }
            case 14: {
                EmberEqualizer *sheet=(id)app->_window.attachedSheet;
                if (!sheet || now-since<.3) return;
                TOOLS_CHECK(!app->_hud && [sheet isKindOfClass:EmberEqualizer.class]);
                [app saveTestPanel:sheet.contentView name:@"enhance-test"];
                for (NSView *view in sheet.contentView.subviews) {
                    if ([view isKindOfClass:NSSlider.class]) {
                        NSSlider *slider=(NSSlider *)view;
                        slider.integerValue=slider.tag-2;
                        [slider sendAction:slider.action to:slider.target];
                    }
                }
                [[sheet valueForKey:@"dialogue"] performClick:nil];
                [[sheet valueForKey:@"normalize"] performClick:nil];
                break;
            }
            case 15: {
                NSDictionary *d=[app->_prefs dictionaryForKey:@"audioEnhancements"];
                if (now-since<.25) return;
                TOOLS_CHECK([d[@"normalize"] boolValue] && [d[@"dialogue"] boolValue] && [d[@"bass"] integerValue]==-2);
                EmberEqualizer *sheet=(id)app->_window.attachedSheet;
                TOOLS_CHECK([NSApp sendAction:@selector(reset:) to:sheet from:nil]);
                [sheet finish:nil];
                break;
            }
            case 16: {
                if (app->_window.attachedSheet) return;
                NSDictionary *d=[app->_prefs dictionaryForKey:@"audioEnhancements"];
                for (NSNumber *value in d.allValues) TOOLS_CHECK(value.integerValue==0);
                before=[app->_prefs arrayForKey:@"queueHistory"]; initial=m;
                Tap(@"private"); [app files:@[app->_testPlaylist]]; break;
            }
            case 17:
                if (m==initial || !app->_private || !m.ready || !m.playing) return;
                TOOLS_CHECK(app->_index==0 && [app->_file.path isEqual:b.path]);
                TOOLS_CHECK([before isEqual:[app->_prefs arrayForKey:@"queueHistory"]]);
                TOOLS_CHECK(![app validateMenuItem:[app->_commands item:@"savePlaylist" value:0]]);
                TOOLS_CHECK(!app->_frameTimes && !app->_speech && !app->_hud);
                Tap(@"home"); break;
            case 18:
                if (m) return;
                NSLog(@"PASS EQ controls, reset, private playlist suppression and cleanup");
                [timer invalidate]; [fm removeItemAtURL:root error:nil];
                [app->_prefs removePersistentDomainForName:[NSString stringWithFormat:@"dev.ember.test.%d",getpid()]];
                [NSApp terminate:nil]; return;
        }
        step++; since=now;
    }];
}
#undef TOOLS_CHECK
