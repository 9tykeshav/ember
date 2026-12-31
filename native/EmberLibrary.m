#import "EmberLibrary.h"
#import "Views.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

// Export plain text literally, including multiline notes and Markdown syntax
// in filenames. No local paths or image references are written to the file.
static NSString *escaped(NSString *text) {
    static NSRegularExpression *punctuation;
    static dispatch_once_t once;
    dispatch_once(&once,^{
        // Markdown's ASCII punctuation includes symbols such as <, > and `.
        NSString *pattern=@"[\\x21-\\x2f\\x3a-\\x40\\x5b-\\x60\\x7b-\\x7e]";
        punctuation=[NSRegularExpression regularExpressionWithPattern:pattern options:0 error:nil];
    });
    return [punctuation stringByReplacingMatchesInString:text options:0 range:NSMakeRange(0,text.length)
                                           withTemplate:@"\\\\$0"];
}
NSString *EmberMarkdown(NSString *video, NSArray<NSDictionary *> *marks) {
    NSMutableString *output=[NSMutableString stringWithFormat:@"# %@\n",escaped(video.lastPathComponent)];
    for (NSDictionary *mark in marks) {
        NSString *time=TimeLabel([mark[@"ms"] doubleValue]/1000.,YES);
        [output appendFormat:@"\n## %@ — %@\n",time,escaped(mark[@"title"])];
        NSString *notes=mark[@"notes"];
        if (notes.length) [output appendFormat:@"\n%@\n",escaped(notes)];
    }
    return output;
}

@interface EmberLibrary () <NSTableViewDataSource,NSTableViewDelegate,NSSearchFieldDelegate>
@end
@implementation EmberLibrary {
    NSPanel *_sheet;
    NSTableView *_table;
    NSTextField *_empty,*_status,*_name;
    NSButton *_play,*_delete,*_export,*_add;
    NSSearchField *_search;
    EmberDialogueIndex *_index;
    NSArray<EmberDialogueHit *> *_hits;
    BOOL _complete;
    NSString *_progress;
    NSURL *_video;
    int64_t _time;
    NSMutableArray<NSDictionary *> *_marks;
    EmberThumb *_thumb;
    NSTextView *_notes;
    NSInteger _editing;
}
- (void)close {
    if (!_sheet) return;
    [_index cancel];
    [_sheet.sheetParent endSheet:_sheet];
    _sheet=nil;
    if (self.finish) self.finish();
}
- (void)cancel:(id)sender { [self close]; }

- (NSButton *)button:(NSString *)title action:(SEL)action frame:(NSRect)frame {
    NSButton *button=[NSButton buttonWithTitle:title target:self action:action];
    button.frame=frame;
    [_sheet.contentView addSubview:button];
    return button;
}
- (void)build:(NSWindow *)window title:(NSString *)title {
    _sheet=[[NSPanel alloc] initWithContentRect:NSMakeRect(0,0,540,450) styleMask:NSWindowStyleMaskTitled
                                        backing:NSBackingStoreBuffered defer:NO];
    _sheet.releasedWhenClosed=NO;
    _sheet.appearance=window.appearance;
    _sheet.title=title;
    NSTextField *heading=[NSTextField labelWithString:title];
    heading.frame=NSMakeRect(22,407,494,24);
    heading.font=[NSFont systemFontOfSize:17 weight:NSFontWeightSemibold];
    heading.lineBreakMode=NSLineBreakByTruncatingTail;
    NSScrollView *scroll=[[NSScrollView alloc] initWithFrame:_marks?NSMakeRect(12,201,516,197):NSMakeRect(12,60,516,292)];
    scroll.hasVerticalScroller=YES;
    scroll.autohidesScrollers=YES;
    scroll.drawsBackground=NO;
    _table=[[NSTableView alloc] initWithFrame:scroll.bounds];
    _table.style=NSTableViewStyleInset;
    _table.rowHeight=50;
    _table.headerView=nil;
    _table.backgroundColor=NSColor.clearColor;
    NSTableColumn *column=[[NSTableColumn alloc] initWithIdentifier:@"line"];
    column.width=494;
    [_table addTableColumn:column];
    _table.columnAutoresizingStyle=NSTableViewLastColumnOnlyAutoresizingStyle;
    _table.dataSource=self; _table.delegate=self; _table.target=self;
    _table.doubleAction=@selector(play:);
    scroll.documentView=_table;
    _empty=[NSTextField labelWithString:@""];
    _empty.textColor=NSColor.secondaryLabelColor;
    _empty.frame=NSMakeRect(24,NSMidY(scroll.frame)-12,492,24);
    _empty.alignment=NSTextAlignmentCenter;
    for (NSView *view in @[heading,scroll,_empty]) [_sheet.contentView addSubview:view];
    NSButton *cancel=[self button:_marks?@"Cancel":@"Close" action:@selector(cancel:) frame:NSMakeRect(350,15,86,30)];
    cancel.keyEquivalent=@"\e";
    if (_marks) {
        _play=[self button:@"Play" action:@selector(play:) frame:NSMakeRect(264,15,80,30)];
        [self button:@"Save" action:@selector(save:) frame:NSMakeRect(440,15,82,30)].keyEquivalent=@"\r";
    } else {
        _play=[self button:@"Play" action:@selector(play:) frame:NSMakeRect(440,15,82,30)];
        _play.keyEquivalent=@"\r";
    }
    _play.enabled=NO;
    [window beginSheet:_sheet completionHandler:nil];
}

