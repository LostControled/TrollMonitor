#import "MonitorHUD.h"
#import "HUDBackdropLabel.h"
#import <UIKit/UIKit.h>
#import <mach/mach.h>
#import <mach/mach_host.h>
#import <notify.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <dlfcn.h>
#import <unistd.h>
#import <math.h>
#import <net/if.h>
#import <ifaddrs.h>
#import <sys/socket.h>
#import <sys/sysctl.h>

#define HUD_STOP_NOTIFICATION "com.lostcontroled.trollmonitor.stop"
#define HUD_OPTIONS_NOTIFICATION "com.lostcontroled.trollmonitor.options"
#define HUD_POSITION_NOTIFICATION "com.lostcontroled.trollmonitor.position"
static int TMHUDOptionsNotifyToken = NOTIFY_TOKEN_INVALID;
static uint64_t TMHUDDisplayOptions = 3ULL;

typedef struct {
    uint64_t inputBytes;
    uint64_t outputBytes;
} TMNetworkBytes;

static TMNetworkBytes TMGetNetworkBytes(void) {
    TMNetworkBytes totals = {0, 0};
    struct ifaddrs *list = NULL;
    if (getifaddrs(&list) != 0) return totals;
    for (struct ifaddrs *ifa = list; ifa; ifa = ifa->ifa_next) {
        if (!ifa->ifa_name || !ifa->ifa_addr || !ifa->ifa_data) continue;
        if (ifa->ifa_addr->sa_family != AF_LINK) continue;
        if (!(ifa->ifa_flags & IFF_UP) && !(ifa->ifa_flags & IFF_RUNNING)) continue;
        if (strncmp(ifa->ifa_name, "en", 2) && strncmp(ifa->ifa_name, "pdp_ip", 6)) continue;
        struct if_data *data = (struct if_data *)ifa->ifa_data;
        totals.inputBytes += data->ifi_ibytes;
        totals.outputBytes += data->ifi_obytes;
    }
    freeifaddrs(list);
    return totals;
}

static NSString *TMFormatRate(uint64_t bytesPerSecond) {
    if (bytesPerSecond < 1024) return [NSString stringWithFormat:@"%lluB/s", bytesPerSecond];
    if (bytesPerSecond < 1024 * 1024) return [NSString stringWithFormat:@"%.0fKB/s", (double)bytesPerSecond / 1024.0];
    return [NSString stringWithFormat:@"%.2fMB/s", (double)bytesPerSecond / (1024.0 * 1024.0)];
}

static NSString *TMFixedWidthField(NSString *value, NSUInteger width) {
    if (value.length >= width) return value;
    return [value stringByPaddingToLength:width withString:@" " startingAtIndex:0];
}

// Apple Silicon reports performance levels from fastest (0) to slowest (1).
// host_processor_info enumerates E-cores first, followed by P-cores on Apple Silicon.
static natural_t TMGetEfficiencyCoreCount(natural_t totalCoreCount) {
    uint32_t count = 0;
    size_t size = sizeof(count);
    if (sysctlbyname("hw.perflevel1.logicalcpu", &count, &size, NULL, 0) != 0 || count == 0) {
        size = sizeof(count);
        if (sysctlbyname("hw.perflevel1.physicalcpu", &count, &size, NULL, 0) != 0) return 0;
    }
    return MIN((natural_t)count, totalCoreCount);
}

@interface TMHUDWindow : UIWindow
@end
@implementation TMHUDWindow
// Keep the HUD visible without making it the active/key window.
- (BOOL)canBecomeKeyWindow { return NO; }
// Explicitly opt out of hit testing so touches pass to the app underneath.
- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event { return NO; }
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event { return nil; }
- (BOOL)_isSystemWindow { return YES; }
- (BOOL)_isWindowServerHostingManaged { return NO; }
// Match TrollSpeed's system-level pass-through mechanism. The HUD is display-only.
- (BOOL)_ignoresHitTest { return YES; }
- (BOOL)_isSecure { return YES; }
- (BOOL)_shouldCreateContextAsSecure { return YES; }
@end

