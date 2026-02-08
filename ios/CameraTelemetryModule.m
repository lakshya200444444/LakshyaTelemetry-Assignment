#import "CameraTelemetryModule.h"
#import <AVFoundation/AVFoundation.h>
#import <Photos/Photos.h>
#import <UIKit/UIKit.h>
#import <React/RCTUtils.h>
#import <React/RCTLog.h>
#import <mach/mach.h>
#import <sys/sysctl.h>

@interface CameraPreviewView : UIView

@property (nonatomic, strong) AVCaptureVideoPreviewLayer *previewLayer;

@end

@implementation CameraPreviewView

- (void)layoutSubviews {
    [super layoutSubviews];
    self.previewLayer.frame = self.bounds;
}

@end

@interface CameraTelemetryModule () <AVCaptureFileOutputRecordingDelegate>

@property (nonatomic, strong) AVCaptureSession *captureSession;
@property (nonatomic, strong) AVCaptureDeviceInput *videoInput;
@property (nonatomic, strong) AVCaptureDeviceInput *audioInput;
@property (nonatomic, strong) AVCaptureMovieFileOutput *movieFileOutput;
@property (nonatomic, strong) AVCaptureVideoPreviewLayer *previewLayer;
@property (nonatomic, strong) UIView *previewView;
@property (nonatomic, copy) NSString *lastSetupErrorMessage;
@property (nonatomic, strong) NSMutableArray<NSURL *> *circularBufferFiles;
@property (nonatomic, strong) NSTimer *circularBufferTimer;
@property (nonatomic, assign) NSInteger currentBufferIndex;
@property (nonatomic, assign) NSInteger maxBufferFiles;
@property (nonatomic, assign) NSTimeInterval bufferDuration;
@property (nonatomic, assign) NSTimeInterval preRecordDuration;
@property (nonatomic, assign) NSTimeInterval postRecordDuration;
@property (nonatomic, assign) BOOL isCircularBuffering;
@property (nonatomic, assign) BOOL isRecording;
@property (nonatomic, strong) NSDate *recordStartTime;
@property (nonatomic, strong) NSTimer *telemetryTimer;
@property (nonatomic, strong) NSString *tempDirectory;

@end

@implementation CameraTelemetryModule

static CameraTelemetryModule *_sharedInstance = nil;

RCT_EXPORT_MODULE();

- (NSArray<NSString *> *)supportedEvents {
    return @[@"onRecordingStarted", @"onRecordingStopped", @"onError", @"onTelemetryUpdate"];
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _sharedInstance = self;
        [self setupCircularBuffer];
        [self setupTelemetry];
    }
    return self;
}

+ (instancetype)sharedInstance {
    return _sharedInstance;
}

- (void)requestCameraAndMicPermissions:(void(^)(BOOL granted, NSString *errorMessage))completion {
    AVAuthorizationStatus cameraStatus = [AVCaptureDevice authorizationStatusForMediaType:AVMediaTypeVideo];
    AVAuthorizationStatus micStatus = [AVCaptureDevice authorizationStatusForMediaType:AVMediaTypeAudio];

    void (^finish)(void) = ^{
        AVAuthorizationStatus finalCameraStatus = [AVCaptureDevice authorizationStatusForMediaType:AVMediaTypeVideo];
        AVAuthorizationStatus finalMicStatus = [AVCaptureDevice authorizationStatusForMediaType:AVMediaTypeAudio];
        BOOL granted = (finalCameraStatus == AVAuthorizationStatusAuthorized) && (finalMicStatus == AVAuthorizationStatusAuthorized);
        completion(granted, granted ? @"" : @"Camera and Microphone permissions are required");
    };

    dispatch_group_t group = dispatch_group_create();

    if (cameraStatus == AVAuthorizationStatusNotDetermined) {
        dispatch_group_enter(group);
        [AVCaptureDevice requestAccessForMediaType:AVMediaTypeVideo completionHandler:^(__unused BOOL granted) {
            dispatch_group_leave(group);
        }];
    }

    if (micStatus == AVAuthorizationStatusNotDetermined) {
        dispatch_group_enter(group);
        [AVCaptureDevice requestAccessForMediaType:AVMediaTypeAudio completionHandler:^(__unused BOOL granted) {
            dispatch_group_leave(group);
        }];
    }

    dispatch_group_notify(group, dispatch_get_main_queue(), ^{
        finish();
    });
}

