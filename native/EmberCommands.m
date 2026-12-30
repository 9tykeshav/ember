#import "EmberCommands.h"
#import "Bridge.h"
#import "ember.h"

static const NSEventModifierFlags modifiers=NSEventModifierFlagShift|NSEventModifierFlagControl|
    NSEventModifierFlagOption|NSEventModifierFlagCommand;

static NSString *actionID(NSMenuItem *item) {
    return [NSString stringWithFormat:@"%@/%ld",item.representedObject,item.tag];
}
static id<NSCopying> chord(NSString *key,NSEventModifierFlags flags) {
    // Device-independent modifier bits are above a UTF-16 key. The usual
    // single-unit shortcuts fit in a tagged NSNumber with no formatted ID.
    NSString *lower=key.lowercaseString;
    if (lower.length==1) return @((flags&modifiers)|[lower characterAtIndex:0]);
    if (!lower.length) return @"";
    return [NSString stringWithFormat:@"%lu/%@",(unsigned long)(flags&modifiers),lower];
}
static NSString *eventKey(NSEvent *event) {
    switch (event.keyCode) {
        case 123:return @"\uF702";
        case 124:return @"\uF703";
        case 125:return @"\uF701";
        case 126:return @"\uF700";
    }
    return [event charactersByApplyingModifiers:0] ?: event.charactersIgnoringModifiers;
}
static BOOL available(NSMenuItem *item) {
    id target=item.target;
    return target && (![target respondsToSelector:@selector(validateMenuItem:)] || [target validateMenuItem:item]);
}
static void invoke(NSMenuItem *item) {
    if (item && available(item)) [NSApp sendAction:item.action to:item.target from:item];
}

@interface EmberCommands () <NSTableViewDataSource,NSTableViewDelegate,NSSearchFieldDelegate>
@end

@implementation EmberCommands {
    NSUserDefaults *_prefs;
    NSMutableDictionary<NSString *,NSMenuItem *> *_byID;
    NSMutableDictionary<id<NSCopying>,NSMenuItem *> *_keys;
    NSMutableDictionary *_factory,*_custom;
    NSMutableSet *_reserved;
    NSMutableArray<NSMenuItem *> *_items;
    NSArray<NSMenuItem *> *_matches,*_eligible;
    NSMutableData *_ranking,*_labels;
    NSArray<NSString *> *_titles;
    NSPanel *_sheet;
    NSSegmentedControl *_pages;
    NSButton *_reset;
    NSSearchField *_search;
    NSScrollView *_scroll;
    NSTableView *_table;
    NSView *_gestures;
    NSTextField *_hint,*_empty;
    NSMenuItem *_recording,*_pendingCommand;
}

- (void)collect:(NSMenu *)menu {
    for (NSMenuItem *item in menu.itemArray) {
        if (item.submenu) { [self collect:item.submenu]; continue; }
        if (![item.representedObject isKindOfClass:NSString.class] || !item.target) {
            if (item.keyEquivalent.length) [_reserved addObject:chord(item.keyEquivalent,item.keyEquivalentModifierMask)];
            continue;
        }
        NSString *key=actionID(item);
        _factory[key]=@[item.keyEquivalent,@(item.keyEquivalentModifierMask)];
        _byID[key]=item;
        [_items addObject:item];
    }
}
- (instancetype)initWithMenu:(NSMenu *)menu defaults:(NSUserDefaults *)defaults {
    if (!(self=[super init])) return nil;
    _prefs=defaults;
    _byID=[NSMutableDictionary dictionary]; _factory=[NSMutableDictionary dictionary];
    _items=[NSMutableArray array]; _keys=[NSMutableDictionary dictionary]; _reserved=[NSMutableSet set];
    _custom=[[_prefs dictionaryForKey:@"bindings"] mutableCopy] ?: [NSMutableDictionary dictionary];
    [self collect:menu];
    [self applyBindings];
    return self;
}
- (void)applyBindings {
    [_keys removeAllObjects];
    for (NSMenuItem *item in _items) {
        NSString *key=actionID(item);
        NSArray *pair=_custom[key] ?: _factory[key];
        if (![pair isKindOfClass:NSArray.class] || pair.count!=2 || ![pair[0] isKindOfClass:NSString.class] ||
            ![pair[1] isKindOfClass:NSNumber.class]) pair=_factory[key];
        item.keyEquivalent=pair[0];
        item.keyEquivalentModifierMask=[pair[1] unsignedIntegerValue]&modifiers;
        if (item.keyEquivalent.length) _keys[chord(item.keyEquivalent,item.keyEquivalentModifierMask)]=item;
    }
    if (self.didChange) self.didChange();
}
- (NSMenuItem *)item:(NSString *)event value:(NSInteger)value {
    return _byID[[NSString stringWithFormat:@"%@/%ld",event,value]];
}
- (NSMenuItem *)itemForEvent:(NSEvent *)event {
    return _keys[chord(eventKey(event),event.modifierFlags)];
}
- (void)copyShortcutTo:(NSMenuItem *)item {
    NSMenuItem *source=_byID[actionID(item)];
    if (!source) return;
    item.keyEquivalent=source.keyEquivalent;
    item.keyEquivalentModifierMask=source.keyEquivalentModifierMask;
}
- (NSString *)labelForItem:(NSMenuItem *)item {
    if (!item.keyEquivalent.length) return @"";
    NSDictionary *special=@{@"\uF702":@"←",@"\uF703":@"→",@"\uF700":@"↑",@"\uF701":@"↓",@" ":@"Space"};
    NSEventModifierFlags f=item.keyEquivalentModifierMask;
    return [NSString stringWithFormat:@"%@%@%@%@%@",f&NSEventModifierFlagControl?@"⌃":@"",f&NSEventModifierFlagOption?@"⌥":@"",
        f&NSEventModifierFlagShift?@"⇧":@"",f&NSEventModifierFlagCommand?@"⌘":@"",special[item.keyEquivalent] ?: item.keyEquivalent.uppercaseString];
}
- (void)runClick:(BOOL)twice {
    NSString *key=[_prefs stringForKey:twice?@"doubleClick":@"click"] ?: (twice?@"full/0":@"toggle/0");
    invoke(_byID[key]);
}