@interface TMHUDController : UIViewController
@end
@implementation TMHUDController {
    HUDBackdropLabel *_readout;
    NSTimer *_timer;
    natural_t _cpuCount;
    processor_info_array_t _previousCPU;
    mach_msg_type_number_t _previousCount;
    id _orientationObserver;
    UIView *_panel;
    NSLayoutConstraint *_panelTopConstraint;
    NSLayoutConstraint *_panelLeadingConstraint;
    BOOL _positionInitialized;
    BOOL _isFocused;
    UIInterfaceOrientation _orientation;
    NSTimeInterval _orientationDuration;
    uint64_t _previousInputBytes;
    uint64_t _previousOutputBytes;
    BOOL _networkBaselineReady;
    CFIndex _previousDirtyFrameCount;
    BOOL _fpsBaselineReady;
    int _positionNotifyToken;
}
- (BOOL)shouldAutorotate { return NO; }
- (UIInterfaceOrientationMask)supportedInterfaceOrientations { return UIInterfaceOrientationMaskPortrait; }

static CGRect TMOrientationBounds(UIInterfaceOrientation orientation, CGRect bounds) {
    if (UIInterfaceOrientationIsLandscape(orientation))
        return CGRectMake(0, 0, bounds.size.height, bounds.size.width);
    return bounds;
}

static CGFloat TMOrientationAngle(UIInterfaceOrientation orientation) {
    switch (orientation) {
        case UIInterfaceOrientationLandscapeLeft: return -M_PI_2;
        case UIInterfaceOrientationLandscapeRight: return M_PI_2;
        case UIInterfaceOrientationPortraitUpsideDown: return M_PI;
        default: return 0;
    }
}

- (void)applyOrientation:(UIInterfaceOrientation)orientation duration:(NSTimeInterval)duration {
    if (orientation < UIInterfaceOrientationPortrait || orientation > UIInterfaceOrientationLandscapeRight)
        return;
    _orientation = orientation;
    if (!self.isViewLoaded) return;

    CGRect bounds = TMOrientationBounds(orientation, UIScreen.mainScreen.bounds);
    [self.view setHidden:YES];
    self.view.transform = CGAffineTransformIdentity;
    self.view.bounds = bounds;
    if (_panelTopConstraint && _panelLeadingConstraint) {
        NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
        if ([defaults objectForKey:@"TrollMonitorHUDPositionX"] && [defaults objectForKey:@"TrollMonitorHUDPositionY"]) {
            CGFloat x = MIN(1.0, MAX(0.0, [defaults doubleForKey:@"TrollMonitorHUDPositionX"]));
            CGFloat y = MIN(1.0, MAX(0.0, [defaults doubleForKey:@"TrollMonitorHUDPositionY"]));
            CGFloat maxLeading = MAX(0.0, CGRectGetWidth(bounds) - CGRectGetWidth(_panel.bounds));
            _panelLeadingConstraint.constant = MIN(maxLeading, x * CGRectGetWidth(bounds));
            _panelTopConstraint.constant = y * CGRectGetHeight(bounds);
        } else {
            _panelLeadingConstraint.constant = 12.0;
        }
    }
    [self.view setNeedsLayout];
    [self.view layoutIfNeeded];

    [UIView animateWithDuration:MAX(0.0, duration) animations:^{
        self.view.transform = CGAffineTransformMakeRotation(TMOrientationAngle(orientation));
    } completion:^(BOOL finished) {
        self.view.hidden = NO;
        [self.view setNeedsLayout];
    }];
}