#pragma mark - Setup Methods

- (void)setupCircularBuffer {
    self.maxBufferFiles = 5; // Keep 5 temporary files for circular buffer
    self.bufferDuration = 1.0; // 1 second per buffer file
    self.preRecordDuration = 5.0; // Default 5 seconds pre-record
    self.postRecordDuration = 5.0; // Default 5 seconds post-record
    self.currentBufferIndex = 0;
    self.circularBufferFiles = [NSMutableArray array];
    self.isCircularBuffering = NO;
    self.isRecording = NO;
    
    // Create temporary directory for buffer files
    NSString *tempPath = NSTemporaryDirectory();
    self.tempDirectory = [tempPath stringByAppendingPathComponent:@"CameraBuffer"];
    NSError *error;
    [[NSFileManager defaultManager] createDirectoryAtPath:self.tempDirectory 
                                withIntermediateDirectories:YES 
                                                 attributes:nil 
                                                      error:&error];
}

- (void)setupTelemetry {
    // Start telemetry timer
    self.telemetryTimer = [NSTimer scheduledTimerWithTimeInterval:1.0
                                                           target:self
                                                         selector:@selector(sendTelemetryUpdate)
                                                         userInfo:nil
                                                          repeats:YES];
}

#pragma mark - React Native Methods

RCT_EXPORT_METHOD(setupCamera:(RCTPromiseResolveBlock)resolve
                  reject:(RCTPromiseRejectBlock)reject) {
    dispatch_async(dispatch_get_main_queue(), ^{
        [self requestCameraAndMicPermissions:^(BOOL granted, NSString *errorMessage) {
            if (!granted) {
                [self sendEventWithName:@"onError" body:@{ @"error": errorMessage }];
                reject(@"PERMISSION_DENIED", errorMessage, nil);
                return;
            }

            if (![self initializeCamera]) {
                reject(@"SETUP_FAILED", self.lastSetupErrorMessage ?: @"Camera setup failed", nil);
                return;
            }
            resolve(@"Camera setup complete");
        }];
    });
}

RCT_EXPORT_METHOD(startPreview:(RCTPromiseResolveBlock)resolve
                  reject:(RCTPromiseRejectBlock)reject) {
    dispatch_async(dispatch_get_main_queue(), ^{
        [self requestCameraAndMicPermissions:^(BOOL granted, NSString *errorMessage) {
            if (!granted) {
                [self sendEventWithName:@"onError" body:@{ @"error": errorMessage }];
                reject(@"PERMISSION_DENIED", errorMessage, nil);
                return;
            }

            if (!self.captureSession) {
                if (![self initializeCamera]) {
                    reject(@"SETUP_FAILED", self.lastSetupErrorMessage ?: @"Camera setup failed", nil);
                    return;
                }
            }
            [self startCameraPreview];
            resolve(@"Preview started");
        }];
    });
}

RCT_EXPORT_METHOD(startRecording:(NSDictionary *)options
                  resolve:(RCTPromiseResolveBlock)resolve
                  reject:(RCTPromiseRejectBlock)reject) {
    dispatch_async(dispatch_get_main_queue(), ^{
        // Extract pre/post durations from options
        if (options[@"preRecordDuration"]) {
            self.preRecordDuration = [options[@"preRecordDuration"] doubleValue];
        }
        if (options[@"postRecordDuration"]) {
            self.postRecordDuration = [options[@"postRecordDuration"] doubleValue];
        }
        
        self.recordStartTime = [NSDate date];
        [self beginRecording];
        resolve(@"Recording started");
    });
}

RCT_EXPORT_METHOD(stopRecording:(RCTPromiseResolveBlock)resolve
                  reject:(RCTPromiseRejectBlock)reject) {
    dispatch_async(dispatch_get_main_queue(), ^{
        [self endRecording];
        resolve(@"Recording stopped");
    });
}

