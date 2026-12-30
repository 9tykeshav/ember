#pragma mark - Clipboard and clip export

- (NSPasteboard *)textPasteboard {
#ifdef EMBER_TESTS
    if (_testing) {
        if (!_testBoard) _testBoard=[NSPasteboard pasteboardWithUniqueName];
        return _testBoard;
    }
#endif
    return NSPasteboard.generalPasteboard;
}
- (void)copyText:(NSString *)text transcript:(BOOL)transcript {
    if (!text.length) return;
    NSPasteboard *board=[self textPasteboard];
    [board clearContents];
    BOOL ok=[board setString:text forType:NSPasteboardTypeString];
    [self toast:ok?(transcript?@"Transcript copied":@"Line copied"):@"Couldn’t copy text"];
}

- (void)exportFrom:(NSURL *)source to:(NSURL *)output start:(int64_t)startMS end:(int64_t)endMS {
    if (_clip) { [self toast:@"Already saving a clip"]; return; }
    _clip=[EmberClip new];
    [self toast:@"Saving clip…"];
    [_clip exportSource:source to:output startMS:startMS endMS:endMS completion:^(BOOL cancelled, NSString *error){
        self->_clip=nil;
        if (self->_quitAfterExport) { if (!self->_savingPNGs) Tap(@"quit"); return; }
        if (error) {
            NSAlert *alert=[NSAlert new];
            alert.messageText=@"Couldn’t save clip";
            alert.informativeText=error;
            [alert beginSheetModalForWindow:self->_window completionHandler:nil];
        } else [self toast:cancelled?@"Export cancelled":@"Clip saved"];
    }];
}

- (void)saveClipFrom:(int64_t)startMS to:(int64_t)endMS {
    NSURL *source=_file;
    if (_clip || !source || _window.attachedSheet || endMS<=startMS) return;
    NSString *range=[NSString stringWithFormat:@"%@ – %@", TimeLabel(startMS/1000.,YES),TimeLabel(endMS/1000.,YES)];
#ifdef EMBER_TESTS
    if (_testing && _testClipURL) {
        [self exportFrom:source to:_testClipURL start:startMS end:endMS];
        return;
    }
#endif
    NSSavePanel *panel=[NSSavePanel savePanel];
    panel.allowedContentTypes=@[UTTypeQuickTimeMovie];
    panel.canCreateDirectories=YES;
    panel.nameFieldStringValue=[NSString stringWithFormat:@"%@ · %@.mov",
        _private?@"Clip":source.lastPathComponent.stringByDeletingPathExtension,
        [range stringByReplacingOccurrencesOfString:@":" withString:@"-"]];
    panel.message=[NSString stringWithFormat:@"%@  ·  Original quality\nThe MOV can include hidden tracks and frames outside the visible cut. Avoid using it to hide sensitive content.",range];
    panel.prompt=@"Save Clip";
    [panel beginSheetModalForWindow:_window completionHandler:^(NSModalResponse result){
        if (result==NSModalResponseOK && panel.URL)
            [self exportFrom:source to:panel.URL start:startMS end:endMS];
    }];
}

#pragma mark - Folder queue

// Disk enumeration and Finder-style sorting never run on the player thread.
// An explicit folder open and expansion of a single file use the same rules.
static NSArray<NSURL *> *folderVideos(NSURL *folder, NSError **failure) {
    NSArray *urls=[NSFileManager.defaultManager contentsOfDirectoryAtURL:folder
        includingPropertiesForKeys:@[NSURLIsRegularFileKey] options:NSDirectoryEnumerationSkipsHiddenFiles error:failure];
    NSMutableArray *files=[NSMutableArray array];
    NSSet *types=[NSSet setWithArray:[VideoTypes componentsSeparatedByString:@" "]];
    for (NSURL *url in urls) {
        if (![types containsObject:url.pathExtension.lowercaseString]) continue;
        NSNumber *file=nil;
        // contentsOfDirectory can resolve /var to /private/var (or a symlink).
        // Keep the original parent so the current file and history still match.
        if ([url getResourceValue:&file forKey:NSURLIsRegularFileKey error:nil] && file.boolValue)
            [files addObject:[folder URLByAppendingPathComponent:url.lastPathComponent isDirectory:NO]];
    }
    [files sortUsingComparator:^NSComparisonResult(NSURL *a,NSURL *b){
        return [a.lastPathComponent localizedStandardCompare:b.lastPathComponent];
    }];
    return files;
}
static NSString *queuePaths(NSArray<NSURL *> *files) {
    return [[files valueForKey:@"path"] componentsJoinedByString:@"\0"];
}
- (void)scanFolder:(BOOL)automatic {
    if (!_file || _queueSize!=1 || (automatic && _private)) return;
    NSUInteger request=++_folderRequest;
    NSURL *dir=_file.URLByDeletingLastPathComponent;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{
        NSError *error=nil;
        NSString *paths=queuePaths(folderVideos(dir,&error));
        BOOL large=[paths lengthOfBytesUsingEncoding:NSUTF8StringEncoding]>16777216;
        dispatch_async(dispatch_get_main_queue(),^{
            if (request!=self->_folderRequest || (automatic && self->_private)) return;
            if (error || large) {
                if (!automatic) [self toast:large?@"Too many videos in this folder":@"Couldn’t read this folder"];
                return;
            }
            Send(@"folderResults",automatic,paths);
        });
    });
}

#pragma mark - Bindings

- (void)updateBindings {
    _stage.instantClick=[[_prefs stringForKey:@"doubleClick"] isEqual:@"off"];
    _stage.disablePinch=[[_prefs stringForKey:@"pinch"] isEqual:@"off"];
    _stage.horizontal=[_prefs stringForKey:@"horizontalScroll"] ?: @"seek";
    _stage.vertical=[_prefs stringForKey:@"verticalScroll"] ?: @"volume";
    for (NSString *event in _buttons) {
        NSMenuItem *item=[_commands item:event value:0];
        if (!item) continue;
        NSString *keys=[_commands labelForItem:item];
        NSString *title=keys.length?[NSString stringWithFormat:@"%@ (%@)",item.title,keys]:item.title;
        _buttons[event].toolTip=title;
        _buttons[event].accessibilityLabel=title;
    }
}
- (void)skipIndex:(NSInteger)i seconds:(NSInteger)seconds {
    [_prefs setObject:@(seconds).stringValue forKey:[NSString stringWithFormat:@"skip%ld",i]];
    for (NSInteger sign=-1;sign<=1;sign+=2) {
        NSString *event=sign<0?@"back":@"forward";
        NSMenuItem *item=i==1?[_commands item:event value:0]:[_commands item:@"skip" value:sign*(i+1)];
        item.title=[NSString stringWithFormat:@"%@ %ld %@",sign<0?@"Back":@"Forward",seconds,seconds==1?@"Second":@"Seconds"];
        if (i==1) {
            NSString *symbol=sign<0?@"gobackward":@"goforward";
            NSString *numbered=[symbol stringByAppendingFormat:@".%ld",seconds];
            [_buttons[event] icon:Symbol(numbered,20,NSFontWeightMedium)?numbered:symbol size:20];
        }
    }
    [self updateBindings];
}
