#import <UIKit/UIKit.h>
#import <spawn.h>
#import <notify.h>
#import <mach-o/dyld.h>
#import <limits.h>
#import <string.h>
#import "MonitorAppDelegate.h"
#import "MonitorHUD.h"

extern char **environ;
extern int posix_spawnattr_set_persona_np(const posix_spawnattr_t *, uid_t, uint32_t);
extern int posix_spawnattr_set_persona_uid_np(const posix_spawnattr_t *, uid_t);
extern int posix_spawnattr_set_persona_gid_np(const posix_spawnattr_t *, gid_t);
#define ROOT_PERSONA 99
#define PERSONA_OVERRIDE 1
#define HUD_STOP_NOTIFICATION "com.lostcontroled.trollmonitor.stop"
#define HUD_OPTIONS_NOTIFICATION "com.lostcontroled.trollmonitor.options"
static int TMOptionsNotifyToken = NOTIFY_TOKEN_INVALID;

static NSString *SpawnHUD(void) {
    char executable[PATH_MAX] = {0};
    uint32_t size = sizeof(executable);
    if (_NSGetExecutablePath(executable, &size) != 0) {
        return [NSString stringWithFormat:@"_NSGetExecutablePath: failed (buffer=%u)", size];
    }

    posix_spawnattr_t attr;
    int initRC = posix_spawnattr_init(&attr);
    if (initRC != 0) {
        return [NSString stringWithFormat:@"posix_spawnattr_init: %d (%s)", initRC, strerror(initRC)];
    }

    int personaRC = posix_spawnattr_set_persona_np(&attr, ROOT_PERSONA, PERSONA_OVERRIDE);
    int uidRC = posix_spawnattr_set_persona_uid_np(&attr, 0);
    int gidRC = posix_spawnattr_set_persona_gid_np(&attr, 0);
    int pgroupRC = posix_spawnattr_setpgroup(&attr, 0);
    int flagsRC = posix_spawnattr_setflags(&attr, POSIX_SPAWN_SETPGROUP);

    pid_t pid = 0;
    char *args[] = { executable, "-hud", NULL };
    int spawnRC = posix_spawn(&pid, executable, NULL, &attr, args, environ);
    int destroyRC = posix_spawnattr_destroy(&attr);

    return [NSString stringWithFormat:@"HUD 启动诊断\npersona: %d (%s)\npersona uid: %d (%s)\npersona gid: %d (%s)\nsetpgroup: %d (%s)\nsetflags: %d (%s)\nposix_spawn: %d (%s)\npid: %d\nattr_destroy: %d",
        personaRC, personaRC ? strerror(personaRC) : "OK",
        uidRC, uidRC ? strerror(uidRC) : "OK",
        gidRC, gidRC ? strerror(gidRC) : "OK",
        pgroupRC, pgroupRC ? strerror(pgroupRC) : "OK",
        flagsRC, flagsRC ? strerror(flagsRC) : "OK",
        spawnRC, spawnRC ? strerror(spawnRC) : "OK",
        pid, destroyRC];
}

int main(int argc, char *argv[]) {
    @autoreleasepool {
        if (argc > 1 && strcmp(argv[1], "-hud") == 0) return TrollMonitorRunHUD();
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(MonitorAppDelegate.class));
    }
}