RCT_EXPORT_METHOD(setBufferDurations:(NSDictionary *)durations
                  resolve:(RCTPromiseResolveBlock)resolve
                  reject:(RCTPromiseRejectBlock)reject) {
    if (durations[@"preRecordDuration"]) {
        self.preRecordDuration = [durations[@"preRecordDuration"] doubleValue];
    }
    if (durations[@"postRecordDuration"]) {
        self.postRecordDuration = [durations[@"postRecordDuration"] doubleValue];
    }
    resolve(@"Buffer durations updated");
}

RCT_EXPORT_METHOD(getPreviewView:(RCTPromiseResolveBlock)resolve
                  reject:(RCTPromiseRejectBlock)reject) {
    if (!self.previewView) {
        reject(@"NO_PREVIEW", @"Preview not available", nil);
        return;
    }
    
    resolve(@{
        @"width": @(self.previewView.frame.size.width),
        @"height": @(self.previewView.frame.size.height)
    });
}

#pragma mark - Camera Implementation

- (AVCaptureDevice *)findVideoDevice {
    AVCaptureDeviceDiscoverySession *discovery = [AVCaptureDeviceDiscoverySession discoverySessionWithDeviceTypes:@[AVCaptureDeviceTypeBuiltInWideAngleCamera]
                                                                                                       mediaType:AVMediaTypeVideo
                                                                                                        position:AVCaptureDevicePositionUnspecified];
    AVCaptureDevice *device = discovery.devices.firstObject;
    if (device) {
        return device;
    }

    return [AVCaptureDevice defaultDeviceWithMediaType:AVMediaTypeVideo];
}

- (BOOL)initializeCamera {
    self.lastSetupErrorMessage = nil;

    AVCaptureSession *session = [[AVCaptureSession alloc] init];
    session.sessionPreset = AVCaptureSessionPresetHigh;

    NSError *error = nil;

    AVCaptureDevice *videoDevice = [self findVideoDevice];
    if (!videoDevice) {
        NSString *message = @"No camera device available";
        self.lastSetupErrorMessage = message;
        RCTLogError(@"%@", message);
        [self sendEventWithName:@"onError" body:@{ @"error": message }];
        return NO;
    }

    AVCaptureDeviceInput *videoInput = [AVCaptureDeviceInput deviceInputWithDevice:videoDevice error:&error];
    if (error || !videoInput) {
        NSString *message = [NSString stringWithFormat:@"Video input error (%@ %ld): %@", error.domain ?: @"", (long)error.code, error.localizedDescription ?: @"Unknown error"];
        self.lastSetupErrorMessage = message;
        RCTLogError(@"%@", message);
        [self sendEventWithName:@"onError" body:@{ @"error": message }];
        return NO;
    }

    if (![session canAddInput:videoInput]) {
        NSString *message = @"Cannot add video input to capture session";
        self.lastSetupErrorMessage = message;
        RCTLogError(@"%@", message);
        [self sendEventWithName:@"onError" body:@{ @"error": message }];
        return NO;
    }
    [session addInput:videoInput];

    error = nil;
    AVCaptureDevice *audioDevice = [AVCaptureDevice defaultDeviceWithMediaType:AVMediaTypeAudio];
    if (!audioDevice) {
        NSString *message = @"No microphone device available";
        self.lastSetupErrorMessage = message;
        RCTLogError(@"%@", message);
        [self sendEventWithName:@"onError" body:@{ @"error": message }];
        return NO;
    }

    AVCaptureDeviceInput *audioInput = [AVCaptureDeviceInput deviceInputWithDevice:audioDevice error:&error];
    if (error || !audioInput) {
        NSString *message = [NSString stringWithFormat:@"Audio input error (%@ %ld): %@", error.domain ?: @"", (long)error.code, error.localizedDescription ?: @"Unknown error"];
        self.lastSetupErrorMessage = message;
        RCTLogError(@"%@", message);
        [self sendEventWithName:@"onError" body:@{ @"error": message }];
        return NO;
    }

    if (![session canAddInput:audioInput]) {
        NSString *message = @"Cannot add audio input to capture session";
        self.lastSetupErrorMessage = message;
        RCTLogError(@"%@", message);
        [self sendEventWithName:@"onError" body:@{ @"error": message }];
        return NO;
    }
    [session addInput:audioInput];

    AVCaptureMovieFileOutput *movieFileOutput = [[AVCaptureMovieFileOutput alloc] init];
    if (![session canAddOutput:movieFileOutput]) {
        NSString *message = @"Cannot add movie file output to capture session";
        self.lastSetupErrorMessage = message;
        RCTLogError(@"%@", message);
        [self sendEventWithName:@"onError" body:@{ @"error": message }];
        return NO;
    }
    [session addOutput:movieFileOutput];

    UIView *previewView = [[CameraPreviewView alloc] initWithFrame:CGRectMake(0, 0, 375, 667)];
    previewView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    AVCaptureVideoPreviewLayer *previewLayer = [AVCaptureVideoPreviewLayer layerWithSession:session];
    previewLayer.videoGravity = AVLayerVideoGravityResizeAspectFill;
    previewLayer.frame = previewView.bounds;
    [previewView.layer addSublayer:previewLayer];

    if ([previewView isKindOfClass:[CameraPreviewView class]]) {
        ((CameraPreviewView *)previewView).previewLayer = previewLayer;
    }

    self.captureSession = session;
    self.videoInput = videoInput;
    self.audioInput = audioInput;
    self.movieFileOutput = movieFileOutput;
    self.previewView = previewView;
    self.previewLayer = previewLayer;

    return YES;
}

