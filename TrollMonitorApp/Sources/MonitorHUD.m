#import "MonitorHUD.h"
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

#define HUD_STOP_NOTIFICATION "com.lostcontroled.trollmonitor.stop"
#define HUD_OPTIONS_NOTIFICATION "com.lostcontroled.trollmonitor.options"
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
    if (bytesPerSecond < 1024) return [NSString stringWithFormat:@"%llu B/s", bytesPerSecond];
    if (bytesPerSecond < 1024 * 1024) return [NSString stringWithFormat:@"%.0f KB/s", (double)bytesPerSecond / 1024.0];
    return [NSString stringWithFormat:@"%.2f MB/s", (double)bytesPerSecond / (1024.0 * 1024.0)];
}

@interface TMHUDWindow : UIWindow
@end
@implementation TMHUDWindow
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIViewController *controller = self.rootViewController;
    UIView *panel = [controller valueForKey:@"_panel"];
    if (TMHUDOptionsNotifyToken == NOTIFY_TOKEN_INVALID) notify_register_check("com.lostcontroled.trollmonitor.options", &TMHUDOptionsNotifyToken);
    uint64_t options = TMHUDDisplayOptions;
    notify_get_state(TMHUDOptionsNotifyToken, &options);
    TMHUDDisplayOptions = options;
    if (!(options & 4ULL)) return nil;
    if (!panel || panel.hidden || panel.alpha < 0.01 || !panel.userInteractionEnabled) return nil;
    CGPoint panelPoint = [panel convertPoint:point fromView:self];
    if (![panel pointInside:panelPoint withEvent:event]) return nil;
    return [panel hitTest:panelPoint withEvent:event];
}
- (BOOL)_isSystemWindow { return YES; }
- (BOOL)_isWindowServerHostingManaged { return NO; }
- (BOOL)_ignoresHitTest { return NO; }
- (BOOL)_isSecure { return YES; }
- (BOOL)_shouldCreateContextAsSecure { return YES; }
@end

@interface TMHUDController : UIViewController
@end
@implementation TMHUDController {
    UILabel *_readout;
    NSTimer *_timer;
    natural_t _cpuCount;
    processor_info_array_t _previousCPU;
    mach_msg_type_number_t _previousCount;
    id _orientationObserver;
    UIView *_panel;
    NSLayoutConstraint *_panelTopConstraint;
    NSLayoutConstraint *_panelCenterXConstraint;
    BOOL _positionInitialized;
    BOOL _isFocused;
    UIInterfaceOrientation _orientation;
    NSTimeInterval _orientationDuration;
    uint64_t _previousInputBytes;
    uint64_t _previousOutputBytes;
    BOOL _networkBaselineReady;
    CFIndex _previousDirtyFrameCount;
    BOOL _fpsBaselineReady;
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
    if (_panelTopConstraint && _panelCenterXConstraint) {
        NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
        if ([defaults objectForKey:@"TrollMonitorHUDPositionX"] && [defaults objectForKey:@"TrollMonitorHUDPositionY"]) {
            CGFloat x = MIN(1.0, MAX(0.0, [defaults doubleForKey:@"TrollMonitorHUDPositionX"]));
            CGFloat y = MIN(1.0, MAX(0.09, [defaults doubleForKey:@"TrollMonitorHUDPositionY"]));
            _panelCenterXConstraint.constant = (x - 0.5) * CGRectGetWidth(bounds);
            _panelTopConstraint.constant = y * CGRectGetHeight(bounds);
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
    _panel = [UIView new];
    _panel.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.68];
    _panel.opaque = NO;
    _panel.layer.cornerRadius = 9.0;
    _panel.layer.borderWidth = 0.5;
    _panel.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.22].CGColor;
    _panel.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:_panel];
    _readout = [UILabel new];
    _readout.numberOfLines = 0;
    _readout.textAlignment = NSTextAlignmentLeft;
    _readout.textColor = UIColor.whiteColor;
    _readout.font = [UIFont monospacedSystemFontOfSize:13 weight:UIFontWeightSemibold];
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

    _panelCenterXConstraint = [_panel.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor constant:0];
    _panelTopConstraint = [_panel.topAnchor constraintEqualToAnchor:self.view.topAnchor constant:92];
    [NSLayoutConstraint activateConstraints:@[
        _panelCenterXConstraint,
        _panelTopConstraint,
        [_panel.widthAnchor constraintLessThanOrEqualToAnchor:self.view.widthAnchor constant:-24],
        [_readout.leadingAnchor constraintEqualToAnchor:_panel.leadingAnchor constant:11],
        [_readout.trailingAnchor constraintEqualToAnchor:_panel.trailingAnchor constant:-11],
        [_readout.topAnchor constraintEqualToAnchor:_panel.topAnchor constant:8],
        [_readout.bottomAnchor constraintEqualToAnchor:_panel.bottomAnchor constant:-8]
    ]];

    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    if ([defaults objectForKey:@"TrollMonitorHUDPositionX"] && [defaults objectForKey:@"TrollMonitorHUDPositionY"]) {
        CGFloat x = [defaults doubleForKey:@"TrollMonitorHUDPositionX"];
        CGFloat y = [defaults doubleForKey:@"TrollMonitorHUDPositionY"];
        _panelCenterXConstraint.constant = (MIN(1.0, MAX(0.0, x)) - 0.5) * CGRectGetWidth(self.view.bounds);
        _panelTopConstraint.constant = MIN(1.0, MAX(0.09, y)) * CGRectGetHeight(self.view.bounds);
    }
    _positionInitialized = YES;

    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(handlePanelTap:)];
    [_panel addGestureRecognizer:tap];
    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handlePanelPan:)];
    [_panel addGestureRecognizer:pan];
    [self startOrientationObserver];
    [self applyOrientation:_orientation duration:0];
    [self updateReadout];
    _timer = [NSTimer scheduledTimerWithTimeInterval:1.0 target:self selector:@selector(updateReadout) userInfo:nil repeats:YES];
}
- (void)handlePanelTap:(UITapGestureRecognizer *)tap {
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(blurPanel) object:nil];
    _isFocused = YES;
    [UIView animateWithDuration:0.18 animations:^{
        self->_panel.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.84];
        self->_panel.transform = CGAffineTransformMakeScale(1.04, 1.04);
    }];
    [self performSelector:@selector(blurPanel) withObject:nil afterDelay:3.0];
}