- (void)startOrientationObserver {
    dlopen("/System/Library/PrivateFrameworks/FrontBoardServices.framework/FrontBoardServices", RTLD_NOW);
    Class observerClass = objc_getClass("FBSOrientationObserver");
    if (!observerClass) return;

    _orientationObserver = [[observerClass alloc] init];
    __unsafe_unretained typeof(self) weakSelf = self;
    void (^handler)(id) = ^(id update) {
        NSInteger value = [[update valueForKey:@"orientation"] integerValue];
        NSTimeInterval duration = [[update valueForKey:@"duration"] doubleValue];
        dispatch_async(dispatch_get_main_queue(), ^{
            [weakSelf applyOrientation:(UIInterfaceOrientation)value duration:duration];
        });
    };
    SEL setHandler = NSSelectorFromString(@"setHandler:");
    if ([_orientationObserver respondsToSelector:setHandler]) {
        ((void (*)(id, SEL, id))objc_msgSend)(_orientationObserver, setHandler, handler);
    }
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.clearColor;
    // Keep the container fully transparent; the label draws its own subtle
    // per-line backing so empty space around the HUD remains untouched.
    _panel = [UIView new];
    _panel.backgroundColor = UIColor.clearColor;
    _panel.opaque = NO;
    _panel.layer.cornerRadius = 9.0;
    _panel.layer.masksToBounds = YES;
    _panel.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:_panel];
    _readout = [HUDBackdropLabel new];
    _readout.numberOfLines = 0;
    _readout.textAlignment = NSTextAlignmentLeft;
    _readout.textColor = UIColor.whiteColor;
    _readout.font = [UIFont monospacedSystemFontOfSize:13 weight:UIFontWeightBold];
    _readout.adjustsFontSizeToFitWidth = YES;
    _readout.minimumScaleFactor = 0.85;
    _readout.backgroundColor = UIColor.clearColor;
    _readout.opaque = NO;
    _readout.layer.shadowColor = UIColor.blackColor.CGColor;
    _readout.layer.shadowOpacity = 0.55;
    _readout.layer.shadowRadius = 1.0;
    _readout.layer.shadowOffset = CGSizeMake(0, 1);
    _readout.translatesAutoresizingMaskIntoConstraints = NO;
    [_panel addSubview:_readout];

    _panelLeadingConstraint = [_panel.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:12.0];
    _panelTopConstraint = [_panel.topAnchor constraintEqualToAnchor:self.view.topAnchor constant:92];
    [NSLayoutConstraint activateConstraints:@[
        _panelLeadingConstraint,
        _panelTopConstraint,
        [_panel.widthAnchor constraintLessThanOrEqualToAnchor:self.view.widthAnchor constant:-24],
        [_readout.leadingAnchor constraintEqualToAnchor:_panel.leadingAnchor constant:11],
        [_readout.trailingAnchor constraintEqualToAnchor:_panel.trailingAnchor constant:-11],
        [_readout.topAnchor constraintEqualToAnchor:_panel.topAnchor constant:8],
        [_readout.bottomAnchor constraintEqualToAnchor:_panel.bottomAnchor constant:-8]
    ]];

    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    // Migrate the previous normalized center-X value to a left-edge position.
    // The panel is laid out first so its actual width is known.
    [self.view layoutIfNeeded];
    CGFloat screenWidth = CGRectGetWidth(self.view.bounds);
    CGFloat panelWidth = CGRectGetWidth(_panel.bounds);
    if ([defaults objectForKey:@"TrollMonitorHUDPositionX"]) {
        CGFloat savedX = MIN(1.0, MAX(0.0, [defaults doubleForKey:@"TrollMonitorHUDPositionX"]));
        CGFloat leading = savedX * screenWidth;
        // Convert legacy center-based coordinates exactly once. Current builds
        // store the left edge, so repeating this conversion on every launch
        // would make the HUD drift and appear to lose its saved position.
        if (![defaults boolForKey:@"TrollMonitorHUDPositionMigratedToLeading"]) {
            leading -= panelWidth * 0.5;
            [defaults setBool:YES forKey:@"TrollMonitorHUDPositionMigratedToLeading"];
        }
        _panelLeadingConstraint.constant = MIN(MAX(0.0, screenWidth - panelWidth), MAX(0.0, leading));
        [defaults setDouble:(screenWidth > 0 ? _panelLeadingConstraint.constant / screenWidth : 0.0)
                     forKey:@"TrollMonitorHUDPositionX"];
    } else {
        _panelLeadingConstraint.constant = 12.0;
        [defaults setBool:YES forKey:@"TrollMonitorHUDPositionMigratedToLeading"];
    }
    if ([defaults objectForKey:@"TrollMonitorHUDPositionY"]) {
        CGFloat y = [defaults doubleForKey:@"TrollMonitorHUDPositionY"];
        _panelTopConstraint.constant = MIN(1.0, MAX(0.0, y)) * CGRectGetHeight(self.view.bounds);
    }
    [defaults synchronize];
    _positionInitialized = YES;

    _positionNotifyToken = NOTIFY_TOKEN_INVALID;
    notify_register_dispatch(HUD_POSITION_NOTIFICATION, &_positionNotifyToken, dispatch_get_main_queue(), ^(int token) {
        uint64_t direction = 0;
        if (notify_get_state(token, &direction) == NOTIFY_STATUS_OK) [self movePanel:direction];
    });
    [self startOrientationObserver];
    [self applyOrientation:_orientation duration:0];
    [self updateReadout];
    _timer = [NSTimer scheduledTimerWithTimeInterval:1.0 target:self selector:@selector(updateReadout) userInfo:nil repeats:YES];
}
- (void)movePanel:(uint64_t)direction {
    if (!_panel || !_panel.superview) return;
    CGFloat width = CGRectGetWidth(self.view.bounds);
    CGFloat height = CGRectGetHeight(self.view.bounds);
    CGFloat panelWidth = CGRectGetWidth(_panel.bounds);
    CGFloat panelHeight = CGRectGetHeight(_panel.bounds);
    CGFloat leading = _panelLeadingConstraint.constant;
    CGFloat top = _panelTopConstraint.constant;
    CGFloat step = 24.0;
    switch (direction) {
        case 1: top -= step; break;
        case 2: top += step; break;
        case 3: leading -= step; break;
        case 4: leading += step; break;
        default: return;
    }
    leading = MIN(width - panelWidth, MAX(0.0, leading));
    top = MIN(height - panelHeight, MAX(0.0, top));
    _panelLeadingConstraint.constant = leading;
    _panelTopConstraint.constant = top;
    [UIView animateWithDuration:0.12 animations:^{ [self.view layoutIfNeeded]; }];
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    [defaults setDouble:(width > 0 ? leading / width : 0.0) forKey:@"TrollMonitorHUDPositionX"];
    [defaults setDouble:(height > 0 ? top / height : 0.09) forKey:@"TrollMonitorHUDPositionY"];
    [defaults synchronize];
}

