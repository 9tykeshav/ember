// Freeze the displayed frame before showing the save panel. A new movie
// gets a fresh folder choice, even if a previous PNG is still encoding.
- (void)stills:(int64_t)mode plan:(NSString *)plan {
    if (!_movie.ready || _window.attachedSheet) return;
    if (!_stills) _stills=[EmberStills new];
    EmberStills *stills=_stills;
    if (_savingPNGs>=3 || stills.busy) { [self toast:@"Finishing previous captures"]; return; }
    NSURL *source=_file;
    NSInteger angle=_angle;
    CIImage *frame=nil;
    if (mode==0 || mode==1) {
        CVPixelBufferRef picture=[_movie copyPicture];
        if (!picture) { [self toast:@"No frame available"]; return; }
        frame=[EmberStills picture:picture angle:angle];
        CVPixelBufferRelease(picture);
    }
    EmberStillResult done=^(NSURL *file, NSString *error) {
        --self->_savingPNGs;
        if (self->_quitAfterExport) {
            if (!self->_savingPNGs && !self->_clip) Tap(@"quit");
            return;
        }
        if (self->_stills!=stills) return;
        if (error) [self toast:error];
        else [self toast:mode==1?file.lastPathComponent:(mode==2?@"Contact sheet saved":@"Frame saved")];
    };
    if (mode==1 || mode==3) {
        if (mode==1 && stills.folder) {
            ++_savingPNGs;
            [stills save:frame to:stills.folder numbered:YES completion:done];
            return;
        }
        NSOpenPanel *folder=[NSOpenPanel openPanel];
        folder.canChooseDirectories=YES;
        folder.canChooseFiles=NO;
        folder.canCreateDirectories=YES;
        folder.message=@"Ember will save numbered PNGs here until you change videos.";
        folder.prompt=mode==1?@"Save Frame Here":@"Choose Folder";
        [folder beginSheetModalForWindow:_window completionHandler:^(NSModalResponse result) {
            if (result!=NSModalResponseOK || !folder.URL) return;
            stills.folder=folder.URL;
            if (mode==1) {
                ++self->_savingPNGs;
                [stills save:frame to:folder.URL numbered:YES completion:done];
            }
            else if (self->_stills==stills) [self toast:@"Frame folder selected"];
        }];
        return;
    }
    NSSavePanel *panel=[NSSavePanel savePanel];
    NSArray<NSString *> *parts=[plan componentsSeparatedByString:@"\n"];
    panel.allowedContentTypes=@[UTTypePNG];
    panel.nameFieldStringValue=parts.firstObject;
    panel.canCreateDirectories=YES;
    if (mode==2) panel.message=[NSString stringWithFormat:@"Contact sheet with %lu timestamped frames",(unsigned long)parts.count-1];
    [panel beginSheetModalForWindow:_window completionHandler:^(NSModalResponse result) {
        if (result!=NSModalResponseOK || !panel.URL) return;
        ++self->_savingPNGs;
        if (mode==2) {
            if (self->_stills==stills) [self toast:@"Making contact sheet…"];
            [stills sheet:[parts subarrayWithRange:NSMakeRange(1,parts.count-1)] from:source
                    angle:angle to:panel.URL completion:done];
        } else [stills save:frame to:panel.URL numbered:NO completion:done];
    }];
}
