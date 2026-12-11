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

    return [NSString stringWithFormat:
        @"HUD 启动诊断\n"
         "persona: %d (%s)\n"
         "persona uid: %d (%s)\n"
         "persona gid: %d (%s)\n"
         "setpgroup: %d (%s)\n"
         "setflags: %d (%s)\n"
         "posix_spawn: %d (%s)\n"
         "pid: %d\n"
         "attr_destroy: %d",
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
    [NSLayoutConstraint activateConstraints:@[
        [title.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor constant:48],
        [title.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [_status.topAnchor constraintEqualToAnchor:title.bottomAnchor constant:24],
        [_status.leadingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.leadingAnchor constant:20],
        [_status.trailingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.trailingAnchor constant:-20],
        [_toggle.topAnchor constraintEqualToAnchor:_status.bottomAnchor constant:28],
        [_toggle.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor]
    ]];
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
