// Inside App. File history has priority over the opt-in language defaults
// for this folder. Use language codes and dispositions, never stream order.
- (NSString *)folderKey {
    return _file.URLByDeletingLastPathComponent.path.stringByStandardizingPath;
}
- (NSDictionary *)folderChoices {
    if (!_file || _private) return nil;
    return [_prefs dictionaryForKey:@"folderTracks"][self.folderKey];
}
- (void)rememberLanguages:(BOOL)save {
    if (!_movie.ready || _private) return;
    NSMutableDictionary *map=[[_prefs dictionaryForKey:@"folderTracks"] mutableCopy] ?: [NSMutableDictionary dictionary];
    if (!save) [map removeObjectForKey:self.folderKey];
    else {
        NSMutableDictionary *choice=[NSMutableDictionary dictionary];
        if (_movie.audioIndex>=0 && _movie.audioIndex<(NSInteger)_movie.audioDetails.count) {
            NSDictionary *track=_movie.audioDetails[_movie.audioIndex];
            NSString *code=LanguageCode(track[@"language"]);
            if (code.length) choice[@"audio"]=@{@"language":code,@"role":track[@"role"]};
        }
        if (_selectedTrack<0) choice[@"hide"]=@YES;
        else if (_selectedTrack<(NSInteger)_subNames.count) {
            BOOL external=_selectedTrack>=(NSInteger)_movie.subtitleDetails.count;
            NSDictionary *track=external ? SidecarInfo(_subNames[_selectedTrack],_file.lastPathComponent.stringByDeletingPathExtension)
                                          : _movie.subtitleDetails[_selectedTrack];
            NSString *code=LanguageCode(track[@"language"]);
            if (code.length) choice[@"sub"]=@{@"language":code,@"role":track[@"role"],@"external":@(external)};
        }
        if (!choice.count) { [self toast:@"No language tags for this video"]; return; }
        if (map.count>=150 && !map[self.folderKey]) [map removeObjectForKey:map.allKeys.firstObject];
        map[self.folderKey]=choice;
    }
    [_prefs setObject:map forKey:@"folderTracks"];
    [self toast:save?@"Languages saved for this folder":@"Folder preferences removed"];
}
- (void)moreAudioOptions:(NSMenu *)menu {
    if (!_movie.audioTracks.count) return;
    NSInteger delay=lround(_movie.audioDelay*1000);
    NSMenu *m=[NSMenu new];
    [self menuItem:m title:@"Earlier by 50 ms" event:@"soundShift" value:-50 shortcut:@"^[" checked:NO];
    [self menuItem:m title:@"Later by 50 ms" event:@"soundShift" value:50 shortcut:@"^]" checked:NO];
    [self menuItem:m title:@"Reset Timing" event:@"soundShift" value:0 shortcut:@"" checked:NO];
    NSString *title=delay?[NSString stringWithFormat:@"Audio Timing · %+ld ms",(long)delay]:@"Audio Timing";
    [menu addItemWithTitle:title action:nil keyEquivalent:@""].submenu=m;
    if ([_movie.audioDetails[_movie.audioIndex][@"channels"] integerValue]>2)
        [self menuItem:menu title:@"Multichannel PCM" event:@"surround" value:0 shortcut:@"" checked:_movie.surroundEnabled];
}
- (void)importSidecar:(NSURL *)url body:(NSString *)body mode:(NSInteger)mode {
    if (!body.length) {
        if (mode==1) [self toast:@"Choose a readable subtitle file under 16 MB"];
        return;
    }
    if ([_subNames containsObject:url.lastPathComponent] && mode!=1) return;
    Send(@"sidecarName",0,url.lastPathComponent);
    Send(@"external",mode,body);
}
- (void)subtitle:(NSURL *)url explicit:(BOOL)manual {
    if (!url.isFileURL) return;
    __weak ReelMedia *reader=_movie;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0), ^{
        NSString *body=ReadSidecar(url);
        dispatch_async(dispatch_get_main_queue(), ^{
            if (reader && reader==self->_movie) [self importSidecar:url body:body mode:manual?1:0];
        });
    });
}

