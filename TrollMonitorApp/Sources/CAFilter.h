#ifndef CAFILTER_H
#define CAFILTER_H
#import <QuartzCore/QuartzCore.h>
NS_ASSUME_NONNULL_BEGIN
@interface CAFilter : NSObject <NSCopying, NSMutableCopying>
+ (nullable CAFilter *)filterWithName:(nonnull NSString *)name;
@end
CA_EXTERN NSString * const kCAFilterColorSaturate;
CA_EXTERN NSString * const kCAFilterColorBrightness;
CA_EXTERN NSString * const kCAFilterColorContrast;
CA_EXTERN NSString * const kCAFilterColorInvert;
CA_EXTERN NSString * const kCAFilterGaussianBlur;
NS_ASSUME_NONNULL_END
#endif
