#import "CaptionStyle.h"
#import <objc/runtime.h>

// Attached only for the lifetime of a styled cue. Plain lines keep the
// original stringValue path, including VoiceOver and transcript access.
@interface EmberCaption : NSObject
@property(copy) NSString *spans;
@property(strong) NSColor *base;
@property CGFloat point;
@end
@implementation EmberCaption
@end
static const char styleKey;

static BOOL number(const char **p, char end, NSUInteger *value) {
    NSUInteger n=0;
    const char *s=*p;
    while (*s>='0' && *s<='9') {
        n=n*10+(*s++-'0');
        if (n>0x1fffffff) return NO;
    }
    if (s==*p || *s!=end) return NO;
    *p=s+1;
    *value=n;
    return YES;
}

static BOOL boundary(NSString *text, NSUInteger at) {
    return at==text.length || !CFStringIsSurrogateLowCharacter([text characterAtIndex:at]);
}

static void style(NSTextField *label, EmberCaption *cue, NSString *text, CGFloat point) {
    cue.point=point;
    NSFont *base=[NSFont systemFontOfSize:point weight:NSFontWeightSemibold];
    NSMutableParagraphStyle *paragraph=[NSMutableParagraphStyle new];
    paragraph.alignment=NSTextAlignmentCenter;
    paragraph.lineBreakMode=NSLineBreakByWordWrapping;
    NSMutableAttributedString *result=[[NSMutableAttributedString alloc] initWithString:text
        attributes:@{NSFontAttributeName:base, NSForegroundColorAttributeName:cue.base,
                     NSParagraphStyleAttributeName:paragraph}];
    const char *p=cue.spans.UTF8String;
    NSUInteger last=0, count=0;
    while (p && *p && count++<128) {
        NSUInteger start,end,flags;
        if (!number(&p,',',&start) || !number(&p,',',&end) || !number(&p,';',&flags) ||
            start<last || start>=end || end>text.length || !boundary(text,start) || !boundary(text,end)) break;
        NSRange range=NSMakeRange(start,end-start);
        last=end;
        if (flags&3) {
            NSFont *font=(flags&1)?[NSFont boldSystemFontOfSize:point]:base;
            if (flags&2) {
                NSFontManager *manager=NSFontManager.sharedFontManager;
                font=[manager convertFont:font toHaveTrait:NSItalicFontMask] ?: font;
                if (!([manager traitsOfFont:font]&NSItalicFontMask))
                    [result addAttribute:NSObliquenessAttributeName value:@.2 range:range];
            }
            [result addAttribute:NSFontAttributeName value:font range:range];
        }
        if (flags&4) [result addAttribute:NSUnderlineStyleAttributeName value:@(NSUnderlineStyleSingle) range:range];
        if (flags&8) [result addAttribute:NSStrikethroughStyleAttributeName value:@(NSUnderlineStyleSingle) range:range];
        if (flags&16) {
            NSInteger color=flags>>5;
            NSColor *ink=[NSColor colorWithSRGBRed:(color>>16)/255. green:((color>>8)&255)/255.
                                               blue:(color&255)/255. alpha:1];
            [result addAttribute:NSForegroundColorAttributeName value:ink range:range];
        }
    }
    label.attributedStringValue=result;
}

void EmberSizeCaption(NSTextField *label, CGFloat point) {
    EmberCaption *cue=objc_getAssociatedObject(label,&styleKey);
    if (cue) {
        if (cue.point!=point) style(label,cue,label.stringValue,point);
    } else if (label.font.pointSize!=point) {
        label.font=[NSFont systemFontOfSize:point weight:NSFontWeightSemibold];
    }
}

void EmberSetCaption(NSTextField *label, NSString *text, int64_t kind) {
    EmberCaption *cue=objc_getAssociatedObject(label,&styleKey);
    label.hidden=!kind;
    if (kind==2) {
        // Only numeric ranges are interpreted. Never give movie text to
        // AppKit's HTML or RTF readers, even when it looks like markup.
        NSRange sep=[text rangeOfString:@"|" options:0 range:NSMakeRange(0,MIN(text.length,4096))];
        if (sep.location!=NSNotFound) {
            if (!cue) {
                cue=[EmberCaption new];
                cue.base=label.textColor ?: NSColor.whiteColor;
                cue.point=label.font.pointSize ?: 17;
                objc_setAssociatedObject(label,&styleKey,cue,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
            cue.spans=[text substringToIndex:sep.location];
            style(label,cue,[text substringFromIndex:NSMaxRange(sep)],cue.point);
            return;
        }
    }
    label.stringValue=kind?text:@"";
    if (cue) {
        label.font=[NSFont systemFontOfSize:cue.point weight:NSFontWeightSemibold];
        label.textColor=cue.base;
        label.alignment=NSTextAlignmentCenter;
        objc_setAssociatedObject(label,&styleKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}