// Discover language-qualified files lazily without stalling opening or
// scanning the entire folder tree. Never follow links to unrelated files.
- (void)discoverSubtitles:(NSDictionary *)choice history:(NSDictionary *)entry explicit:(NSURL *)manual {
    NSURL *file=_file;
    NSString *stem=file.lastPathComponent.stringByDeletingPathExtension;
    __weak ReelMedia *reader=_movie;
    BOOL prefer=[_prefs boolForKey:@"preferSidecar"];
    BOOL embedded=_movie.subtitleTracks.count>0;
    NSString *saved=entry[@"sidecar"];
    NSDictionary *wanted=choice[@"sub"];
    NSString *language=wanted[@"language"];
    NSString *system=LanguageCode(NSLocale.preferredLanguages.firstObject);
    NSInteger role=[wanted[@"role"] integerValue];
    BOOL wantExternal=[wanted[@"external"] boolValue];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0), ^{
        NSArray *extensions=[SubTypes componentsSeparatedByString:@" "];
        NSMutableArray *matches=[NSMutableArray array];
        NSInteger best=-1;
        NSURL *winner=nil;
        NSDirectoryEnumerator *items=[NSFileManager.defaultManager enumeratorAtURL:file.URLByDeletingLastPathComponent
            includingPropertiesForKeys:@[] options:NSDirectoryEnumerationSkipsHiddenFiles|NSDirectoryEnumerationSkipsSubdirectoryDescendants
            errorHandler:^BOOL(NSURL *url,NSError *error) { return NO; }];
        NSUInteger visited=0;
        for (NSURL *url in items) {
            if (!reader || ++visited>4096 || matches.count>=12) break;
            NSInteger kind=[extensions indexOfObject:url.pathExtension.lowercaseString];
            if (kind==NSNotFound || [url.path isEqual:manual.path]) continue;
            NSDictionary *info=SidecarInfo(url.lastPathComponent,stem);
            if (!info) continue;
            NSNumber *link=nil;
            if (![url getResourceValue:&link forKey:NSURLIsSymbolicLinkKey error:nil] || link.boolValue) continue;
            [matches addObject:url];
            BOOL same=language.length && [info[@"language"] isEqual:language];
            BOOL exact=[info[@"exact"] boolValue];
            BOOL restore=[saved isEqual:url.lastPathComponent];
            BOOL local=system.length && [info[@"language"] isEqual:system];
            if ((!same && !restore && !exact && !prefer && (embedded || !local)) ||
                (!same && !restore && !exact && !local && [info[@"role"] integerValue])) continue;
            NSInteger rank=restore?5000:(same?3000:(exact?2000:(local?1000:0)));
            rank+=ember_track_score(0,[info[@"role"] integerValue],role,NO)*5-kind;
            if (rank>best || (rank==best && [url.lastPathComponent localizedStandardCompare:winner.lastPathComponent]==NSOrderedAscending)) {
                winner=url; best=rank;
            }
        }
        if (winner) { [matches removeObject:winner]; [matches insertObject:winner atIndex:0]; }
        NSUInteger budget=16*1024*1024;
        for (NSURL *url in matches) {
            if (!reader || !budget) break;
            @autoreleasepool {
                NSString *body=ReadSidecar(url);
                NSUInteger n=[body lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
                if (!n || n>budget) continue;
                budget-=n;
                BOOL selected=[url isEqual:winner] && !manual;
                BOOL preferFile=prefer || [saved isEqual:url.lastPathComponent] ||
                    (!entry[@"track"] && wantExternal && best>=3000);
                NSInteger mode=selected ? (preferFile ? 2 : 0) : 3;
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (reader && reader==self->_movie) [self importSidecar:url body:body mode:mode];
                });
            }
        }
    });
}
