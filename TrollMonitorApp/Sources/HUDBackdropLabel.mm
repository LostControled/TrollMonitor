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
    _isColorInvertEnabled = colorInvertEnabled;
    [self setupAppearance];
}
- (void)setupAppearance {
    self.alpha = 0.85;
    self.textColor = _isColorInvertEnabled ? UIColor.clearColor : UIColor.whiteColor;
    if (_isColorInvertEnabled) {
        if (!_backdropView) {
            _backdropView = [[HUDBackdropView alloc] initWithFrame:self.bounds];
            _backdropView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
            id blurFilter = TMCreateBackdropFilter(@"gaussianBlur");
            [blurFilter setValue:@(50.0) forKey:@"inputRadius"];
            [blurFilter setValue:@YES forKey:@"inputNormalizeEdges"];
            id contrastFilter = TMCreateBackdropFilter(@"colorContrast");
            [contrastFilter setValue:@(1000.0) forKey:@"inputAmount"];
            id brightnessFilter = TMCreateBackdropFilter(@"colorBrightness");
            [brightnessFilter setValue:@(-0.285) forKey:@"inputAmount"];
            id saturateFilter = TMCreateBackdropFilter(@"colorSaturate");
            [saturateFilter setValue:@(0.0) forKey:@"inputAmount"];
            id colorInvertFilter = TMCreateBackdropFilter(@"colorInvert");
            [_backdropView.layer setFilters:@[blurFilter, brightnessFilter, contrastFilter, saturateFilter, colorInvertFilter]];
            _backdropTextLayer = [CATextLayer layer];
            _backdropTextLayer.contentsScale = self.layer.contentsScale * 1.2;
            _backdropTextLayer.actions = @{@"bounds":[NSNull null], @"contents":[NSNull null], @"position":[NSNull null]};
            _backdropView.layer.mask = _backdropTextLayer;
            [self addSubview:_backdropView];
        }
    } else if (_backdropView) {
        [_backdropView removeFromSuperview];
        _backdropView = nil;
        _backdropTextLayer = nil;
    }
}
- (void)layoutSublayersOfLayer:(CALayer *)layer {
    if (layer == self.layer && _backdropTextLayer) [_backdropTextLayer setFrame:self.layer.bounds];
}
- (void)setAttributedText:(NSAttributedString *)attributedText {
    [super setAttributedText:attributedText];
    [_backdropTextLayer setString:attributedText];
}
@end
