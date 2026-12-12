#import "HUDBackdropLabel.h"
#import "HUDBackdropView.h"
#import <QuartzCore/QuartzCore.h>
#import <objc/message.h>

static id TMCreateBackdropFilter(NSString *name) {
    Class filterClass = NSClassFromString(@"CAFilter");
    SEL selector = NSSelectorFromString(@"filterWithName:");
    if (!filterClass || ![filterClass respondsToSelector:selector]) return nil;
    return ((id (*)(id, SEL, id))objc_msgSend)(filterClass, selector, name);
}

@implementation HUDBackdropLabel {
    BOOL _isColorInvertEnabled;
    HUDBackdropView *_backdropView;
    CATextLayer *_backdropTextLayer;
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    self = [super initWithCoder:coder];
    if (self) [self setupAppearance];
    return self;
}
- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) [self setupAppearance];
    return self;
}
- (void)setColorInvertEnabled:(BOOL)colorInvertEnabled {
    if (_isColorInvertEnabled == colorInvertEnabled && ((_backdropView != nil) == colorInvertEnabled)) return;
    _isColorInvertEnabled = colorInvertEnabled;
    [self setupAppearance];
}
- (void)setupAppearance {
    self.alpha = 1.0;
    self.textColor = _isColorInvertEnabled ? UIColor.clearColor : UIColor.whiteColor;
    if (_isColorInvertEnabled) {
        if (!_backdropView) {
            _backdropView = [[HUDBackdropView alloc] initWithFrame:self.bounds];
            _backdropView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
            _backdropView.userInteractionEnabled = NO;
            _backdropTextLayer = [CATextLayer layer];
            _backdropTextLayer.contentsScale = UIScreen.mainScreen.scale * 2.0;
            _backdropTextLayer.alignmentMode = kCAAlignmentLeft;
            _backdropTextLayer.wrapped = YES;
            _backdropTextLayer.foregroundColor = UIColor.whiteColor.CGColor;
            _backdropTextLayer.actions = @{@ "bounds":[NSNull null], @ "contents":[NSNull null], @ "position":[NSNull null]};
            _backdropView.layer.mask = _backdropTextLayer;

            NSMutableArray *filters = [NSMutableArray array];
            id blur = TMCreateBackdropFilter(@"gaussianBlur");
            id brightness = TMCreateBackdropFilter(@"colorBrightness");
            id contrast = TMCreateBackdropFilter(@"colorContrast");
            id saturation = TMCreateBackdropFilter(@"colorSaturate");
            id invert = TMCreateBackdropFilter(@"colorInvert");
            @try {
                if (blur) {
                    [blur setValue:@(50.0) forKey:@"inputRadius"];
                    [blur setValue:@YES forKey:@"inputNormalizeEdges"];
                    [filters addObject:blur];
                }
                if (brightness) {
                    [brightness setValue:@(-0.285) forKey:@"inputAmount"];
                    [filters addObject:brightness];
                }
                if (contrast) {
                    [contrast setValue:@(1000.0) forKey:@"inputAmount"];
                    [filters addObject:contrast];
                }
                if (saturation) {
                    [saturation setValue:@(0.0) forKey:@"inputAmount"];
                    [filters addObject:saturation];
                }
                if (invert) [filters addObject:invert];
            } @catch (NSException *exception) {
                // Keep the HUD visible even if an iOS release changes a private filter key.
                [filters removeAllObjects];
                id fallbackInvert = TMCreateBackdropFilter(@"colorInvert");
                if (fallbackInvert) [filters addObject:fallbackInvert];
            }
            if (filters.count) [_backdropView.layer setFilters:filters];
            [self addSubview:_backdropView];
            [self updateBackdropText];
        }
    } else if (_backdropView) {
        [_backdropView removeFromSuperview];
        _backdropView = nil;
        _backdropTextLayer = nil;
    }
    [self setNeedsLayout];
}
- (void)updateBackdropText {
    if (!_backdropTextLayer) return;
    NSString *value = self.text ?: @"";
    _backdropTextLayer.string = value;
    _backdropTextLayer.font = (__bridge CFTypeRef)self.font.fontName;
    _backdropTextLayer.fontSize = self.font.pointSize;
    _backdropTextLayer.contentsScale = UIScreen.mainScreen.scale * 2.0;
    _backdropTextLayer.foregroundColor = UIColor.whiteColor.CGColor;
    _backdropTextLayer.alignmentMode = kCAAlignmentLeft;
    _backdropTextLayer.wrapped = YES;
    [_backdropTextLayer setNeedsDisplay];
}
- (void)setText:(NSString *)text {
    [super setText:text];
    [self updateBackdropText];
}
- (void)setAttributedText:(NSAttributedString *)attributedText {
    [super setAttributedText:attributedText];
    if (_backdropTextLayer) {
        _backdropTextLayer.string = attributedText ?: self.text ?: @"";
        [self updateBackdropText];
    }
}
- (void)setFont:(UIFont *)font {
    [super setFont:font];
    [self updateBackdropText];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    _backdropView.frame = self.bounds;
    _backdropTextLayer.frame = _backdropView.bounds;
    [self updateBackdropText];
}
@end