#pragma mark - Folder search

- (void)searchFolder:(NSURL *)folder videoTypes:(NSString *)types in:(NSWindow *)window {
    _index=[EmberDialogueIndex new];
    [self build:window title:[@"Find Dialogue   ·   " stringByAppendingString:folder.lastPathComponent]];
    _search=[[NSSearchField alloc] initWithFrame:NSMakeRect(22,363,496,30)];
    _search.placeholderString=@"Search all subtitle tracks";
    _search.delegate=self;
    _search.sendsSearchStringImmediately=YES;
    _status=[NSTextField labelWithString:@"Reading folder…"];
    _status.frame=NSMakeRect(22,20,320,18);
    _status.textColor=NSColor.secondaryLabelColor;
    _status.font=[NSFont systemFontOfSize:12];
    _status.lineBreakMode=NSLineBreakByTruncatingTail;
    [_sheet.contentView addSubview:_status];
    [_sheet.contentView addSubview:_search];
    [_sheet makeFirstResponder:_search];
    __weak EmberLibrary *weak=self;
    [_index scan:folder videoTypes:types progress:^(NSUInteger i,NSUInteger total,NSUInteger lines,BOOL limited,BOOL done){
        EmberLibrary *self=weak;
        if (!self) return;
        self->_complete=done;
        self->_progress=[NSString stringWithFormat:@"%@%lu/%lu videos  ·  %lu lines%@",
            done?@"":@"Scanning  ",i,total,lines,limited?@"  ·  Partial index":@""];
        self->_status.stringValue=self->_progress;
        if (done && !lines) {
            self->_empty.stringValue=total?@"No readable text subtitles in this folder":@"No videos in this folder";
            self->_search.enabled=NO;
        } else [self refresh];
    }];
}
- (void)refresh {
    NSString *query=_search.stringValue;
    __weak EmberLibrary *weak=self;
    [_index find:query completion:^(NSArray<EmberDialogueHit *> *hits){
        EmberLibrary *self=weak;
        if (!self) return;
        NSInteger selected=self->_table.selectedRow;
        self->_hits=hits;
        if (self->_progress) self->_status.stringValue=hits.count==EmberDialogueLimit?
            [NSString stringWithFormat:@"First %d matches   ·   Refine to narrow results",EmberDialogueLimit]:self->_progress;
        [self->_table reloadData];
        self->_empty.hidden=hits.count>0;
        self->_empty.stringValue=!query.length?@"Type a word or phrase to find a scene":
            (self->_complete?@"No matching lines":@"Searching…");
        self->_play.enabled=hits.count>0;
        if (hits.count) [self select:MAX(0,MIN(selected,(NSInteger)hits.count-1))];
    }];
}
- (void)controlTextDidChange:(NSNotification *)n {
    if (n.object!=_search) return;
    _hits=nil;
    [_table reloadData];
    _play.enabled=NO;
    [self refresh];
}
- (BOOL)control:(NSControl *)control textView:(NSTextView *)view doCommandBySelector:(SEL)command {
    if (control!=_search) return NO;
    if (command==@selector(insertNewline:)) { [self play:nil]; return YES; }
    if (command==@selector(cancelOperation:)) { [self close]; return YES; }
    if (command!=@selector(moveUp:) && command!=@selector(moveDown:)) return NO;
    NSInteger row=_table.selectedRow+(command==@selector(moveUp:)?-1:1);
    if (row>=0 && row<(NSInteger)_hits.count) [self select:row];
    return YES;
}

#pragma mark - Notes

