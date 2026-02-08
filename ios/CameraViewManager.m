#import "CameraViewManager.h"
#import "CameraTelemetryModule.h"
#import <React/RCTBridge.h>
#import <React/RCTUIManager.h>

@implementation CameraViewManager

RCT_EXPORT_MODULE(CameraView)

- (UIView *)view {
    CameraTelemetryModule *cameraModule = [self.bridge moduleForClass:[CameraTelemetryModule class]];
    return cameraModule.previewView ?: [[UIView alloc] init];
}

RCT_EXPORT_VIEW_PROPERTY(onLayout, RCTBubblingEvent)

@end
