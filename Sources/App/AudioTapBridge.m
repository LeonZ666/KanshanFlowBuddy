#import "AudioTapBridge.h"

BOOL KFBInstallAudioTapSafely(AVAudioNode *node,
                              AVAudioNodeBus bus,
                              AVAudioFrameCount bufferSize,
                              AVAudioFormat * _Nullable format,
                              AVAudioNodeTapBlock tapBlock,
                              NSError * _Nullable * _Nullable error) {
    @try {
        [node installTapOnBus:bus bufferSize:bufferSize format:format block:tapBlock];
        return YES;
    } @catch (NSException *exception) {
        if (error != NULL) {
            NSString *reason = exception.reason ?: exception.name ?: @"Audio tap installation failed";
            *error = [NSError errorWithDomain:@"com.kanshan.FlowBuddy.AudioTap"
                                         code:-1
                                     userInfo:@{
                                         NSLocalizedDescriptionKey: reason,
                                         @"NSExceptionName": exception.name ?: @"UnknownException"
                                     }];
        }
        return NO;
    }
}
