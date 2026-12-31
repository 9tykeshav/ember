// Run in the offscreen AppKit test app, with clips from verify-library.sh.
#define LIBRARY_CHECK(x) do { if (!(x)) { NSLog(@"FAIL library %s at %d",#x,__LINE__); exit(1); } } while (0)
- (void)testLibrary {
    NSURL *folder=[NSURL fileURLWithPath:@(getenv("EMBER_LIBRARY")) isDirectory:YES];
    NSURL *first=[folder URLByAppendingPathComponent:@"Part 2.mp4"];
    NSURL *second=[folder URLByAppendingPathComponent:@"Part 10.mkv"];
    __block NSInteger step=0;
    __block CFTimeInterval since=CACurrentMediaTime();
    __block ReelMedia *playing=nil;
    __block int64_t bookmark=0;
    [NSTimer scheduledTimerWithTimeInterval:.02 repeats:YES block:^(NSTimer *timer){
        App *app=self;
        ReelMedia *movie=app->_movie;
        EmberLibrary *sheet=app->_library;
        NSTableView *table=[sheet valueForKey:@"table"];
        NSSearchField *search=[sheet valueForKey:@"search"];
        NSArray<EmberDialogueHit *> *hits=[sheet valueForKey:@"hits"];
        double now=CACurrentMediaTime();
        if (now-since>8 || movie.error || app->_fatal) {
            NSLog(@"FAIL library step %ld at %.3f, %ld tracks, %ld rows, %@, %@",step,movie.time,
                app->_subNames.count,table.numberOfRows,[sheet valueForKey:@"status"],movie.error);
            exit(1);
        }
        switch (step) {
            case 0:
                [app files:@[first,second]];
                break;
            case 1:
                if (!movie.ready || movie.time<.2) return;
                Tap(@"pause");
                [app findInFolder:folder];
                break;
            case 2:
                if (![[sheet valueForKey:@"complete"] boolValue]) return;
                search.stringValue=@"moon";
                [NSNotificationCenter.defaultCenter postNotificationName:NSControlTextDidChangeNotification object:search];
                search.stringValue=@"SuitCase";
                [NSNotificationCenter.defaultCenter postNotificationName:NSControlTextDidChangeNotification object:search];
                break;
            case 3:
                if (!hits.count) return;
                LIBRARY_CHECK(hits.count==4 && table.numberOfRows==4);
                LIBRARY_CHECK([hits[0].video.path isEqual:first.path] && [hits[2].video.path isEqual:second.path]);
                LIBRARY_CHECK(hits[0].ms==3000 && [hits[2].text containsString:@"moon"]);
                NSLog(@"PASS folder MP4 and MKV text search with replacement query and natural order");
                [table selectRowIndexes:[NSIndexSet indexSetWithIndex:2] byExtendingSelection:NO];
                [[sheet valueForKey:@"play"] performClick:nil];
                break;
            case 4:
                if (sheet || app->_window.attachedSheet || !movie.ready || ![app->_file.path isEqual:second.path] || movie.time<2) return;
                LIBRARY_CHECK(movie.time<4 && app->_index==1 && app->_queueSize==2);
                playing=movie;
                Tap(@"pause");
                [app findInFolder:folder];
                break;
            case 5:
                if (![[sheet valueForKey:@"complete"] boolValue]) return;
                search.stringValue=@"È TORNATA";
                [NSNotificationCenter.defaultCenter postNotificationName:NSControlTextDidChangeNotification object:search];
                break;
            case 6:
                if (!hits.count) return;
                LIBRARY_CHECK(hits.count==1 && [hits[0].sidecar.lastPathComponent isEqual:@"Part 10.it.srt"]);
                LIBRARY_CHECK(hits[0].ms==8000);
                [[sheet valueForKey:@"play"] performClick:nil];
                break;
            case 7:
                if (sheet || app->_window.attachedSheet || movie.time<7 || app->_selectedTrack<1) return;
                LIBRARY_CHECK(playing==movie && [app->_subNames[app->_selectedTrack] isEqual:@"Part 10.it.srt"]);
                Tap(@"undoSeek");
                break;
            case 8:
                if (movie.playing || movie.time>4) return;
                LIBRARY_CHECK(movie.time>2);
                NSLog(@"PASS seek across files, select matched sidecar, reuse decoder and undo seek");
                bookmark=Millis(movie.time);
                Tap(@"bookmarkNotes");
                break;
            case 9: {
                if (!table.numberOfRows) return;
                NSTableCellView *row=[table viewAtColumn:0 row:0 makeIfNecessary:YES];
                if (!row.imageView.image) return;
                LIBRARY_CHECK(table.selectedRow==0);
                [(NSTextField *)[sheet valueForKey:@"name"] setStringValue:@"Look [here]"];
                [(NSTextView *)[sheet valueForKey:@"notes"] setString:@"Rainfall\n# <sunset>"];
                LIBRARY_CHECK([NSApp sendAction:@selector(save:) to:sheet from:nil]);
                break;
            }
            case 10: {
                if (sheet || app->_window.attachedSheet) return;
                NSArray<NSDictionary *> *marks=[app history][@"marks"];
                LIBRARY_CHECK(marks.count==1 && llabs([marks[0][@"ms"] longLongValue]-bookmark)<20);
                NSString *markdown=EmberMarkdown(app->_file.path,marks);
                LIBRARY_CHECK([markdown containsString:TimeLabel(bookmark/1000.,YES)]);
                LIBRARY_CHECK([markdown containsString:@"Look \\[here\\]"] && [markdown containsString:@"Rainfall\n\\# \\<sunset\\>"]);
                LIBRARY_CHECK(![markdown containsString:folder.path]);
                Tap(@"find");
                Send(@"query",0,@"rainfall");
                break;
            }
            case 11:
                if (app->_rows.count!=1) return;
                LIBRARY_CHECK([app->_rows[0][2] containsString:@"Rainfall"]);
                Tap(@"escape");
                Tap(@"bookmarkNotes");
                break;
            case 12:
                if (!table.numberOfRows) return;
                LIBRARY_CHECK([[(NSTextField *)[sheet valueForKey:@"name"] stringValue] isEqual:@"Look [here]"]);
                [[sheet valueForKey:@"delete"] performClick:nil];
                LIBRARY_CHECK(table.numberOfRows==0);
                LIBRARY_CHECK([NSApp sendAction:@selector(save:) to:sheet from:nil]);
                break;
            case 13:
                if (sheet || app->_window.attachedSheet) return;
                LIBRARY_CHECK(![[app history][@"marks"] count]);
                Tap(@"play");
                break;
            case 14:
                if (!movie.playing) return;
                Tap(@"bookmarkNotes");
                break;
            case 15:
                if (movie.playing || !sheet) return;
                LIBRARY_CHECK(table.numberOfRows==1);
                [app closeLibrary];
                break;
            case 16:
                if (!movie.playing || app->_window.attachedSheet) return;
                LIBRARY_CHECK(![[app history][@"marks"] count]);
                NSLog(@"PASS editing pauses playback, cancelling restores it without saving");
                Tap(@"private");
                Tap(@"bookmarkNotes");
                break;
            case 17:
                if (!app->_private || now-since<.15) return;
                LIBRARY_CHECK(!sheet);
                [app findInFolder:folder];
                [app closeLibrary];
                NSLog(@"PASS bookmark thumbnail, note search, escaped Markdown, deletion, private exclusion and cancellation");
                [timer invalidate];
                [app->_prefs removePersistentDomainForName:[NSString stringWithFormat:@"dev.ember.test.%d",getpid()]];
                [NSApp terminate:nil];
                return;
        }
        step++; since=now;
    }];
}
#undef LIBRARY_CHECK