- (void)editMarks:(NSArray<NSDictionary *> *)marks video:(NSURL *)video time:(int64_t)ms
            thumb:(EmberThumb *)thumb in:(NSWindow *)window {
    _marks=marks.mutableCopy; _video=video; _time=ms; _thumb=thumb;
    _editing=-1;
    [self build:window title:@"Bookmark Notes"];
    NSString *add=[@"+  " stringByAppendingString:TimeLabel(ms/1000.,NO)];
    _add=[self button:add action:@selector(add:) frame:NSMakeRect(372,402,150,31)];
    _add.toolTip=@"Add a bookmark at the current frame";
    _add.enabled=_marks.count<250;
    _delete=[self button:@"Remove" action:@selector(remove:) frame:NSMakeRect(14,15,90,30)];
    _export=[self button:@"Export Markdown…" action:@selector(export:) frame:NSMakeRect(106,15,156,30)];
    _empty.stringValue=@"Add a bookmark to start taking notes";
    _name=[NSTextField textFieldWithString:@""];
    _name.frame=NSMakeRect(22,162,496,26);
    _name.placeholderString=@"Bookmark name";
    _name.accessibilityLabel=@"Bookmark name";
    [_sheet.contentView addSubview:_name];
    NSScrollView *editor=[[NSScrollView alloc] initWithFrame:NSMakeRect(22,58,496,96)];
    editor.borderType=NSBezelBorder;
    editor.hasVerticalScroller=YES; editor.autohidesScrollers=YES;
    _notes=[[NSTextView alloc] initWithFrame:editor.contentView.bounds];
    _notes.font=[NSFont systemFontOfSize:13];
    _notes.autoresizingMask=NSViewWidthSizable;
    _notes.textContainerInset=NSMakeSize(4,5);
    _notes.richText=NO;
    _notes.allowsUndo=YES;
    _notes.accessibilityLabel=@"Notes";
    editor.documentView=_notes;
    [_sheet.contentView addSubview:editor];
    if (marks.count) [self select:marks.count-1];
    else [self add:nil];
}
- (void)add:(id)sender {
    if (_marks.count>=250) return;
    [self commitEdit];
    [_marks addObject:@{@"ms":@(_time),@"title":@""}];
    _editing=-1;
    [_table reloadData];
    [self select:_marks.count-1];
}
- (void)remove:(id)sender {
    if (_editing<0) return;
    NSInteger old=_editing;
    [_marks removeObjectAtIndex:old];
    _editing=-1;
    [_table reloadData];
    if (_marks.count) [self select:MIN(old,(NSInteger)_marks.count-1)];
    else [self loadEditor];
}
- (void)loadEditor {
    _editing=_table.selectedRow;
    BOOL has=_editing>=0 && _editing<(NSInteger)_marks.count;
    _name.enabled=_notes.editable=_delete.enabled=_play.enabled=_export.enabled=has;
    _empty.hidden=_marks.count>0;
    _add.enabled=_marks.count<250;
    NSDictionary *row=has?_marks[_editing]:nil;
    _name.stringValue=row[@"title"] ?: @"";
    _notes.string=row[@"notes"] ?: @"";
    if (has) [_name selectText:nil];
}
- (void)commitEdit {
    if (_editing<0 || _editing>=(NSInteger)_marks.count) return;
    NSDictionary *old=_marks[_editing];
    NSString *name=[_name.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSString *notes=[_notes.string copy];
    if (!name.length) name=[@"Bookmark · " stringByAppendingString:TimeLabel([old[@"ms"] doubleValue]/1000.,NO)];
    if ([name isEqual:old[@"title"]] && [notes isEqual:old[@"notes"] ?: @""]) return;
    _marks[_editing]=@{@"ms":old[@"ms"],@"title":name,@"notes":notes};
    [_table reloadDataForRowIndexes:[NSIndexSet indexSetWithIndex:_editing] columnIndexes:[NSIndexSet indexSetWithIndex:0]];
}
- (BOOL)validMarks {
    [self commitEdit];
    for (NSUInteger i=0;i<_marks.count;i++) {
        NSDictionary *mark=_marks[i];
        NSString *notes=mark[@"notes"],*title=mark[@"title"];
        if (notes.length<=4096 && title.length<=160 && ![title containsString:@"\0"] && ![notes containsString:@"\0"]) continue;
        [self select:i];
        NSAlert *alert=[NSAlert new];
        alert.messageText=@"Shorten this bookmark";
        alert.informativeText=@"Use up to 160 characters for a name and 4,096 for notes. Remove any null characters.";
        [alert beginSheetModalForWindow:_sheet completionHandler:nil];
        return NO;
    }
    return YES;
}
- (void)save:(id)sender {
    if (![self validMarks]) return;
    self.saveMarks(_marks.copy);
    [self close];
}
- (void)export:(id)sender {
    if (![self validMarks]) return;
    NSSavePanel *save=[NSSavePanel savePanel];
    save.allowedContentTypes=@[[UTType typeWithFilenameExtension:@"md"]];
    save.nameFieldStringValue=[_video.lastPathComponent.stringByDeletingPathExtension stringByAppendingString:@" — Bookmarks.md"];
    NSString *text=EmberMarkdown(_video.lastPathComponent,_marks);
    [save beginSheetModalForWindow:_sheet completionHandler:^(NSModalResponse result) {
        if (result!=NSModalResponseOK || !save.URL) return;
        NSError *error=nil;
        if (![text writeToURL:save.URL atomically:YES encoding:NSUTF8StringEncoding error:&error])
            [[NSAlert alertWithError:error] beginSheetModalForWindow:self->_sheet completionHandler:nil];
    }];
}

#pragma mark - Table

- (void)select:(NSInteger)row {
    [_table selectRowIndexes:[NSIndexSet indexSetWithIndex:row] byExtendingSelection:NO];
    if (_marks && _editing!=row) [self loadEditor];
    [_table scrollRowToVisible:row];
}
- (void)tableViewSelectionDidChange:(NSNotification *)note {
    if (!_marks) return;
    [self commitEdit];
    [self loadEditor];
}
- (NSInteger)numberOfRowsInTableView:(NSTableView *)table { return _marks?_marks.count:_hits.count; }
- (NSView *)tableView:(NSTableView *)table viewForTableColumn:(NSTableColumn *)column row:(NSInteger)row {
    NSTableCellView *cell=[table makeViewWithIdentifier:@"line" owner:self];
    if (!cell) {
        cell=[[NSTableCellView alloc] initWithFrame:NSMakeRect(0,0,column.width,50)];
        cell.identifier=@"line";
        NSImageView *thumbnail=[[NSImageView alloc] initWithFrame:NSMakeRect(6,3,78,44)];
        thumbnail.imageScaling=NSImageScaleProportionallyUpOrDown;
        thumbnail.wantsLayer=YES;
        thumbnail.layer.cornerRadius=5;
        thumbnail.layer.masksToBounds=YES;
        [cell addSubview:thumbnail]; cell.imageView=thumbnail;
        CGFloat left=_marks?95:9;
        NSTextField *title=[NSTextField labelWithString:@""];
        title.font=[NSFont systemFontOfSize:13 weight:NSFontWeightMedium];
        title.frame=NSMakeRect(left,26,column.width-left-9,18);
        title.autoresizingMask=NSViewWidthSizable;
        title.lineBreakMode=NSLineBreakByTruncatingTail;
        [cell addSubview:title]; cell.textField=title;
        NSTextField *detail=[NSTextField labelWithString:@""];
        detail.frame=NSMakeRect(left,6,column.width-left-9,17);
        detail.autoresizingMask=NSViewWidthSizable;
        detail.textColor=NSColor.secondaryLabelColor;
        detail.font=[NSFont systemFontOfSize:12];
        detail.lineBreakMode=NSLineBreakByTruncatingTail;
        detail.tag=77;
        [cell addSubview:detail];
    }
    NSTextField *detail=[cell viewWithTag:77];
    if (_marks) {
        NSDictionary *mark=_marks[row];
        int64_t ms=[mark[@"ms"] longLongValue];
        NSString *notes=[mark[@"notes"] stringByReplacingOccurrencesOfString:@"\n" withString:@" "];
        cell.textField.stringValue=[mark[@"title"] length]?mark[@"title"]:@"New bookmark";
        detail.stringValue=[NSString stringWithFormat:@"%@   %@",TimeLabel(ms/1000.,YES),notes ?: @""];
        cell.imageView.image=nil;
        cell.imageView.tag=ms;
        __weak NSImageView *view=cell.imageView;
        [_thumb enqueue:ms/1000. visible:^BOOL{ return view && view.tag==ms && view.window!=nil; }
             completion:^(NSImage *image){ if (view.tag==ms) view.image=image; }];
    } else {
        EmberDialogueHit *hit=_hits[row];
        cell.textField.stringValue=hit.text;
        detail.stringValue=[NSString stringWithFormat:@"%@   %@   ·   %@",TimeLabel(hit.ms/1000.,YES),
            hit.video.lastPathComponent,hit.sidecar.lastPathComponent ?: [NSString stringWithFormat:@"Track %ld",hit.track+1]];
    }
    return cell;
}
- (void)play:(id)sender {
    NSInteger row=_table.selectedRow;
    if (row<0) return;
    if (_marks) {
        if (![self validMarks]) return;
        self.saveMarks(_marks.copy);
        self.open(_video,[_marks[row][@"ms"] longLongValue],-2,nil);
    } else if (row<(NSInteger)_hits.count) {
        EmberDialogueHit *hit=_hits[row];
        self.open(hit.video,hit.ms,hit.track,hit.sidecar);
    } else return;
    [self close];
}
@end