#pragma mark - Search and activation

- (void)prepare {
    // Validate before attaching our own sheet. Export and frame commands
    // require a free sheet slot. invoke() checks the current state again.
    NSMutableArray *enabled=[NSMutableArray arrayWithCapacity:_items.count];
    for (NSMenuItem *item in _items) {
        if (![item.representedObject isEqual:@"palette"] && available(item)) [enabled addObject:item];
    }
    _eligible=enabled;
    _ranking=[NSMutableData dataWithLength:_items.count*(sizeof(int64_t)+sizeof(uint64_t))];
}
- (NSArray<NSMenuItem *> *)search:(NSString *)query all:(BOOL)all {
    if (!_ranking) [self prepare];
    NSArray<NSMenuItem *> *source=all?_items:_eligible;
    if (!query.length || !source.count) return source;
    if (query.length>256) return @[];
    // Settings can change jump titles between queries. Rebuild the
    // packed names only when a title or the active page changes.
    size_t n=source.count, i=0;
    if (_titles.count==n) {
        for (NSMenuItem *item in source) {
            if (![item.title isEqualToString:_titles[i]]) break;
            i++;
        }
    }
    if (i!=n) {
        _titles=[source valueForKey:@"title"];
        _labels=[NSMutableData dataWithCapacity:24*n];
        for (NSString *label in _titles) {
            const char *title=label.UTF8String;
            [_labels appendBytes:title length:strlen(title)+1];
        }
    }
    const char *text=query.UTF8String;
    int64_t *scores=_ranking.mutableBytes;
    uint64_t *rows=(uint64_t *)(scores+n);
    size_t count=ember_command_order(_labels.bytes,_labels.length,(const uint8_t *)text,
                                     [query lengthOfBytesUsingEncoding:NSUTF8StringEncoding],scores,n,rows,n);
    NSMutableArray *results=[NSMutableArray arrayWithCapacity:count];
    for (i=0;i<count;i++) [results addObject:source[rows[i]]];
    return results;
}
- (void)refresh {
    BOOL edit=_pages.selectedSegment==1;
    _matches=[self search:_search.stringValue all:edit];
    [_table reloadData];
    if (_matches.count) {
        [_table selectRowIndexes:[NSIndexSet indexSetWithIndex:0] byExtendingSelection:NO];
        [_table scrollRowToVisible:0];
    }
    _empty.hidden=_matches.count>0;
    _hint.stringValue=edit?@"Select a command to record a shortcut.":@"↑ ↓  Choose      ↩  Run      esc  Close";
}
- (void)controlTextDidChange:(NSNotification *)n {
    if (n.object==_search) { _recording=nil; [self refresh]; }
}
- (NSInteger)numberOfRowsInTableView:(NSTableView *)table { return _matches.count; }
- (NSView *)tableView:(NSTableView *)table viewForTableColumn:(NSTableColumn *)column row:(NSInteger)row {
    NSTableCellView *cell=[table makeViewWithIdentifier:@"command" owner:self];
    if (!cell) {
        cell=[[NSTableCellView alloc] initWithFrame:NSMakeRect(0,0,column.width,34)];
        cell.identifier=@"command";
        NSTextField *title=[NSTextField labelWithString:@""];
        title.frame=NSMakeRect(9,8,column.width-132,18);
        title.lineBreakMode=NSLineBreakByTruncatingTail;
        title.autoresizingMask=NSViewWidthSizable;
        [cell addSubview:title]; cell.textField=title;
        NSTextField *shortcut=[NSTextField labelWithString:@""];
        shortcut.frame=NSMakeRect(column.width-119,8,108,18);
        shortcut.alignment=NSTextAlignmentRight;
        shortcut.textColor=NSColor.secondaryLabelColor;
        shortcut.autoresizingMask=NSViewMinXMargin;
        [cell addSubview:shortcut];
    }
    NSMenuItem *item=_matches[row];
    cell.textField.stringValue=item.title;
    NSTextField *key=cell.subviews[1];
    key.stringValue=item==_recording?@"Press keys…":[self labelForItem:item];
    return cell;
}
- (void)activate:(id)sender {
    NSInteger row=_table.selectedRow;
    if (row<0 || row>=(NSInteger)_matches.count) return;
    NSMenuItem *item=_matches[row];
    if (_pages.selectedSegment==1) {
        _recording=item;
        [_sheet makeFirstResponder:_table];
        [_table reloadData];
        _hint.stringValue=@"Press a shortcut · Delete to unbind · Esc to cancel";
    } else {
        _pendingCommand=item;
        [self close:nil];
    }
}
- (void)record:(NSEvent *)event {
    NSString *key=eventKey(event).lowercaseString;
    NSEventModifierFlags flags=event.modifierFlags&modifiers;
    if (event.keyCode==51 || event.keyCode==117) { key=@""; flags=0; }
    else if (key.length!=1 || [key characterAtIndex:0]<32 || [key characterAtIndex:0]==127 ||
             [_reserved containsObject:chord(key,flags)]) {
        _hint.stringValue=@"Reserved shortcut. Try another, or press Esc."; return;
    }
    NSMenuItem *inUse=_keys[chord(key,flags)];
    if (inUse && inUse!=_recording) {
        _hint.stringValue=[NSString stringWithFormat:@"Already used by %@. Try another.",inUse.title];
        return;
    }
    _custom[actionID(_recording)]=@[key,@(flags)];
    [_prefs setObject:_custom forKey:@"bindings"];
    _recording=nil;
    [self applyBindings];
    [_table reloadData];
    _hint.stringValue=key.length?@"Shortcut saved":@"Shortcut removed";
    [_sheet makeFirstResponder:_search];
}
- (BOOL)handleSheetKey:(NSEvent *)event {
    if (!_sheet || event.window!=_sheet || event.type!=NSEventTypeKeyDown) return NO;
    if (event.keyCode==53) {
        if (_recording) { _recording=nil; [self refresh]; [_sheet makeFirstResponder:_search]; }
        else [self close:nil];
        return YES;
    }
    if (_recording) { if (!event.isARepeat) [self record:event]; return YES; }
    if (_pages.selectedSegment==2) return NO;
    if (event.keyCode==125 || event.keyCode==126) {
        NSInteger row=MAX(0,MIN((NSInteger)_matches.count-1,_table.selectedRow+(event.keyCode==125?1:-1)));
        if (_matches.count) {
            [_table selectRowIndexes:[NSIndexSet indexSetWithIndex:row] byExtendingSelection:NO];
            [_table scrollRowToVisible:row];
        }
        return YES;
    }
    if (event.keyCode==36 || event.keyCode==76) { [self activate:nil]; return YES; }
    return NO;
}

