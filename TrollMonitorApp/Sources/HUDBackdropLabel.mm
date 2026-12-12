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
    BOOL _textBackgroundEnabled;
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
- (void)setTextBackgroundEnabled:(BOOL)enabled {
    if (_textBackgroundEnabled == enabled) return;
    _textBackgroundEnabled = enabled;
    [self setNeedsDisplay];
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
    [self setNeedsDisplay];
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
    [self setNeedsDisplay];
}

// Draw a restrained backing only beneath occupied text lines. The label may
// span the HUD width, but its unused area and the surrounding panel stay clear.
- (void)drawTextInRect:(CGRect)rect {
    CGContextRef context = UIGraphicsGetCurrentContext();
    if (_textBackgroundEnabled && context && self.font && self.text.length) {
        NSArray<NSString *> *lines = [self.text componentsSeparatedByString:@"\n"];
        CGFloat lineHeight = self.font.lineHeight;
        CGFloat y = rect.origin.y;
        NSDictionary *attributes = @{NSFontAttributeName: self.font};
        NSCharacterSet *whitespace = NSCharacterSet.whitespaceAndNewlineCharacterSet;
        for (NSString *line in lines) {
            NSUInteger length = line.length;
            NSUInteger index = 0;
            while (index < length) {
                // Skip spaces first: they must remain completely transparent.
                unichar character = [line characterAtIndex:index];
                if ([whitespace characterIsMember:character]) {
                    index++;
                    continue;
                }

                // Find one uninterrupted run of visible characters.
                NSUInteger start = index;
                while (index < length &&
                       ![whitespace characterIsMember:[line characterAtIndex:index]]) {
                    index++;
                }
                NSRange prefixRange = NSMakeRange(0, start);
                NSRange runRange = NSMakeRange(start, index - start);
                CGFloat xOffset = [[line substringWithRange:prefixRange] sizeWithAttributes:attributes].width;
                CGFloat runWidth = [[line substringWithRange:runRange] sizeWithAttributes:attributes].width;

                // Draw only beneath this text run; gaps between words and
                // trailing fixed-width padding are not included.
                CGRect backing = CGRectMake(rect.origin.x + xOffset - 2.0,
                                            y + MAX(0.0, (lineHeight - self.font.lineHeight) * 0.5),
                                            runWidth + 4.0,
                                            lineHeight + 2.0);
                CGContextSaveGState(context);
                CGContextSetAlpha(context, _isColorInvertEnabled ? 0.10 : 0.17);
                [[UIColor blackColor] setFill];
                UIBezierPath *path = [UIBezierPath bezierPathWithRoundedRect:backing cornerRadius:2.5];
                [path fill];
                CGContextRestoreGState(context);
            }
            y += lineHeight;
        }
    }
    [super drawTextInRect:rect];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    _backdropView.frame = self.bounds;
    _backdropTextLayer.frame = _backdropView.bounds;
    [self updateBackdropText];
}
@end
