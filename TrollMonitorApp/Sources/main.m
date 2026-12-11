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

static int SpawnHUD(void) {
    char executable[PATH_MAX] = {0};
    uint32_t size = sizeof(executable);
    if (_NSGetExecutablePath(executable, &size) != 0) return -1;
    posix_spawnattr_t attr;
    posix_spawnattr_init(&attr);
    posix_spawnattr_set_persona_np(&attr, ROOT_PERSONA, PERSONA_OVERRIDE);
    posix_spawnattr_set_persona_uid_np(&attr, 0);
    posix_spawnattr_set_persona_gid_np(&attr, 0);
    posix_spawnattr_setpgroup(&attr, 0);
    posix_spawnattr_setflags(&attr, POSIX_SPAWN_SETPGROUP);
    pid_t pid = 0;
    char *args[] = { executable, "-hud", NULL };
    int rc = posix_spawn(&pid, executable, NULL, &attr, args, environ);
    posix_spawnattr_destroy(&attr);
    // Do not wait: the HUD process must outlive the launch request.
    return rc;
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
        [_status.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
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
        int rc = SpawnHUD();
        if (rc == 0) {
            _enabled = YES;
            _status.text = @"已请求启动；需在设备上验证系统 HUD 权限";
            [_toggle setTitle:@"关闭悬浮监控" forState:UIControlStateNormal];
        } else {
            _status.text = [NSString stringWithFormat:@"启动失败：%d", rc];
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
