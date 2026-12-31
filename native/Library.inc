#pragma mark - Folder dialogue and bookmark notes

static NSString *LibraryMarkText(NSDictionary *row) {
    NSString *title=row[@"title"] ?: @"Bookmark";
    NSString *notes=row[@"notes"];
    return notes.length ? [title stringByAppendingFormat:@" · %@",notes] : title;
}
- (void)closeLibrary {
    [_library close];
    _library=nil;
}
- (void)librarySidecar:(NSString *)name {
    if (!_movie.ready || ![name.lastPathComponent isEqual:name] ||
        !SidecarInfo(name,_file.lastPathComponent.stringByDeletingPathExtension)) return;
    NSURL *url=[_file.URLByDeletingLastPathComponent URLByAppendingPathComponent:name isDirectory:NO];
    if (!has(SubTypes,url)) return;
    NSUInteger existing=[_subNames indexOfObject:name];
    if (existing!=NSNotFound) { Send(@"track",existing,nil); return; }
    __weak ReelMedia *reader=_movie;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
        NSNumber *link=nil;
        if (![url getResourceValue:&link forKey:NSURLIsSymbolicLinkKey error:nil] || link.boolValue) return;
        NSString *body=ReadSidecar(url);
        dispatch_async(dispatch_get_main_queue(),^{
            if (!reader || reader!=self->_movie) return;
            NSUInteger loaded=[self->_subNames indexOfObject:name];
            if (loaded!=NSNotFound) Send(@"track",loaded,nil);
            else [self importSidecar:url body:body mode:1];
        });
    });
}

- (void)refreshLibraryMarks:(NSArray<NSDictionary *> *)marks {
    if (!_movie.ready || _private) return;
    NSMutableArray *fields=[NSMutableArray array];
    for (NSDictionary *chapter in _movie.chapters) {
        [fields addObject:@(Millis([chapter[@"time"] doubleValue])).stringValue];
        [fields addObject:chapter[@"title"]];
    }
    for (NSDictionary *mark in marks) {
        [fields addObject:[mark[@"ms"] stringValue]];
        [fields addObject:LibraryMarkText(mark)];
    }
    Send(@"libraryMarks",0,[fields componentsJoinedByString:@"\0"]);
}
- (void)saveLibraryMarks:(NSArray<NSDictionary *> *)marks {
    if (_private || !_movie.ready || marks.count>250) return;
    NSMutableDictionary *all=[[_prefs dictionaryForKey:@"history"] mutableCopy] ?: [NSMutableDictionary dictionary];
    NSMutableDictionary *entry=[[self history] mutableCopy];
    if (all.count>=150 && !all[_file.path]) [all removeObjectForKey:all.allKeys.firstObject];
    entry[@"marks"]=marks;
    all[_file.path]=entry;
    [_prefs setObject:all forKey:@"history"];
    [self refreshLibraryMarks:marks];
}
- (EmberLibrary *)beginLibraryHoldingFrame:(BOOL)hold {
    __weak App *weak=self;
    _library=[EmberLibrary new];
    // Hold the marked frame during editing. Otherwise auto-advance can
    // dismiss a half-written note when the queue reaches the next movie.
    __weak ReelMedia *resume=hold && _movie.playing ? _movie : nil;
    if (resume) Tap(@"pause");
    __block BOOL jumping=NO;
    _library.open=^(NSURL *video,int64_t ms,NSInteger track,NSURL *sidecar){
        App *app=weak; if (!app) return; ++app->_openRequest;
        jumping=YES;
        NSString *payload=[@[@(track).stringValue,video.path,sidecar.lastPathComponent ?: @""] componentsJoinedByString:@"\0"];
        Send(@"libraryOpen",ms,payload);
    };
    _library.saveMarks=^(NSArray *marks){ [weak saveLibraryMarks:marks]; };
    _library.finish=^{
        App *app=weak;
        if (!app) return;
        app->_library=nil;
        if (resume && !jumping) dispatch_async(dispatch_get_main_queue(),^{
            if (resume && resume==app->_movie && !app->_library) Tap(@"play");
        });
    };
    return _library;
}
- (void)bookmarkNotes {
    if (!_movie.ready || _private || _window.attachedSheet) return;
    [[self beginLibraryHoldingFrame:YES] editMarks:[self history][@"marks"] ?: @[] video:_file
                             time:Millis(_movie.time) thumb:_line.thumb in:_window];
}
- (void)findInFolder:(NSURL *)folder {
    if (!folder.isFileURL || _window.attachedSheet) return;
    [[self beginLibraryHoldingFrame:NO] searchFolder:folder videoTypes:VideoTypes in:_window];
}
- (void)folderFind {
    if (_window.attachedSheet) return;
    NSOpenPanel *panel=[NSOpenPanel openPanel];
    panel.canChooseFiles=NO;
    panel.canChooseDirectories=YES;
    panel.prompt=@"Find Dialogue";
    panel.message=@"Search embedded text subtitles and matching subtitle files in this folder.";
    if (!_private && _file) panel.directoryURL=_file.URLByDeletingLastPathComponent;
    [panel beginSheetModalForWindow:_window completionHandler:^(NSModalResponse result) {
        if (result!=NSModalResponseOK || !panel.URL) return;
        dispatch_async(dispatch_get_main_queue(),^{ [self findInFolder:panel.URL]; });
    }];
}
