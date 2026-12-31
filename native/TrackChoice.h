// The UI owns locale names. Blood ranks eligible tracks by purpose.
#import "ember.h"

static NSString *LanguageCode(NSString *tag) {
    if (!tag.length || [tag isEqual:@"und"]) return @"";
    NSString *canonical=[NSLocale canonicalLanguageIdentifierFromString:tag];
    return [[canonical componentsSeparatedByString:@"-"].firstObject lowercaseString] ?: @"";
}

static inline NSInteger PreferredIndex(NSArray<NSDictionary *> *tracks, NSDictionary *choice, NSInteger fallback) {
    NSString *language=choice[@"language"];
    if (tracks.count<=1 && !language.length) return fallback;
    NSInteger role=[choice[@"role"] integerValue];
    NSInteger best=-1, result=fallback;
    for (NSUInteger i=0;i<tracks.count;i++) {
        NSDictionary *track=tracks[i];
        int match=!language.length ? 0 : ([language isEqual:LanguageCode(track[@"language"])] ? 1 : -1);
        NSInteger score=ember_track_score(match,[track[@"role"] integerValue],role,[track[@"default"] boolValue]);
        if (score>best || (score==best && score>=0 && (NSInteger)i==fallback)) {
            best=score;
            result=i;
        }
    }
    return result;
}

// Only accept a language and known qualifiers after the full movie stem.
// Do not attach "Film.2.srt" or "Film.trailer.srt" to "Film.mp4".
static NSDictionary *SidecarInfo(NSString *filename, NSString *stem) {
    NSString *base=filename.stringByDeletingPathExtension;
    if ([base caseInsensitiveCompare:stem]==NSOrderedSame)
        return @{@"language":@"",@"exact":@YES,@"role":@0};
    if (base.length<=stem.length || ![base.lowercaseString hasPrefix:[stem.lowercaseString stringByAppendingString:@"."]]) return nil;
    NSString *suffix=[[base substringFromIndex:stem.length+1] lowercaseString];
    NSString *lang=@"";
    int role=0;
    for (NSString *token in [suffix componentsSeparatedByString:@"."]) {
        if ([token isEqual:@"forced"]) role=1;
        else if ([token isEqual:@"sdh"] || [token isEqual:@"cc"] || ([token isEqual:@"hi"] && lang.length)) role=3;
        else if ([token isEqual:@"commentary"]) role=2;
        else if ([token isEqual:@"full"] || [token isEqual:@"default"]) continue;
        else {
            NSString *code=[token stringByReplacingOccurrencesOfString:@"_" withString:@"-"];
            NSArray *parts=[code componentsSeparatedByString:@"-"];
            if (lang.length || parts.count>3) return nil;
            for (NSString *part in parts) {
                if (part.length<2 || part.length>4 ||
                    [part rangeOfCharacterFromSet:NSCharacterSet.letterCharacterSet.invertedSet].location!=NSNotFound) return nil;
            }
            if ([parts.firstObject length]>3) return nil;
            lang=LanguageCode(code);
            if (!lang.length || ![NSLocale.currentLocale localizedStringForLanguageCode:lang]) return nil;
        }
    }
    if (!lang.length && !role) return nil;
    return @{@"language":lang,@"role":@(role)};
}

static NSString *ReadSidecar(NSURL *url) {
    NSNumber *size=nil,*regular=nil;
    [url getResourceValue:&regular forKey:NSURLIsRegularFileKey error:nil];
    [url getResourceValue:&size forKey:NSURLFileSizeKey error:nil];
    if (!regular.boolValue || !size || size.unsignedLongLongValue>16*1024*1024) return nil;
    NSString *body=[NSString stringWithContentsOfURL:url usedEncoding:nil error:nil];
    if (!body) body=[NSString stringWithContentsOfURL:url encoding:NSWindowsCP1252StringEncoding error:nil];
    return [body lengthOfBytesUsingEncoding:NSUTF8StringEncoding]<=16777216 ? body : nil;
}