#pragma mark - Gestures and skip distances

- (void)choose:(NSPopUpButton *)button {
    [_prefs setObject:button.selectedItem.representedObject forKey:button.identifier];
    if (self.didChange) self.didChange();
}
- (void)makeGestures {
    [_gestures removeFromSuperview];
    _gestures=[[NSView alloc] initWithFrame:NSMakeRect(22,44,436,306)];
    [_sheet.contentView addSubview:_gestures];
    NSArray *names=@[@"Click",@"Double-click",@"Horizontal scroll",@"Vertical scroll",@"Pinch"];
    NSArray *keys=@[@"click",@"doubleClick",@"horizontalScroll",@"verticalScroll",@"pinch"];
    NSArray *defaults=@[@"toggle/0",@"full/0",@"seek",@"volume",@"zoom"];
    for (NSUInteger i=0;i<names.count;i++) {
        CGFloat y=272-i*35;
        NSTextField *label=[NSTextField labelWithString:names[i]];
        label.frame=NSMakeRect(4,y+3,147,20);
        [_gestures addSubview:label];
        NSPopUpButton *popup=[[NSPopUpButton alloc] initWithFrame:NSMakeRect(158,y,278,26) pullsDown:NO];
        popup.identifier=keys[i]; popup.target=self; popup.action=@selector(choose:);
        popup.accessibilityLabel=names[i];
        [popup addItemWithTitle:@"Off"]; popup.lastItem.representedObject=@"off";
        if (i<2) {
            for (NSMenuItem *item in _items) {
                NSMenuItem *choice=[[NSMenuItem alloc] initWithTitle:item.title action:nil keyEquivalent:@""];
                choice.representedObject=actionID(item);
                [popup.menu addItem:choice];
            }
        } else if (i<4) {
            [popup addItemWithTitle:@"Seek"]; popup.lastItem.representedObject=@"seek";
            [popup addItemWithTitle:@"Volume"]; popup.lastItem.representedObject=@"volume";
        } else {
            [popup addItemWithTitle:@"Zoom"]; popup.lastItem.representedObject=@"zoom";
        }
        NSString *selected=[_prefs stringForKey:keys[i]] ?: defaults[i];
        [popup selectItemAtIndex:[popup indexOfItemWithRepresentedObject:selected]];
        [_gestures addSubview:popup];
    }
    NSBox *separator=[[NSBox alloc] initWithFrame:NSMakeRect(4,112,428,1)];
    separator.boxType=NSBoxSeparator;
    [_gestures addSubview:separator];
    NSTextField *header=[NSTextField labelWithString:@"Jump intervals in seconds"];
    header.font=[NSFont systemFontOfSize:13 weight:NSFontWeightSemibold];
    header.frame=NSMakeRect(4,78,320,22);
    [_gestures addSubview:header];
    for (NSInteger i=0;i<3;i++) {
        NSString *name=@[@"Short",@"Standard",@"Long"][i];
        NSTextField *label=[NSTextField labelWithString:name];
        label.frame=NSMakeRect(4+147*i,52,135,20);
        label.textColor=NSColor.secondaryLabelColor;
        [_gestures addSubview:label];
        NSString *value=[_prefs stringForKey:[NSString stringWithFormat:@"skip%ld",i]] ?: @[@"5",@"10",@"60"][i];
        NSTextField *input=[NSTextField textFieldWithString:value];
        input.frame=NSMakeRect(4+147*i,22,130,24); input.tag=i;
        input.accessibilityLabel=[name stringByAppendingString:@" jump, seconds"];
        input.target=self; input.action=@selector(setSeconds:);
        [input.cell setSendsActionOnEndEditing:YES];
        [_gestures addSubview:input];
    }
}
- (void)setSeconds:(NSTextField *)input {
    NSInteger v=input.integerValue;
    if (v<1 || v>3600 || ![[NSString stringWithFormat:@"%ld",v] isEqual:input.stringValue]) {
        input.stringValue=[_prefs stringForKey:[NSString stringWithFormat:@"skip%ld",input.tag]] ?: @[@"5",@"10",@"60"][input.tag];
        _hint.stringValue=@"Enter a whole number from 1 to 3600.";
        NSBeep(); return;
    }
    Send(@"skipSetting",input.tag,input.stringValue);
    _hint.stringValue=@"Jump interval saved";
}
- (void)reset:(id)sender {
    [_sheet makeFirstResponder:nil];
    _recording=nil;
    if (_pages.selectedSegment==1) {
        [_custom removeAllObjects]; [_prefs removeObjectForKey:@"bindings"];
        [self applyBindings];
        [self refresh];
    } else {
        for (NSString *key in @[@"click",@"doubleClick",@"verticalScroll",@"horizontalScroll",@"pinch"])
            [_prefs removeObjectForKey:key];
        for (NSInteger i=0;i<3;i++) {
            [_prefs removeObjectForKey:[NSString stringWithFormat:@"skip%ld",i]];
            Send(@"skipSetting",i,@[@"5",@"10",@"60"][i]);
        }
        if (self.didChange) self.didChange();
        [self makeGestures];
    }
    _hint.stringValue=@"Defaults restored";
}
- (void)changePage:(id)sender {
    [_sheet makeFirstResponder:nil]; _recording=nil;
    BOOL gestures=_pages.selectedSegment==2;
    _search.hidden=_scroll.hidden=gestures;
    _reset.hidden=_pages.selectedSegment==0;
    if (gestures) {
        _empty.hidden=YES;
        [self makeGestures];
        _hint.stringValue=@"Changes save automatically";
    } else {
        _gestures.hidden=YES;
        _search.placeholderString=_pages.selectedSegment==1?@"Find a shortcut":@"Search commands";
        [self refresh];
        [_sheet makeFirstResponder:_search];
    }
}
- (void)close:(id)sender {
    [_sheet makeFirstResponder:nil];
    [_sheet.sheetParent endSheet:_sheet];
    _recording=nil; _sheet=nil; _matches=nil; _eligible=nil; _ranking=nil; _titles=nil; _labels=nil;
    _table=nil; _search=nil; _scroll=nil; _gestures=nil;
}
- (void)showIn:(NSWindow *)window page:(NSInteger)page {
    if (window.attachedSheet || _sheet) return;
    [self prepare];
    _sheet=[[NSPanel alloc] initWithContentRect:NSMakeRect(0,0,480,410) styleMask:NSWindowStyleMaskTitled
                                       backing:NSBackingStoreBuffered defer:NO];
    _sheet.appearance=window.appearance;
    _sheet.releasedWhenClosed=NO;
    _sheet.title=@"Ember";
    _pages=[NSSegmentedControl segmentedControlWithLabels:@[@"Commands",@"Shortcuts",@"Gestures & Jumps"]
        trackingMode:NSSegmentSwitchTrackingSelectOne target:self action:@selector(changePage:)];
    _pages.frame=NSMakeRect(18,366,362,26);
    _pages.selectedSegment=page;
    NSButton *done=[NSButton buttonWithTitle:@"Done" target:self action:@selector(close:)];
    done.frame=NSMakeRect(390,364,76,30);
    _search=[[NSSearchField alloc] initWithFrame:NSMakeRect(20,319,440,30)];
    _search.delegate=self; _search.sendsSearchStringImmediately=YES;
    _scroll=[[NSScrollView alloc] initWithFrame:NSMakeRect(12,45,456,264)];
    _scroll.hasVerticalScroller=YES; _scroll.autohidesScrollers=YES; _scroll.drawsBackground=NO;
    _table=[[NSTableView alloc] initWithFrame:_scroll.bounds];
    _table.style=NSTableViewStyleInset; _table.rowHeight=34;
    _table.headerView=nil; _table.backgroundColor=NSColor.clearColor;
    NSTableColumn *column=[[NSTableColumn alloc] initWithIdentifier:@"title"];
    column.width=432;
    [_table addTableColumn:column]; _table.columnAutoresizingStyle=NSTableViewLastColumnOnlyAutoresizingStyle;
    _table.delegate=self; _table.dataSource=self; _table.target=self; _table.action=@selector(activate:);
    _scroll.documentView=_table;
    _empty=[NSTextField labelWithString:@"No matching commands"];
    _empty.frame=NSMakeRect(30,172,420,22); _empty.alignment=NSTextAlignmentCenter;
    _empty.textColor=NSColor.secondaryLabelColor;
    _hint=[NSTextField labelWithString:@""];
    _hint.font=[NSFont systemFontOfSize:12]; _hint.textColor=NSColor.secondaryLabelColor;
    _hint.frame=NSMakeRect(24,16,330,20); _hint.lineBreakMode=NSLineBreakByTruncatingTail;
    _reset=[NSButton buttonWithTitle:@"Reset Defaults" target:self action:@selector(reset:)];
    _reset.frame=NSMakeRect(342,12,126,28);
    for (NSView *v in @[_pages,done,_search,_scroll,_hint,_empty,_reset]) [_sheet.contentView addSubview:v];
    // File and export commands can present sheets of their own. Hand off
    // only after AppKit has finished dismissing this one.
    [window beginSheet:_sheet completionHandler:^(NSModalResponse result) {
        NSMenuItem *item=self->_pendingCommand;
        self->_pendingCommand=nil;
        if (item) dispatch_async(dispatch_get_main_queue(),^{ invoke(item); });
    }];
    [self changePage:nil];
}
@end
