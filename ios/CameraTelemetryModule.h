#import <React/RCTBridgeModule.h>
#import <React/RCTEventEmitter.h>
 #import <UIKit/UIKit.h>

@interface CameraTelemetryModule : RCTEventEmitter <RCTBridgeModule>

@property (nonatomic, strong, readonly) UIView *previewView;

+ (instancetype)sharedInstance;

@end