@interface MonitorViewController : UIViewController
@end
@implementation MonitorViewController {
    UILabel *_status;
    UIButton *_toggle;
    UISwitch *_cpuSwitch;
    UISwitch *_ramSwitch;
    UISwitch *_touchSwitch;
    BOOL _enabled;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.systemBackgroundColor;
    self.title = @"TrollMonitor";
    UILabel *title = [UILabel new];
    title.text = @"CPU 核心占用 · 内存占用";
    title.font = [UIFont preferredFontForTextStyle:UIFontTextStyleTitle2];
    title.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:title];
    _status = [UILabel new];
    _status.text = @"悬浮监控未启动";
    _status.numberOfLines = 0;
    _status.textAlignment = NSTextAlignmentLeft;
    _status.font = [UIFont monospacedSystemFontOfSize:12 weight:UIFontWeightRegular];
    _status.lineBreakMode = NSLineBreakByCharWrapping;
    _status.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:_status];
    _toggle = [UIButton buttonWithType:UIButtonTypeSystem];
    [_toggle setTitle:@"启动悬浮监控" forState:UIControlStateNormal];
    _toggle.translatesAutoresizingMaskIntoConstraints = NO;
    [_toggle addTarget:self action:@selector(toggleHUD) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:_toggle];

    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    if ([defaults objectForKey:@"TMShowCPU"] == nil) [defaults setBool:YES forKey:@"TMShowCPU"];
    if ([defaults objectForKey:@"TMShowRAM"] == nil) [defaults setBool:YES forKey:@"TMShowRAM"];
    if (TMOptionsNotifyToken == NOTIFY_TOKEN_INVALID) notify_register_check(HUD_OPTIONS_NOTIFICATION, &TMOptionsNotifyToken);
    uint64_t initialOptions = ([defaults boolForKey:@"TMShowCPU"] ? 1ULL : 0ULL) | ([defaults boolForKey:@"TMShowRAM"] ? 2ULL : 0ULL) | ([defaults boolForKey:@"TMEnableHUDTouch"] ? 4ULL : 0ULL);
    notify_set_state(TMOptionsNotifyToken, initialOptions);

    UILabel *cpuLabel = [UILabel new];
    cpuLabel.text = @"显示 CPU 各核心占用";
    cpuLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:cpuLabel];
    _cpuSwitch = [UISwitch new];
    _cpuSwitch.on = [defaults boolForKey:@"TMShowCPU"];
    _cpuSwitch.translatesAutoresizingMaskIntoConstraints = NO;
    [_cpuSwitch addTarget:self action:@selector(displayOptionsChanged:) forControlEvents:UIControlEventValueChanged];
    [self.view addSubview:_cpuSwitch];

    UILabel *ramLabel = [UILabel new];
    ramLabel.text = @"显示内存占用";
    ramLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:ramLabel];
    _ramSwitch = [UISwitch new];
    _ramSwitch.on = [defaults boolForKey:@"TMShowRAM"];
    _ramSwitch.translatesAutoresizingMaskIntoConstraints = NO;
    [_ramSwitch addTarget:self action:@selector(displayOptionsChanged:) forControlEvents:UIControlEventValueChanged];
    [self.view addSubview:_ramSwitch];

    UILabel *touchLabel = [UILabel new];
    touchLabel.text = @"允许触摸调整悬浮窗位置";
    touchLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:touchLabel];
    _touchSwitch = [UISwitch new];
    _touchSwitch.on = [defaults boolForKey:@"TMEnableHUDTouch"];
    _touchSwitch.translatesAutoresizingMaskIntoConstraints = NO;
    [_touchSwitch addTarget:self action:@selector(displayOptionsChanged:) forControlEvents:UIControlEventValueChanged];
    [self.view addSubview:_touchSwitch];

    [NSLayoutConstraint activateConstraints:@[
        [title.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor constant:36],
        [title.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [_status.topAnchor constraintEqualToAnchor:title.bottomAnchor constant:18],
        [_status.leadingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.leadingAnchor constant:20],
        [_status.trailingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.trailingAnchor constant:-20],
        [cpuLabel.topAnchor constraintEqualToAnchor:_status.bottomAnchor constant:26],
        [cpuLabel.leadingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.leadingAnchor constant:24],
        [_cpuSwitch.centerYAnchor constraintEqualToAnchor:cpuLabel.centerYAnchor],
        [_cpuSwitch.trailingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.trailingAnchor constant:-24],
        [ramLabel.topAnchor constraintEqualToAnchor:cpuLabel.bottomAnchor constant:22],
        [ramLabel.leadingAnchor constraintEqualToAnchor:cpuLabel.leadingAnchor],
        [_ramSwitch.centerYAnchor constraintEqualToAnchor:ramLabel.centerYAnchor],
        [_ramSwitch.trailingAnchor constraintEqualToAnchor:_cpuSwitch.trailingAnchor],
        [touchLabel.topAnchor constraintEqualToAnchor:ramLabel.bottomAnchor constant:22],
        [touchLabel.leadingAnchor constraintEqualToAnchor:cpuLabel.leadingAnchor],
        [_touchSwitch.centerYAnchor constraintEqualToAnchor:touchLabel.centerYAnchor],
        [_touchSwitch.trailingAnchor constraintEqualToAnchor:_cpuSwitch.trailingAnchor],
        [_toggle.topAnchor constraintEqualToAnchor:touchLabel.bottomAnchor constant:32],
        [_toggle.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor]
    ]];
}
- (void)displayOptionsChanged:(UISwitch *)sender {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    [defaults setBool:_cpuSwitch.isOn forKey:@"TMShowCPU"];
    [defaults setBool:_ramSwitch.isOn forKey:@"TMShowRAM"];
    [defaults setBool:_touchSwitch.isOn forKey:@"TMEnableHUDTouch"];
    [defaults synchronize];
    uint64_t options = (_cpuSwitch.isOn ? 1ULL : 0ULL) | (_ramSwitch.isOn ? 2ULL : 0ULL) | (_touchSwitch.isOn ? 4ULL : 0ULL);
    if (TMOptionsNotifyToken == NOTIFY_TOKEN_INVALID) notify_register_check(HUD_OPTIONS_NOTIFICATION, &TMOptionsNotifyToken);
    notify_set_state(TMOptionsNotifyToken, options);
    notify_post(HUD_OPTIONS_NOTIFICATION);
}
- (void)toggleHUD {
    if (_enabled) {
        notify_post(HUD_STOP_NOTIFICATION);
        _enabled = NO;
        _status.text = @"已发送关闭指令";
        [_toggle setTitle:@"启动悬浮监控" forState:UIControlStateNormal];
    } else {
        NSString *diagnostic = SpawnHUD();
        _status.text = diagnostic;
        if ([diagnostic containsString:@"posix_spawn: 0 (OK)"]) {
            _enabled = YES;
            [_toggle setTitle:@"关闭悬浮监控" forState:UIControlStateNormal];
        } else {
            _enabled = NO;
            [_toggle setTitle:@"重新尝试启动" forState:UIControlStateNormal];
        }
    }
}
@end

@implementation MonitorAppDelegate
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.rootViewController = [MonitorViewController new];
    [self.window makeKeyAndVisible];
    return YES;
}
@end
