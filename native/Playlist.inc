#pragma mark - Local M3U8 playlists

static BOOL playlistURL(NSURL *url) {
    return url.isFileURL && has(@"m3u8 m3u",url);
}

// Resolve relative entries beside the playlist. Never interpret directives,
// network URIs, nested playlists, directories or devices as movies.
static NSArray<NSURL *> *readPlaylist(NSURL *url, NSUInteger *skipped) {
    if (!playlistURL(url)) return nil;
    NSNumber *regular=nil;
    if (![url getResourceValue:&regular forKey:NSURLIsRegularFileKey error:nil] || !regular.boolValue) return nil;
    NSFileHandle *file=[NSFileHandle fileHandleForReadingFromURL:url error:nil];
    NSData *data=[file readDataUpToLength:16777217 error:nil];
    [file closeFile];
    if (!data.length || data.length>16777216) return nil;
    NSString *list=[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    if (!list.length || [list containsString:@"\0"]) return nil;
    if ([list characterAtIndex:0]==0xfeff) list=[list substringFromIndex:1];
    NSMutableArray *movies=[NSMutableArray array];
    NSString *root=url.path.stringByDeletingLastPathComponent;
    __block NSUInteger missing=0, bytes=0;
    [list enumerateLinesUsingBlock:^(NSString *line,BOOL *stop){
        if (!line.length || [line hasPrefix:@"#"]) return;
        if ([line containsString:@"://"] || [line hasPrefix:@"//"] || [line hasPrefix:@"~"]) { missing++; return; }
        NSString *path=[line hasPrefix:@"/"]?line:[root stringByAppendingPathComponent:line];
        NSURL *item=[NSURL fileURLWithPath:path isDirectory:NO];
        NSNumber *isFile=nil;
        if (!has(VideoTypes,item) || ![item getResourceValue:&isFile forKey:NSURLIsRegularFileKey error:nil] || !isFile.boolValue) {
            missing++; return;
        }
        bytes+=[item.path lengthOfBytesUsingEncoding:NSUTF8StringEncoding]+1;
        if (bytes>16777216 || movies.count>=100000) { *stop=YES; [movies removeAllObjects]; return; }
        [movies addObject:item];
    }];
    if (skipped) *skipped=missing;
    return movies;
}

- (void)loadPlaylist:(NSURL *)url {
    NSUInteger request=++_openRequest;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
        NSUInteger skipped=0;
        NSArray *items=readPlaylist(url,&skipped);
        dispatch_async(dispatch_get_main_queue(),^{
            if (request!=self->_openRequest) return;
            if (!items.count) { [self toast:@"No readable local videos in this playlist"]; return; }
            [self queueFiles:items source:url.path];
            if (skipped) [self toast:[NSString stringWithFormat:@"Skipped %lu unavailable entries",skipped]];
        });
    });
}
- (void)openPlaylist {
    if (_window.attachedSheet) return;
    NSOpenPanel *panel=[NSOpenPanel openPanel];
    panel.allowedContentTypes=@[[UTType typeWithFilenameExtension:@"m3u8"],[UTType typeWithFilenameExtension:@"m3u"]];
    panel.prompt=@"Open Playlist";
    [panel beginSheetModalForWindow:_window completionHandler:^(NSModalResponse result) {
        if (result==NSModalResponseOK) [self loadPlaylist:panel.URL];
    }];
}

// A folder or playlist owns one resume cursor. The individual videos keep
// their normal per-file time. Saving another playlist never edits a video.
- (void)rememberQueue {
    if (_private || !_queueSource.length || !_movie.ready || !_file) return;
    NSMutableArray *records=[[_prefs arrayForKey:@"queueHistory"] mutableCopy] ?: [NSMutableArray array];
    for (NSDictionary *entry in [records copy])
        if ([entry[@"source"] isEqual:_queueSource]) [records removeObject:entry];
    [records insertObject:@{@"source":_queueSource,@"file":_file.path,@"index":@(_index)} atIndex:0];
    if (records.count>50) [records removeLastObject];
    [_prefs setObject:records forKey:@"queueHistory"];
}
- (NSInteger)resumeIndex:(NSArray<NSURL *> *)files source:(NSString *)source {
    if (!source.length || _private) return 0;
    for (NSDictionary *entry in [_prefs arrayForKey:@"queueHistory"]) {
        if (![entry[@"source"] isEqual:source]) continue;
        NSUInteger i=[entry[@"index"] unsignedIntegerValue];
        if (i<files.count && [files[i].path isEqual:entry[@"file"]]) return i;
        for (NSUInteger j=0;j<files.count;j++) if ([files[j].path isEqual:entry[@"file"]]) return j;
    }
    return 0;
}