- (void)updateReadout {
    if (TMHUDOptionsNotifyToken == NOTIFY_TOKEN_INVALID) notify_register_check(HUD_OPTIONS_NOTIFICATION, &TMHUDOptionsNotifyToken);
    uint64_t receivedOptions = TMHUDDisplayOptions;
    if (notify_get_state(TMHUDOptionsNotifyToken, &receivedOptions) == NOTIFY_STATUS_OK) TMHUDDisplayOptions = receivedOptions;
    BOOL showCPU = (TMHUDDisplayOptions & 1ULL) != 0;
    BOOL showRAM = (TMHUDDisplayOptions & 2ULL) != 0;
    BOOL invertColors = (TMHUDDisplayOptions & 8ULL) != 0;
    BOOL textBackgroundEnabled = (TMHUDDisplayOptions & 16ULL) != 0;
    [_readout setColorInvertEnabled:invertColors];
    [_readout setTextBackgroundEnabled:textBackgroundEnabled];
    _panel.backgroundColor = UIColor.clearColor;
    _readout.font = [UIFont monospacedSystemFontOfSize:13 weight:UIFontWeightBold];
    NSMutableString *text = [NSMutableString string];

    if (showCPU) {
        natural_t count = 0;
        processor_info_array_t info = NULL;
        mach_msg_type_number_t infoCount = 0;
        kern_return_t kr = host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &count, &info, &infoCount);
        if (kr == KERN_SUCCESS && info) {
            processor_cpu_load_info_t current = (processor_cpu_load_info_t)info;
            processor_cpu_load_info_t previous = (processor_cpu_load_info_t)_previousCPU;
            NSUInteger coresPerRow = (count + 1) / 2;
            natural_t efficiencyCoreCount = TMGetEfficiencyCoreCount(count);
            [text appendString:@"CPU  "];
            for (natural_t i = 0; i < count; i++) {
                uint64_t user = current[i].cpu_ticks[CPU_STATE_USER];
                uint64_t system = current[i].cpu_ticks[CPU_STATE_SYSTEM];
                uint64_t nice = current[i].cpu_ticks[CPU_STATE_NICE];
                uint64_t idle = current[i].cpu_ticks[CPU_STATE_IDLE];
                uint64_t busyDelta = 0, totalDelta = 0;
                if (_previousCPU && i < _cpuCount) {
                    uint64_t oldBusy = previous[i].cpu_ticks[CPU_STATE_USER] + previous[i].cpu_ticks[CPU_STATE_SYSTEM] + previous[i].cpu_ticks[CPU_STATE_NICE];
                    uint64_t oldTotal = oldBusy + previous[i].cpu_ticks[CPU_STATE_IDLE];
                    uint64_t newBusy = user + system + nice;
                    uint64_t newTotal = newBusy + idle;
                    busyDelta = newBusy >= oldBusy ? newBusy - oldBusy : 0;
                    totalDelta = newTotal >= oldTotal ? newTotal - oldTotal : 0;
                }
                double percent = totalDelta ? 100.0 * (double)busyDelta / (double)totalDelta : 0.0;
                if (i == coresPerRow) [text appendString:@"\n     "];
                else if (i > 0) [text appendString:@"  "];
                NSString *coreLabel = efficiencyCoreCount > 0
                    ? (i < efficiencyCoreCount
                        ? [NSString stringWithFormat:@"E%u", i]
                        : [NSString stringWithFormat:@"P%u", i - efficiencyCoreCount])
                    : [NSString stringWithFormat:@"C%u", i];
                if (TMHUDDisplayOptions & 32ULL)
                    [text appendFormat:@"%@%3.0f%%", coreLabel, percent];
                else
                    [text appendFormat:@"%@%3.0f", coreLabel, percent];
            }
            [text appendString:@"\n"];
            if (_previousCPU) vm_deallocate(mach_task_self(), (vm_address_t)_previousCPU, (vm_size_t)_previousCount * sizeof(integer_t));
            _previousCPU = info;
            _previousCount = infoCount;
            _cpuCount = count;
        } else {
            [text appendString:@"CPU 数据暂不可用\n"];
            if (info) vm_deallocate(mach_task_self(), (vm_address_t)info, (vm_size_t)infoCount * sizeof(integer_t));
        }
    } else if (_previousCPU) {
        vm_deallocate(mach_task_self(), (vm_address_t)_previousCPU, (vm_size_t)_previousCount * sizeof(integer_t));
        _previousCPU = NULL;
        _previousCount = 0;
        _cpuCount = 0;
    }

    if (showRAM) {
        vm_statistics64_data_t vm = {0};
        mach_msg_type_number_t vmCount = HOST_VM_INFO64_COUNT;
        uint64_t physical = NSProcessInfo.processInfo.physicalMemory;
        if (host_statistics64(mach_host_self(), HOST_VM_INFO64, (host_info64_t)&vm, &vmCount) == KERN_SUCCESS) {
            uint64_t page = (uint64_t)vm_page_size;
            uint64_t reclaimable = (uint64_t)(vm.free_count + vm.speculative_count + vm.purgeable_count) * page;
            uint64_t used = physical > reclaimable ? physical - reclaimable : 0;
            [text appendFormat:@"RAM  %.2f / %.2f GB\n", (double)used / 1e9, (double)physical / 1e9];
        } else {
            [text appendString:@"RAM 数据暂不可用\n"];
        }
    }

    TMNetworkBytes network = TMGetNetworkBytes();
    uint64_t downRate = 0, upRate = 0;
    if (_networkBaselineReady) {
        if (network.inputBytes >= _previousInputBytes) downRate = network.inputBytes - _previousInputBytes;
        if (network.outputBytes >= _previousOutputBytes) upRate = network.outputBytes - _previousOutputBytes;
    }
    _previousInputBytes = network.inputBytes;
    _previousOutputBytes = network.outputBytes;
    _networkBaselineReady = YES;

    // Fixed-width network fields prevent changing rates/units from shifting FPS.
    NSString *downloadField = TMFixedWidthField([NSString stringWithFormat:@"↓ %@", TMFormatRate(downRate)], 12);
    if (TMHUDDisplayOptions & 4ULL) {
        [text appendString:downloadField];
    } else {
        NSString *uploadField = TMFixedWidthField([NSString stringWithFormat:@"↑ %@", TMFormatRate(upRate)], 12);
        [text appendFormat:@"%@  %@", downloadField, uploadField];
    }

    // FPS remains visible independently of CPU/RAM display options.
    {
        double fps = 0.0;
        dlopen("/System/Library/Frameworks/QuartzCore.framework/QuartzCore", RTLD_NOW);
        void *fpsSymbol = dlsym(RTLD_DEFAULT, "CARenderServerGetDirtyFrameCount");
        if (fpsSymbol) {
            CFIndex (*getDirtyFrameCount)(void *) = (CFIndex (*)(void *))fpsSymbol;
            CFIndex currentFrames = getDirtyFrameCount(NULL);
            if (_fpsBaselineReady) {
                CFIndex delta = currentFrames - _previousDirtyFrameCount;
                if (delta > 0) fps = (double)delta;
            }
            _previousDirtyFrameCount = currentFrames;
            _fpsBaselineReady = YES;
            double maxFPS = UIScreen.mainScreen.maximumFramesPerSecond;
            if (maxFPS > 0 && fps > maxFPS) fps = maxFPS;
        }
        [text appendFormat:@"   %2.0f", fps];
    }

    _readout.text = text;
}
- (void)dealloc {
    [_timer invalidate];
    if (_positionNotifyToken != NOTIFY_TOKEN_INVALID) notify_cancel(_positionNotifyToken);
    if ([_orientationObserver respondsToSelector:NSSelectorFromString(@"invalidate")])
        ((void (*)(id, SEL))objc_msgSend)(_orientationObserver, NSSelectorFromString(@"invalidate"));
    if (_previousCPU) vm_deallocate(mach_task_self(), (vm_address_t)_previousCPU, (vm_size_t)_previousCount * sizeof(integer_t));
}
@end

