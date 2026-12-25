#import <AVFAudio/AVFAudio.h>

NS_ASSUME_NONNULL_BEGIN

/// AVFAudio raises Objective-C exceptions when the hardware stalls, for example while the Mac wakes. Swift cannot
/// catch those, and one that passes through Swift code leaves the app to crash later. These return an error instead.
@interface AudioGuard : NSObject
+ (BOOL)play:(AVAudioPlayerNode *)node error:(NSError **)error;
+ (BOOL)connect:(AVAudioNode *)node to:(AVAudioNode *)destination in:(AVAudioEngine *)engine
         format:(nullable AVAudioFormat *)format error:(NSError **)error;
@end

NS_ASSUME_NONNULL_END
