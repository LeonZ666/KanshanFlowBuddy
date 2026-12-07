#import <AVFoundation/AVFoundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Installs an audio tap on `node` inside an Objective-C `@try/@catch` block so
/// any `NSException` thrown by AVFoundation hardware format validation is
/// converted into a safe `BOOL` / `NSError` return instead of unwinding Swift.
BOOL KFBInstallAudioTapSafely(AVAudioNode *node,
                              AVAudioNodeBus bus,
                              AVAudioFrameCount bufferSize,
                              AVAudioFormat * _Nullable format,
                              AVAudioNodeTapBlock tapBlock,
                              NSError * _Nullable * _Nullable error);

NS_ASSUME_NONNULL_END