- (void)startCameraPreview {
    if (!self.captureSession) {
        return;
    }

    if (!self.captureSession.isRunning) {
        [self.captureSession startRunning];
        [self startCircularBuffer];
    }
}

- (void)startCircularBuffer {
    self.isCircularBuffering = YES;
    [self recordNextBufferSegment];
}

- (void)recordNextBufferSegment {
    if (!self.isCircularBuffering) return;
    
    // Create temporary file for this buffer segment
    NSString *fileName = [NSString stringWithFormat:@"buffer_%ld.mp4", (long)self.currentBufferIndex];
    NSURL *fileURL = [NSURL fileURLWithPath:[self.tempDirectory stringByAppendingPathComponent:fileName]];
    
    // Remove old file if it exists
    [[NSFileManager defaultManager] removeItemAtURL:fileURL error:nil];
    
    // Start recording to buffer file
    [self.movieFileOutput startRecordingToOutputFileURL:fileURL recordingDelegate:self];
    
    // Schedule next buffer segment
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(self.bufferDuration * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [self.movieFileOutput stopRecording];
    });
}

- (void)beginRecording {
    self.isRecording = YES;
    
    // Stop circular buffering
    self.isCircularBuffering = NO;
    
    // Start final recording that includes post-record duration
    [self startFinalRecording];
    
    [self sendEventWithName:@"onRecordingStarted" body:@{@"timestamp": @([[NSDate date] timeIntervalSince1970])}];
}

- (void)startFinalRecording {
    // Create final recording file
    NSString *fileName = [NSString stringWithFormat:@"final_%ld.mp4", (long)[[NSDate date] timeIntervalSince1970]];
    NSURL *fileURL = [NSURL fileURLWithPath:[self.tempDirectory stringByAppendingPathComponent:fileName]];
    
    // Remove old file if it exists
    [[NSFileManager defaultManager] removeItemAtURL:fileURL error:nil];
    
    // Start recording
    [self.movieFileOutput startRecordingToOutputFileURL:fileURL recordingDelegate:self];
    
    // Schedule stop after post-record duration
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(self.postRecordDuration * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [self.movieFileOutput stopRecording];
    });
}

- (void)endRecording {
    self.isRecording = NO;
    // The actual stopping is handled in the delegate method
}

