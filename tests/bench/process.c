// clang -O2 -Wall -Wextra tests/bench/process.c -o build/bench-sampler
// Usage: build/bench-sampler [-i interval_ms] [-n polls] executable [executable ...]
// One CSV row per matching process per poll. Counters are cumulative and
// include the main process only. SIGINT or SIGTERM stops an unbounded run.
#include <errno.h>
#include <inttypes.h>
#include <libproc.h>
#include <mach/mach_time.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/resource.h>
#include <sys/sysctl.h>
#include <time.h>
#include <unistd.h>

static volatile sig_atomic_t stopping;
static mach_timebase_info_data_t scale;
static void stop(int sig) { (void)sig; stopping=1; }

static uint64_t cpu_ns(uint64_t ticks) {
    // proc_pid_rusage CPU counters use Mach ticks, including on Apple silicon.
    return (uint64_t)((__uint128_t)ticks*scale.numer/scale.denom);
}

static void sample(pid_t pid, const char *name) {
    struct proc_bsdinfo b;
    if (proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &b, sizeof b) != sizeof b) {
        if (errno!=ESRCH) perror("proc_pidinfo");
        return;
    }
    struct rusage_info_v2 r;
    uint64_t stamp=clock_gettime_nsec_np(CLOCK_REALTIME);
    int ok=proc_pid_rusage(pid, RUSAGE_INFO_V2, (rusage_info_t *)&r)==0;
    struct proc_taskinfo task;
    if (!ok) {
        if (errno==ESRCH) return;
        static int warned;
        if (!warned) {
            fprintf(stderr, "proc_pid_rusage: %s. Missing fields will be empty.\n", strerror(errno));
            warned=1;
        }
        if (proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &task, sizeof task) != sizeof task) return;
    }
    printf("%" PRIu64 ".%09" PRIu64 ",%" PRIu64 ".%06" PRIu64 ",%d,\"",
           stamp/1000000000,stamp%1000000000,b.pbi_start_tvsec,b.pbi_start_tvusec,pid);
    for (;*name;name++) { if (*name=='"') putchar('"'); putchar(*name); }
    if (ok)
        printf("\",%" PRIu64 ",%" PRIu64 ",%" PRIu64 ",%" PRIu64 ",%" PRIu64 "\n",
               cpu_ns(r.ri_user_time+r.ri_system_time),r.ri_phys_footprint,
               r.ri_resident_size,r.ri_diskio_bytesread,r.ri_pkg_idle_wkups);
    else
        printf("\",%" PRIu64 ",,%" PRIu64 ",,\n",
               cpu_ns(task.pti_total_user+task.pti_total_system),task.pti_resident_size);
}

static void usage(void) {
    fprintf(stderr,"Usage: bench-sampler [-i interval_ms] [-n polls] executable [executable ...]\n");
    exit(2);
}

int main(int argc, char **argv) {
    long polls=-1, ms=200;
    int opt;
    while ((opt=getopt(argc,argv,"i:n:"))!=-1) {
        if (opt!='i' && opt!='n') usage();
        char *end;
        errno=0;
        long value=strtol(optarg,&end,10);
        if (errno || *end || value<1) usage();
        if (opt=='i') ms=value;
        else polls=value;
    }
    if (ms>60000 || optind==argc) usage();
    for (int i=optind;i<argc;i++) {
        char *path=realpath(argv[i],NULL);
        if (!path || access(path,X_OK)) { perror(argv[i]); return 2; }
        argv[i]=path;
    }
    mach_timebase_info(&scale);
    signal(SIGINT,stop);
    signal(SIGTERM,stop);
    puts("unix_s,start_s,pid,app,cpu_ns,footprint_bytes,rss_bytes,read_bytes,idle_wakeups");
    const int mib[]={CTL_KERN,KERN_PROC,KERN_PROC_UID,(int)getuid()};
    struct kinfo_proc *list=NULL;
    size_t capacity=0;
    const uint64_t interval=ms*1000000ULL;
    uint64_t next=clock_gettime_nsec_np(CLOCK_MONOTONIC);
    while (!stopping) {
        size_t bytes=capacity;
        while (!capacity || sysctl((int *)mib,4,list,&bytes,NULL,0)<0) {
            if (capacity && errno!=ENOMEM) { perror("KERN_PROC_UID"); return 1; }
            capacity=capacity ? capacity*2 : 512*sizeof(*list);
            list=reallocf(list,capacity);
            if (!list) { perror("reallocf"); return 1; }
            bytes=capacity;
        }
        for (size_t k=0;k<bytes/sizeof(*list);k++) {
            const struct extern_proc *p=&list[k].kp_proc;
            for (int i=optind;i<argc;i++) {
                const char *name=strrchr(argv[i],'/')+1;
                // p_comm may be truncated. Verify the full path before sampling.
                if (strncmp(name,p->p_comm,MAXCOMLEN-1)) continue;
                char path[PROC_PIDPATHINFO_MAXSIZE];
                if (proc_pidpath(p->p_pid,path,sizeof path)<=0 || strcmp(path,argv[i])) continue;
                sample(p->p_pid,name);
                break;
            }
        }
        if (fflush(stdout)) return 1;
        if (polls>0 && --polls==0) break;
        uint64_t now=clock_gettime_nsec_np(CLOCK_MONOTONIC);
        // Use absolute deadlines. Skip missed polls instead of bursting.
        next+=interval;
        if (next<=now) next+=((now-next)/interval+1)*interval;
        struct timespec delay={(time_t)((next-now)/1000000000),(long)((next-now)%1000000000)};
        if (!stopping) nanosleep(&delay,NULL);
    }
    free(list);
    for (int i=optind;i<argc;i++) free(argv[i]);
    return 0;
}
