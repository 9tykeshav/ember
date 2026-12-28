// clang -fobjc-arc -O2 tests/bench/power.m -o build/bench-power -framework Foundation -lIOReport
// Whole-chip energy from IOReport over argv[1] seconds, every process included.
#import <Foundation/Foundation.h>
typedef struct IOReportSubscription *Sub;
extern CFDictionaryRef IOReportCopyChannelsInGroup(CFStringRef,CFStringRef,uint64_t,uint64_t,uint64_t);
extern Sub IOReportCreateSubscription(void *,CFMutableDictionaryRef,CFMutableDictionaryRef *,uint64_t,CFTypeRef);
extern CFDictionaryRef IOReportCreateSamples(Sub,CFMutableDictionaryRef,CFTypeRef);
extern CFDictionaryRef IOReportCreateSamplesDelta(CFDictionaryRef,CFDictionaryRef,CFTypeRef);
extern CFStringRef IOReportChannelGetChannelName(CFDictionaryRef);
extern CFStringRef IOReportChannelGetUnitLabel(CFDictionaryRef);
extern int64_t IOReportSimpleGetIntegerValue(CFDictionaryRef,int32_t);
int main(int c,char **v){@autoreleasepool{
    CFDictionaryRef all=IOReportCopyChannelsInGroup(CFSTR("Energy Model"),NULL,0,0,0);
    if(!all){puts("unavailable");return 1;}
    CFMutableDictionaryRef want=CFDictionaryCreateMutableCopy(NULL,0,all),got=NULL;
    Sub s=IOReportCreateSubscription(NULL,want,&got,0,NULL);
    if(!s){puts("unavailable");return 1;}
    CFDictionaryRef a=IOReportCreateSamples(s,got,NULL);NSDate *t=NSDate.date;
    [NSThread sleepForTimeInterval:c>1?atof(v[1]):5];
    CFDictionaryRef b=IOReportCreateSamples(s,got,NULL);double dt=-t.timeIntervalSinceNow;
    NSDictionary *d=CFBridgingRelease(IOReportCreateSamplesDelta(a,b,NULL));
    for(id x in d[@"IOReportChannels"]){CFDictionaryRef e=(__bridge CFDictionaryRef)x;
        NSString *n=(__bridge NSString *)IOReportChannelGetChannelName(e);
        NSString *u=[(__bridge NSString *)IOReportChannelGetUnitLabel(e) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        double k=[u isEqual:@"mJ"]?1:[u isEqual:@"uJ"]?1e-3:1e-6,mw=IOReportSimpleGetIntegerValue(e,0)*k/dt;
        if(mw>.5&&([n isEqual:@"CPU Energy"]||[n isEqual:@"GPU Energy"]||[n hasPrefix:@"DRAM"]||[n hasPrefix:@"DISP"]||[n hasPrefix:@"AVD"]||(c>2)))printf("%s=%.0f ",n.UTF8String,mw);}
    puts("");}}