- (void)blurPanel {
    _isFocused = NO;
    [UIView animateWithDuration:0.25 animations:^{
        self->_panel.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.68];
        self->_panel.transform = CGAffineTransformIdentity;
    }];
}

- (void)handlePanelPan:(UIPanGestureRecognizer *)pan {
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(blurPanel) object:nil];

    CGPoint translation = [pan translationInView:self.view];
    CGFloat width = CGRectGetWidth(self.view.bounds);
    CGFloat height = CGRectGetHeight(self.view.bounds);
    CGFloat panelWidth = CGRectGetWidth(_panel.bounds);
    CGFloat panelHeight = CGRectGetHeight(_panel.bounds);
    CGFloat centerX = width * 0.5 + _panelCenterXConstraint.constant + translation.x;
    CGFloat top = _panelTopConstraint.constant + translation.y;
    centerX = MIN(width - panelWidth * 0.5, MAX(panelWidth * 0.5, centerX));
    top = MIN(height - panelHeight, MAX(0.09 * height, top));
    _panelCenterXConstraint.constant = centerX - width * 0.5;
    _panelTopConstraint.constant = top;
    [pan setTranslation:CGPointZero inView:self.view];

    if (pan.state == UIGestureRecognizerStateEnded || pan.state == UIGestureRecognizerStateCancelled) {
        NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
        [defaults setDouble:(width > 0 ? centerX / width : 0.5) forKey:@"TrollMonitorHUDPositionX"];
        [defaults setDouble:(height > 0 ? top / height : 0.09) forKey:@"TrollMonitorHUDPositionY"];
        [defaults synchronize];
        [self performSelector:@selector(blurPanel) withObject:nil afterDelay:3.0];
    }
}

- (void)updateReadout {
    if (TMHUDOptionsNotifyToken == NOTIFY_TOKEN_INVALID) notify_register_check(HUD_OPTIONS_NOTIFICATION, &TMHUDOptionsNotifyToken);
    uint64_t receivedOptions = TMHUDDisplayOptions;
    if (notify_get_state(TMHUDOptionsNotifyToken, &receivedOptions) == NOTIFY_STATUS_OK) TMHUDDisplayOptions = receivedOptions;
    BOOL showCPU = (TMHUDDisplayOptions & 1ULL) != 0;
    BOOL showRAM = (TMHUDDisplayOptions & 2ULL) != 0;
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
                [text appendFormat:@"C%u %02.0f%%", i, percent];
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

    [text appendFormat:@"↓%@  ↑%@", TMFormatRate(downRate), TMFormatRate(upRate)];

    // TrollSpeed-style compact mode: with both system metrics hidden, show network only.
    if (showCPU || showRAM) {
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
        [text appendFormat:@"   %2.0f FPS", fps];
    } else {
        _fpsBaselineReady = NO;
    }

    _readout.text = text;
}
- (void)dealloc {
    [_timer invalidate];
    if ([_orientationObserver respondsToSelector:NSSelectorFromString(@"invalidate")])
        ((void (*)(id, SEL))objc_msgSend)(_orientationObserver, NSSelectorFromString(@"invalidate"));
    if (_previousCPU) vm_deallocate(mach_task_self(), (vm_address_t)_previousCPU, (vm_size_t)_previousCount * sizeof(integer_t));
    [super dealloc];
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
    [self.window setWindowLevel:10000010.0];
    [self.window setHidden:NO];
    [self.window makeKeyAndVisible];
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