- (void)savePaths:(NSString *)paths toPlaylist:(NSURL *)destination {
    if (_private || !paths.length || !playlistURL(destination)) return;
    NSUInteger request=_openRequest;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
        NSString *list=[NSString stringWithFormat:@"#EXTM3U\n%@\n",paths];
        BOOL ok=[list lengthOfBytesUsingEncoding:NSUTF8StringEncoding]<=16777216 &&
            [list writeToURL:destination atomically:YES encoding:NSUTF8StringEncoding error:nil];
        dispatch_async(dispatch_get_main_queue(),^{
            if (request!=self->_openRequest || self->_private) return;
            if (ok) { self->_queueSource=destination.path; [self rememberQueue]; }
            [self toast:ok?@"Playlist saved":@"Couldn’t save the playlist"];
        });
    });
}
- (void)writePlaylist:(NSString *)paths {
    if (_private || !paths.length || _window.attachedSheet) return;
#ifdef EMBER_TESTS
    if (_testing && _testPlaylist) { [self savePaths:paths toPlaylist:_testPlaylist]; return; }
#endif
    NSSavePanel *panel=[NSSavePanel savePanel];
    panel.nameFieldStringValue=@"Play Queue.m3u8";
    panel.allowedContentTypes=@[[UTType typeWithFilenameExtension:@"m3u8"]];
    panel.message=@"The playlist includes the full path of each local video.";
    NSUInteger request=_openRequest;
    [panel beginSheetModalForWindow:_window completionHandler:^(NSModalResponse result) {
        if (result!=NSModalResponseOK || self->_private || request!=self->_openRequest || !playlistURL(panel.URL)) return;
        [self savePaths:paths toPlaylist:panel.URL];
    }];
}

static NSString *const QueueDragType=@"dev.emberplayer.queue-row";
- (BOOL)canMoveQueue {
    return [_panel isEqual:@"list"] && !_search.stringValue.length && _queueSize>1 && _rows.count==(NSUInteger)_queueSize;
}
- (id<NSPasteboardWriting>)tableView:(NSTableView *)table pasteboardWriterForRow:(NSInteger)row {
    if (![self canMoveQueue]) return nil;
    NSPasteboardItem *item=[NSPasteboardItem new];
    [item setString:@(row).stringValue forType:QueueDragType];
    return item;
}
- (NSDragOperation)tableView:(NSTableView *)table validateDrop:(id<NSDraggingInfo>)info
                 proposedRow:(NSInteger)row proposedDropOperation:(NSTableViewDropOperation)op {
    if (info.draggingSource!=table || ![self canMoveQueue]) return NSDragOperationNone;
    [table setDropRow:row dropOperation:NSTableViewDropAbove];
    return NSDragOperationMove;
}
- (BOOL)tableView:(NSTableView *)table acceptDrop:(id<NSDraggingInfo>)info row:(NSInteger)row dropOperation:(NSTableViewDropOperation)op {
    if (info.draggingSource!=table || ![self canMoveQueue]) return NO;
    NSString *value=[info.draggingPasteboard stringForType:QueueDragType];
    if (!value) return NO;
    NSInteger from=value.integerValue;
    Send(@"moveQueue",from,@(row>from?row-1:row).stringValue);
    return YES;
}
- (void)selectMoved:(NSInteger)index {
    if (![self canMoveQueue] || index<0 || index>=_queueSize) return;
    [_table selectRowIndexes:[NSIndexSet indexSetWithIndex:index] byExtendingSelection:NO];
    [_table scrollRowToVisible:index];
    [self rememberQueue];
    [self refresh:nil];
}
