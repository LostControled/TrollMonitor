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
#define HUD_POSITION_NOTIFICATION "com.lostcontroled.trollmonitor.position"
static int TMPositionNotifyToken = NOTIFY_TOKEN_INVALID;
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
    UIButton *_cpuCard;
    UIButton *_ramCard;
    UIButton *_downloadCard;
    UIButton *_invertCard;
    UIButton *_upButton;
    UIButton *_downButton;
    UIButton *_leftButton;
    UIButton *_rightButton;
    BOOL _showCPU;
    BOOL _showRAM;
    BOOL _downloadOnly;
    BOOL _invertColors;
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
    if ([defaults objectForKey:@"TMDownloadOnly"] == nil) [defaults setBool:NO forKey:@"TMDownloadOnly"];
    if ([defaults objectForKey:@"TMInvertColors"] == nil) [defaults setBool:NO forKey:@"TMInvertColors"];
    uint64_t initialOptions = ([defaults boolForKey:@"TMShowCPU"] ? 1ULL : 0ULL) | ([defaults boolForKey:@"TMShowRAM"] ? 2ULL : 0ULL) | ([defaults boolForKey:@"TMDownloadOnly"] ? 4ULL : 0ULL) | ([defaults boolForKey:@"TMInvertColors"] ? 8ULL : 0ULL);
    notify_set_state(TMOptionsNotifyToken, initialOptions);

    _showCPU = [defaults boolForKey:@"TMShowCPU"];
    _showRAM = [defaults boolForKey:@"TMShowRAM"];
    _downloadOnly = [defaults boolForKey:@"TMDownloadOnly"];
    _invertColors = [defaults boolForKey:@"TMInvertColors"];

    _cpuCard = [self optionCardWithTitle:@"显示 CPU 各核心占用" enabled:_showCPU];
    _ramCard = [self optionCardWithTitle:@"显示内存占用" enabled:_showRAM];
    _downloadCard = [self optionCardWithTitle:@"网速仅显示下载" enabled:_downloadOnly];
    _invertCard = [self optionCardWithTitle:@"实时反色（跟随屏幕背景）" enabled:_invertColors];
    [_invertCard addTarget:self action:@selector(toggleInvertColors) forControlEvents:UIControlEventTouchUpInside];
    [_cpuCard addTarget:self action:@selector(toggleCPU) forControlEvents:UIControlEventTouchUpInside];
    [_ramCard addTarget:self action:@selector(toggleRAM) forControlEvents:UIControlEventTouchUpInside];
    [_downloadCard addTarget:self action:@selector(toggleDownload) forControlEvents:UIControlEventTouchUpInside];

    UIStackView *cards = [[UIStackView alloc] initWithArrangedSubviews:@[_cpuCard, _ramCard, _downloadCard, _invertCard]];
    UILabel *positionTitle = [UILabel new];
    positionTitle.text = @"悬浮窗位置";
    positionTitle.font = [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline];
    positionTitle.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:positionTitle];
    _upButton = [self directionButton:@"↑" action:@selector(moveUp)];
    _downButton = [self directionButton:@"↓" action:@selector(moveDown)];
    _leftButton = [self directionButton:@"←" action:@selector(moveLeft)];
    _rightButton = [self directionButton:@"→" action:@selector(moveRight)];
    UIStackView *horizontal = [[UIStackView alloc] initWithArrangedSubviews:@[_leftButton, _downButton, _rightButton]];
    horizontal.axis = UILayoutConstraintAxisHorizontal;
    horizontal.spacing = 12;
    horizontal.distribution = UIStackViewDistributionFillEqually;
    horizontal.translatesAutoresizingMaskIntoConstraints = NO;
    UIStackView *directionPad = [[UIStackView alloc] initWithArrangedSubviews:@[_upButton, horizontal]];
    directionPad.axis = UILayoutConstraintAxisVertical;
    directionPad.spacing = 8;
    directionPad.alignment = UIStackViewAlignmentCenter;
    directionPad.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:directionPad];
    cards.axis = UILayoutConstraintAxisVertical;
    cards.spacing = 12;
    cards.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:cards];

    [NSLayoutConstraint activateConstraints:@[
        [title.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor constant:36],
        [title.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [_status.topAnchor constraintEqualToAnchor:title.bottomAnchor constant:18],
        [_status.leadingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.leadingAnchor constant:20],
        [_status.trailingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.trailingAnchor constant:-20],
        [cards.topAnchor constraintEqualToAnchor:_status.bottomAnchor constant:26],
        [cards.leadingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.leadingAnchor constant:20],
        [cards.trailingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.trailingAnchor constant:-20],
        [_cpuCard.heightAnchor constraintEqualToConstant:64],
        [_ramCard.heightAnchor constraintEqualToConstant:64],
        [_downloadCard.heightAnchor constraintEqualToConstant:64],
        [_invertCard.heightAnchor constraintEqualToConstant:64],
        [positionTitle.topAnchor constraintEqualToAnchor:cards.bottomAnchor constant:24],
        [positionTitle.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [directionPad.topAnchor constraintEqualToAnchor:positionTitle.bottomAnchor constant:10],
        [horizontal.widthAnchor constraintEqualToConstant:180],
        [_upButton.widthAnchor constraintEqualToConstant:52],
        [_upButton.heightAnchor constraintEqualToConstant:44],
        [_downButton.widthAnchor constraintEqualToConstant:52],
        [_downButton.heightAnchor constraintEqualToConstant:44],
        [_leftButton.heightAnchor constraintEqualToConstant:44],
        [_rightButton.heightAnchor constraintEqualToConstant:44],
        [_toggle.topAnchor constraintEqualToAnchor:directionPad.bottomAnchor constant:24],
        [_toggle.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor]
    ]];
}
- (UIButton *)optionCardWithTitle:(NSString *)title enabled:(BOOL)enabled {
    UIButton *card = [UIButton buttonWithType:UIButtonTypeSystem];
    card.translatesAutoresizingMaskIntoConstraints = NO;
    card.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
    card.contentEdgeInsets = UIEdgeInsetsMake(10, 16, 10, 16);
    card.layer.cornerRadius = 12.0;
    card.layer.borderWidth = 0.5;
    card.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.16].CGColor;
    card.titleLabel.numberOfLines = 2;
    card.titleLabel.textAlignment = NSTextAlignmentLeft;
    [self updateOptionCard:card title:title enabled:enabled];
    return card;
}
- (void)updateOptionCard:(UIButton *)card title:(NSString *)title enabled:(BOOL)enabled {
    NSString *state = enabled ? @"ON" : @"OFF";
    NSString *value = [NSString stringWithFormat:@"%@\n%@", title, state];
    NSMutableAttributedString *text = [[NSMutableAttributedString alloc] initWithString:value attributes:@{
        NSFontAttributeName: [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold],
        NSForegroundColorAttributeName: UIColor.whiteColor
    }];
    [text addAttributes:@{
        NSFontAttributeName: [UIFont monospacedSystemFontOfSize:11 weight:UIFontWeightMedium],
        NSForegroundColorAttributeName: [UIColor colorWithWhite:1.0 alpha:0.78]
    } range:NSMakeRange(title.length + 1, state.length)];
    NSMutableParagraphStyle *paragraph = [NSMutableParagraphStyle new];
    paragraph.lineSpacing = 3;
    [text addAttribute:NSParagraphStyleAttributeName value:paragraph range:NSMakeRange(0, text.length)];
    [card setAttributedTitle:text forState:UIControlStateNormal];
    card.backgroundColor = enabled
        ? [UIColor colorWithRed:22.0/255.0 green:160.0/255.0 blue:133.0/255.0 alpha:1.0]
        : [UIColor colorWithWhite:0.45 alpha:0.16];
}
- (void)publishDisplayOptions {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    [defaults setBool:_showCPU forKey:@"TMShowCPU"];
    [defaults setBool:_showRAM forKey:@"TMShowRAM"];
    [defaults setBool:_downloadOnly forKey:@"TMDownloadOnly"];
    [defaults setBool:_invertColors forKey:@"TMInvertColors"];
    [defaults synchronize];
    uint64_t options = (_showCPU ? 1ULL : 0ULL) | (_showRAM ? 2ULL : 0ULL) | (_downloadOnly ? 4ULL : 0ULL) | (_invertColors ? 8ULL : 0ULL);
    if (TMOptionsNotifyToken == NOTIFY_TOKEN_INVALID) notify_register_check(HUD_OPTIONS_NOTIFICATION, &TMOptionsNotifyToken);
    notify_set_state(TMOptionsNotifyToken, options);
    notify_post(HUD_OPTIONS_NOTIFICATION);
    [self updateOptionCard:_cpuCard title:@"显示 CPU 各核心占用" enabled:_showCPU];
    [self updateOptionCard:_ramCard title:@"显示内存占用" enabled:_showRAM];
    [self updateOptionCard:_downloadCard title:@"网速仅显示下载" enabled:_downloadOnly];
    [self updateOptionCard:_invertCard title:@"实时反色（跟随屏幕背景）" enabled:_invertColors];
    // Keep the invert card state synchronized with persisted settings.
    for (UIView *view in _downloadCard.superview.subviews) { (void)view; }
}
- (void)toggleCPU { _showCPU = !_showCPU; [self publishDisplayOptions]; }
- (void)toggleRAM { _showRAM = !_showRAM; [self publishDisplayOptions]; }
- (void)toggleDownload { _downloadOnly = !_downloadOnly; [self publishDisplayOptions]; }
- (void)toggleInvertColors { _invertColors = !_invertColors; [self publishDisplayOptions]; }
- (UIButton *)directionButton:(NSString *)title action:(SEL)action {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    [button setTitle:title forState:UIControlStateNormal];
    button.titleLabel.font = [UIFont systemFontOfSize:22 weight:UIFontWeightSemibold];
    button.backgroundColor = [UIColor secondarySystemBackgroundColor];
    button.layer.cornerRadius = 10;
    button.translatesAutoresizingMaskIntoConstraints = NO;
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return button;
}
- (void)moveHUD:(uint64_t)direction {
    if (TMPositionNotifyToken == NOTIFY_TOKEN_INVALID) notify_register_check(HUD_POSITION_NOTIFICATION, &TMPositionNotifyToken);
    notify_set_state(TMPositionNotifyToken, direction);
    notify_post(HUD_POSITION_NOTIFICATION);
}
- (void)moveUp { [self moveHUD:1]; }
- (void)moveDown { [self moveHUD:2]; }
- (void)moveLeft { [self moveHUD:3]; }
- (void)moveRight { [self moveHUD:4]; }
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