@interface TMHUDApplication : UIApplication
@end
@implementation TMHUDApplication
@end

@interface TMHUDDelegate : NSObject <UIApplicationDelegate>
@property(nonatomic,strong) UIWindow *window;
@end
@implementation TMHUDDelegate {
    id _hostingController;
}
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.window = [[TMHUDWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.rootViewController = [TMHUDController new];
    // The HUD is display-only: disable event delivery at the window level,
    // not merely its hitTest implementation, so underlying apps receive touches.
    self.window.userInteractionEnabled = NO;
    self.window.rootViewController.view.userInteractionEnabled = NO;
    [self.window setWindowLevel:10000010.0];
    [self.window setHidden:NO];
    Class hostClass = objc_getClass("SBSAccessibilityWindowHostingController");
    if (!hostClass) return NO;
    _hostingController = [[hostClass alloc] init];
    SEL contextSelector = NSSelectorFromString(@"_contextId");
    unsigned int contextID = ((unsigned int (*)(id, SEL))objc_msgSend)(self.window, contextSelector);
    double level = self.window.windowLevel;
    SEL selector = NSSelectorFromString(@"registerWindowWithContextID:atLevel:");
    if ([_hostingController respondsToSelector:selector]) {
        NSMethodSignature *sig = [_hostingController methodSignatureForSelector:selector];
        NSInvocation *inv = [NSInvocation invocationWithMethodSignature:sig];
        inv.target = _hostingController;
        inv.selector = selector;
        [inv setArgument:&contextID atIndex:2];
        [inv setArgument:&level atIndex:3];
        [inv invoke];
    }
    return YES;
}
@end

static void CallPrivateVoid(const char *name) {
    void *symbol = dlsym(RTLD_DEFAULT, name);
    if (symbol) ((void(*)(void))symbol)();
}

int TrollMonitorRunHUD(void) {
    @autoreleasepool {
        dlopen("/System/Library/PrivateFrameworks/GraphicsServices.framework/GraphicsServices", RTLD_NOW);
        dlopen("/System/Library/PrivateFrameworks/BackBoardServices.framework/BackBoardServices", RTLD_NOW);
        dlopen("/System/Library/PrivateFrameworks/SpringBoardServices.framework/SpringBoardServices", RTLD_NOW);
        [UIScreen initialize];
        CallPrivateVoid("GSInitialize");
        CallPrivateVoid("BKSDisplayServicesStart");
        CallPrivateVoid("UIApplicationInitialize");
        void (*instantiate)(Class) = (void(*)(Class))dlsym(RTLD_DEFAULT, "UIApplicationInstantiateSingleton");
        if (!instantiate) return 2;
        instantiate(TMHUDApplication.class);
        TMHUDDelegate *delegate = [TMHUDDelegate new];
        UIApplication *app = UIApplication.sharedApplication;
        [app setDelegate:delegate];
        if ([app respondsToSelector:NSSelectorFromString(@"_accessibilityInit")])
            [app performSelector:NSSelectorFromString(@"_accessibilityInit")];
        int token = 0;
        notify_register_dispatch(HUD_STOP_NOTIFICATION, &token, dispatch_get_main_queue(), ^(int t) {
            notify_cancel(t);
            if ([app respondsToSelector:NSSelectorFromString(@"terminateWithSuccess")])
                [app performSelector:NSSelectorFromString(@"terminateWithSuccess")];
        });
        if ([app respondsToSelector:NSSelectorFromString(@"__completeAndRunAsPlugin")])
            [app performSelector:NSSelectorFromString(@"__completeAndRunAsPlugin")];
        CFRunLoopRun();
        return 0;
    }
}
