#import <UIKit/UIKit.h>
#import <mach/mach.h>
#import <mach/mach_host.h>
#import <mach/host_info.h>
#import <mach/processor_info.h>
#import <mach/vm_statistics.h>
#import <stdint.h>

static UIWindow *TMWindow;
static UILabel *TMLabel;
static NSTimer *TMRefreshTimer;
static natural_t TMPreviousCPUCount = 0;
static processor_cpu_load_info_t *TMPreviousCPUInfo = NULL;

static NSArray<NSNumber *> *TMReadCPUUsage(void) {
    natural_t cpuCount = 0;
    processor_info_array_t cpuInfo = NULL;
    mach_msg_type_number_t infoCount = 0;

    kern_return_t result = host_processor_info(mach_host_self(),
                                                PROCESSOR_CPU_LOAD_INFO,
                                                &cpuCount,
                                                &cpuInfo,
                                                &infoCount);
    if (result != KERN_SUCCESS || cpuInfo == NULL || cpuCount == 0) {
        return @[];
    }

    processor_cpu_load_info_t current = (processor_cpu_load_info_t)cpuInfo;
    NSMutableArray<NSNumber *> *usage = [NSMutableArray arrayWithCapacity:cpuCount];

    if (TMPreviousCPUInfo == NULL || TMPreviousCPUCount != cpuCount) {
        if (TMPreviousCPUInfo != NULL) {
            vm_deallocate(mach_task_self(),
                          (vm_address_t)TMPreviousCPUInfo,
                          TMPreviousCPUCount * sizeof(processor_cpu_load_info_data_t));
        }
        TMPreviousCPUInfo = calloc(cpuCount, sizeof(processor_cpu_load_info_data_t));
        TMPreviousCPUCount = cpuCount;
        for (natural_t i = 0; i < cpuCount; i++) {
            TMPreviousCPUInfo[i] = current[i];
            [usage addObject:@0];
        }
    } else {
        for (natural_t i = 0; i < cpuCount; i++) {
            uint64_t user = current[i].cpu_ticks[CPU_STATE_USER] - TMPreviousCPUInfo[i].cpu_ticks[CPU_STATE_USER];
            uint64_t system = current[i].cpu_ticks[CPU_STATE_SYSTEM] - TMPreviousCPUInfo[i].cpu_ticks[CPU_STATE_SYSTEM];
            uint64_t idle = current[i].cpu_ticks[CPU_STATE_IDLE] - TMPreviousCPUInfo[i].cpu_ticks[CPU_STATE_IDLE];
            uint64_t nice = current[i].cpu_ticks[CPU_STATE_NICE] - TMPreviousCPUInfo[i].cpu_ticks[CPU_STATE_NICE];
            uint64_t total = user + system + idle + nice;
            double percent = total > 0 ? (double)(total - idle) * 100.0 / (double)total : 0.0;
            percent = MIN(100.0, MAX(0.0, percent));
            [usage addObject:@((NSInteger)llround(percent))];
            TMPreviousCPUInfo[i] = current[i];
        }
    }

    vm_deallocate(mach_task_self(),
                  (vm_address_t)cpuInfo,
                  infoCount * sizeof(integer_t));
    return usage;
}

static NSString *TMReadMemoryUsage(void) {
    vm_statistics64_data_t vmStats = {0};
    mach_msg_type_number_t count = HOST_VM_INFO64_COUNT;
    kern_return_t result = host_statistics64(mach_host_self(),
                                              HOST_VM_INFO64,
                                              (host_info64_t)&vmStats,
                                              &count);
    if (result != KERN_SUCCESS) {
        return @"RAM --";
    }

    uint64_t pageSize = (uint64_t)vm_page_size;
    uint64_t freePages = vmStats.free_count;
    uint64_t speculativePages = vmStats.speculative_count;
    uint64_t purgeablePages = vmStats.purgeable_count;
    uint64_t totalBytes = (uint64_t)NSProcessInfo.processInfo.physicalMemory;
    uint64_t reclaimableBytes = (freePages + speculativePages + purgeablePages) * pageSize;
    uint64_t usedBytes = totalBytes > reclaimableBytes ? totalBytes - reclaimableBytes : 0;

    double usedGB = (double)usedBytes / (1024.0 * 1024.0 * 1024.0);
    double totalGB = (double)totalBytes / (1024.0 * 1024.0 * 1024.0);
    return [NSString stringWithFormat:@"RAM %.1f/%.1f GB", usedGB, totalGB];
}

static NSString *TMFormattedText(void) {
    NSArray<NSNumber *> *usage = TMReadCPUUsage();
    if (usage.count == 0) {
        return [NSString stringWithFormat:@"CPU unavailable\n%@", TMReadMemoryUsage()];
    }

    NSMutableString *text = [NSMutableString string];
    for (NSUInteger i = 0; i < usage.count; i += 2) {
        NSInteger first = usage[i].integerValue;
        [text appendFormat:@"CPU%-2lu %3ld%%", (unsigned long)i, (long)first];
        if (i + 1 < usage.count) {
            NSInteger second = usage[i + 1].integerValue;
            [text appendFormat:@"    CPU%-2lu %3ld%%", (unsigned long)(i + 1), (long)second];
        }
        [text appendString:@"\n"];
    }
    [text appendString:TMReadMemoryUsage()];
    return text;
}

static void TMUpdateDisplay(void) {
    if (!TMLabel) return;
    TMLabel.text = TMFormattedText();
    [TMLabel sizeToFit];
}

static void TMInstallOverlay(void) {
    if (TMWindow) return;

    CGRect bounds = UIScreen.mainScreen.bounds;
    TMWindow = [[UIWindow alloc] initWithFrame:bounds];
    TMWindow.windowLevel = UIWindowLevelStatusBar + 100.0;
    TMWindow.backgroundColor = UIColor.clearColor;
    TMWindow.userInteractionEnabled = NO;

    UIViewController *controller = [[UIViewController alloc] init];
    controller.view.backgroundColor = UIColor.clearColor;
    TMWindow.rootViewController = controller;

    TMLabel = [[UILabel alloc] initWithFrame:CGRectMake(10.0, 70.0, 290.0, 20.0)];
    TMLabel.numberOfLines = 0;
    TMLabel.textColor = UIColor.whiteColor;
    TMLabel.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.62];
    TMLabel.font = [UIFont monospacedSystemFontOfSize:10.0 weight:UIFontWeightMedium];
    TMLabel.lineBreakMode = NSLineBreakByClipping;
    TMLabel.layer.cornerRadius = 6.0;
    TMLabel.layer.masksToBounds = YES;
    TMLabel.textAlignment = NSTextAlignmentLeft;
    TMLabel.layoutMargins = UIEdgeInsetsMake(5, 7, 5, 7);
    TMLabel.frame = CGRectMake(10.0, 70.0, 290.0, 20.0);
    [controller.view addSubview:TMLabel];

    TMWindow.hidden = NO;
    TMUpdateDisplay();
    TMRefreshTimer = [NSTimer scheduledTimerWithTimeInterval:1.0
                                                      repeats:YES
                                                        block:^(__unused NSTimer *timer) {
        TMUpdateDisplay();
    }];
}

%ctor {
    @autoreleasepool {
        if (![NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.apple.springboard"]) {
            return;
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            TMInstallOverlay();
        });
    }
}