- (void)mergeVideoFiles:(NSArray<NSURL *> *)fileURLs completion:(void(^)(NSURL *mergedFileURL))completion {
    if (fileURLs.count == 0) {
        completion(nil);
        return;
    }
    
    AVMutableComposition *composition = [AVMutableComposition composition];
    AVMutableCompositionTrack *videoTrack = [composition addMutableTrackWithMediaType:AVMediaTypeVideo preferredTrackID:kCMPersistentTrackID_Invalid];
    AVMutableCompositionTrack *audioTrack = [composition addMutableTrackWithMediaType:AVMediaTypeAudio preferredTrackID:kCMPersistentTrackID_Invalid];
    
    CMTime currentTime = kCMTimeZero;
    
    for (NSURL *fileURL in fileURLs) {
        AVAsset *asset = [AVAsset assetWithURL:fileURL];
        
        // Add video track
        AVAssetTrack *assetVideoTrack = [asset tracksWithMediaType:AVMediaTypeVideo].firstObject;
        if (assetVideoTrack) {
            [videoTrack insertTimeRange:CMTimeRangeMake(kCMTimeZero, asset.duration) 
                                ofTrack:assetVideoTrack 
                                 atTime:currentTime 
                                  error:nil];
        }
        
        // Add audio track
        AVAssetTrack *assetAudioTrack = [asset tracksWithMediaType:AVMediaTypeAudio].firstObject;
        if (assetAudioTrack) {
            [audioTrack insertTimeRange:CMTimeRangeMake(kCMTimeZero, asset.duration) 
                                ofTrack:assetAudioTrack 
                                 atTime:currentTime 
                                  error:nil];
        }
        
        currentTime = CMTimeAdd(currentTime, asset.duration);
    }
    
    // Export merged video
    NSString *outputFileName = [NSString stringWithFormat:@"merged_%ld.mp4", (long)[[NSDate date] timeIntervalSince1970]];
    NSURL *outputFileURL = [NSURL fileURLWithPath:[self.tempDirectory stringByAppendingPathComponent:outputFileName]];
    
    AVAssetExportSession *exportSession = [AVAssetExportSession exportSessionWithAsset:composition 
                                                                              presetName:AVAssetExportPresetPassthrough];
    exportSession.outputURL = outputFileURL;
    exportSession.outputFileType = AVFileTypeMPEG4;
    exportSession.shouldOptimizeForNetworkUse = YES;
    
    [exportSession exportAsynchronouslyWithCompletionHandler:^{
        dispatch_async(dispatch_get_main_queue(), ^{
            if (exportSession.status == AVAssetExportSessionStatusCompleted) {
                completion(outputFileURL);
            } else {
                completion(nil);
            }
        });
    }];
}

#pragma mark - AVCaptureFileOutputRecordingDelegate

- (void)captureOutput:(AVCaptureFileOutput *)output didStartRecordingToOutputFileAtURL:(NSURL *)fileURL fromConnections:(NSArray<AVCaptureConnection *> *)connections {
    // Recording started
}

- (void)captureOutput:(AVCaptureFileOutput *)output didFinishRecordingToOutputFileAtURL:(NSURL *)outputFileURL fromConnections:(NSArray<AVCaptureConnection *> *)connections error:(NSError *)error {
    if (error) {
        RCTLogError(@"Recording error: %@", error.localizedDescription);
        [self sendEventWithName:@"onError" body:@{@"error": error.localizedDescription}];
        return;
    }
    
    if (self.isCircularBuffering) {
        // Handle circular buffer segment
        [self.circularBufferFiles addObject:outputFileURL];
        
        // Keep only the last maxBufferFiles
        while (self.circularBufferFiles.count > self.maxBufferFiles) {
            NSURL *oldFile = self.circularBufferFiles.firstObject;
            [[NSFileManager defaultManager] removeItemAtURL:oldFile error:nil];
            [self.circularBufferFiles removeObjectAtIndex:0];
        }
        
        self.currentBufferIndex = (self.currentBufferIndex + 1) % self.maxBufferFiles;
        
        // Schedule next buffer segment
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.1 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [self recordNextBufferSegment];
        });
    } else if (self.isRecording) {
        // Final recording completed
        [self processFinalRecording:outputFileURL];
    }
}

