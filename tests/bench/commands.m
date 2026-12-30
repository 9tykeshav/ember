// Measure a warm search in the app's real command registry. The fixture
// mirrors the fixed Blood menu entries. Opening and drawing the sheet are
// excluded, as are dynamic submenus and system editing commands.
#import "EmberCommands.h"
#import <mach/mach_time.h>
#import <assert.h>

@interface EmberCommands (Bench)
- (NSArray<NSMenuItem *> *)search:(NSString *)query all:(BOOL)all;
- (void)prepare;
@end

@interface Target : NSObject<NSMenuItemValidation>
@end
@implementation Target
- (void)user:(id)item {}
- (BOOL)validateMenuItem:(NSMenuItem *)item {
    return ![item.representedObject isEqual:@"next"];
}
@end

static double now(void) {
    return clock_gettime_nsec_np(CLOCK_UPTIME_RAW)*1e-6;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSMenu *menu=[NSMenu new];
        Target *target=[Target new];
        NSString *source=[NSString stringWithContentsOfFile:@"modules/ember/controls.blood" encoding:NSUTF8StringEncoding error:nil];
        NSRegularExpression *pattern=[NSRegularExpression regularExpressionWithPattern:@"emit\\(\"item\", ([-0-9]+), \"([^\"]+)\"\\)" options:0 error:nil];
        assert(source && pattern);
        for (NSTextCheckingResult *row in [pattern matchesInString:source options:0 range:NSMakeRange(0,source.length)]) {
            NSArray<NSString *> *parts=[[source substringWithRange:[row rangeAtIndex:2]] componentsSeparatedByString:@"|"];
            if ([parts[1] hasSuffix:@":"] || [parts[1] isEqual:@"queuePolicy"]) continue;
            NSString *ch=[parts[2] stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"@^~"]];
            NSDictionary *arrows=@{@"←":@"\uF702",@"→":@"\uF703",@"↑":@"\uF700",@"↓":@"\uF701"};
            NSMenuItem *item=[menu addItemWithTitle:parts[0] action:@selector(user:) keyEquivalent:arrows[ch]?:ch];
            item.target=target; item.representedObject=parts[1];
            item.tag=[[source substringWithRange:[row rangeAtIndex:1]] integerValue];
            item.keyEquivalentModifierMask=([parts[2] containsString:@"@"]?NSEventModifierFlagCommand:0)|([parts[2] containsString:@"^"]?NSEventModifierFlagShift:0)|([parts[2] containsString:@"~"]?NSEventModifierFlagOption:0);
        }
        NSUserDefaults *defaults=[[NSUserDefaults alloc] initWithSuiteName:[NSString stringWithFormat:@"dev.ember.test.commands.%d",getpid()]];
        EmberCommands *palette=[[EmberCommands alloc] initWithMenu:menu defaults:defaults];
        [palette prepare];
        NSArray *queries=@[@"s",@"sa",@"sav",@"save",@"save f",@"save fr",@"save fra",@"save fram",@"save frame",@"volume",@"sub line",@"mk in",@"csl",@"xyz"];
        assert(![[palette search:@"next" all:NO] containsObject:[palette item:@"next" value:0]]);
        assert([[palette search:@"next" all:YES] containsObject:[palette item:@"next" value:0]]);
        for (NSString *q in queries) [palette search:q all:NO];
        assert([[palette search:@"mk in" all:NO].firstObject.title isEqual:@"Mark In"]);
        NSMenuItem *back=[palette item:@"back" value:0];
        back.title=@"Back 300 Seconds";
        assert([palette search:@"300" all:NO].firstObject==back);
        NSArray *events=@[
            [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:NSEventModifierFlagCommand timestamp:0 windowNumber:0 context:nil characters:@"k" charactersIgnoringModifiers:@"k" isARepeat:NO keyCode:40],
            [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:NSEventModifierFlagShift timestamp:0 windowNumber:0 context:nil characters:@"\uF702" charactersIgnoringModifiers:@"\uF702" isARepeat:NO keyCode:123]
        ];
        assert([[palette itemForEvent:events[0]].representedObject isEqual:@"palette"]);
        assert([[palette itemForEvent:events[1]].representedObject isEqual:@"skip"]);
        NSMutableArray<NSNumber *> *times=[NSMutableArray array],*keypress=[NSMutableArray array];
        NSUInteger checksum=0;
        for(int rep=0;rep<17;rep++) {
            double t=now();
            for(int repeat=0;repeat<80;repeat++) @autoreleasepool {
                for(NSString *q in queries) checksum+=[palette search:q all:NO].count;
            }
            [times addObject:@((now()-t)*1000/80)];
            t=now();
            for(int repeat=0;repeat<10000;repeat++) @autoreleasepool {
                checksum+=([palette itemForEvent:events[repeat%2]]!=nil);
            }
            [keypress addObject:@((now()-t)*1e6/10000)];
        }
        [times sortUsingSelector:@selector(compare:)];
        [keypress sortUsingSelector:@selector(compare:)];
        printf("%ld command titles, %lu queries median %.3f us, key lookup median %.1f ns. Checksum %lu\n",menu.numberOfItems,queries.count,times[times.count/2].doubleValue,keypress[keypress.count/2].doubleValue,checksum);
    }
}