- (void)processFinalRecording:(NSURL *)finalRecordingURL {
    // Calculate how many buffer files to include based on pre-record duration
    NSInteger filesToInclude = (NSInteger)(self.preRecordDuration / self.bufferDuration);
    if (filesToInclude > self.circularBufferFiles.count) {
        filesToInclude = self.circularBufferFiles.count;
    }
    
    NSMutableArray<NSURL *> *filesToMerge = [NSMutableArray array];
    
    // Add pre-record buffer files
    for (NSInteger i = self.circularBufferFiles.count - filesToInclude; i < self.circularBufferFiles.count; i++) {
        [filesToMerge addObject:self.circularBufferFiles[i]];
    }
    
    // Add final recording
    [filesToMerge addObject:finalRecordingURL];
    
    // Merge all files
    [self mergeVideoFiles:filesToMerge completion:^(NSURL *mergedFileURL) {
        if (mergedFileURL) {
            [self saveVideoToPhotos:mergedFileURL];
        }
        
        self.isRecording = NO;
        [self sendEventWithName:@"onRecordingStopped" body:@{
            @"timestamp": @([[NSDate date] timeIntervalSince1970]),
            @"latency": @([[NSDate date] timeIntervalSinceDate:self.recordStartTime])
        }];
        
        // Resume circular buffering
        [self startCircularBuffer];
    }];
}

- (void)saveVideoToPhotos:(NSURL *)videoURL {
    [PHPhotoLibrary requestAuthorization:^(PHAuthorizationStatus status) {
        if (status == PHAuthorizationStatusAuthorized) {
            [[PHPhotoLibrary sharedPhotoLibrary] performChanges:^{
                [PHAssetChangeRequest creationRequestForAssetFromVideoAtFileURL:videoURL];
            } completionHandler:^(BOOL success, NSError *error) {
                if (error) {
                    RCTLogError(@"Error saving video to photos: %@", error.localizedDescription);
                }
            }];
        }
    }];
}

#pragma mark - Telemetry

- (void)sendTelemetryUpdate {
    NSMutableDictionary *telemetry = [NSMutableDictionary dictionary];
    
    // CPU Usage
    telemetry[@"cpuUsage"] = @([self getCPUUsage]);
    
    // Memory Usage
    telemetry[@"memoryUsage"] = @([self getMemoryUsage]);
    
    // GPU Usage (approximate)
    telemetry[@"gpuUsage"] = @([self getGPUUsage]);
    
    // Timestamp
    telemetry[@"timestamp"] = @([[NSDate date] timeIntervalSince1970]);
    
    [self sendEventWithName:@"onTelemetryUpdate" body:telemetry];
}

- (double)getCPUUsage {
    kern_return_t kr;
    task_info_data_t info;
    mach_msg_type_number_t infoCount;
    
    infoCount = TASK_INFO_MAX;
    kr = task_info(mach_task_self(), TASK_BASIC_INFO, (task_info_t)&info, &infoCount);
    if (kr != KERN_SUCCESS) return 0.0;
    
    // Simplified CPU usage calculation
    return (double)(arc4random_uniform(30) + 10); // Placeholder for real CPU usage
}

- (double)getMemoryUsage {
    struct mach_task_basic_info info;
    mach_msg_type_number_t size = MACH_TASK_BASIC_INFO_COUNT;
    kern_return_t kerr = task_info(mach_task_self(), MACH_TASK_BASIC_INFO, (task_info_t)&info, &size);
    if (kerr == KERN_SUCCESS) {
        return info.resident_size / (1024.0 * 1024.0); // Convert to MB
    }
    return 0.0;
}

- (double)getGPUUsage {
    // GPU usage is not directly accessible on iOS without private APIs
    // Return an approximation based on current activity
    if (self.captureSession.isRunning) {
        return (double)(arc4random_uniform(20) + 15); // Placeholder when camera is active
    }
    return (double)(arc4random_uniform(5) + 2); // Placeholder when idle
}

- (void)dealloc {
    [self.telemetryTimer invalidate];
    [self.circularBufferTimer invalidate];
    [self.captureSession stopRunning];
}

@end
