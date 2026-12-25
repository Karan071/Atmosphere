#import "AudioGuard.h"

@implementation AudioGuard

+ (BOOL)failed:(NSException *)exception error:(NSError **)error {
    if (error) {
        *error = [NSError errorWithDomain:@"AudioGuard" code:1 userInfo:@{
            NSLocalizedDescriptionKey: @"The audio device did not respond. Try again in a moment.",
            NSDebugDescriptionErrorKey: exception.reason ?: exception.name,
        }];
    }
    return NO;
}

+ (BOOL)play:(AVAudioPlayerNode *)node error:(NSError **)error {
    @try {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
        [node play];
#pragma clang diagnostic pop
        return YES;
    } @catch (NSException *exception) {
        return [self failed:exception error:error];
    }
}

+ (BOOL)connect:(AVAudioNode *)node to:(AVAudioNode *)destination in:(AVAudioEngine *)engine
         format:(AVAudioFormat *)format error:(NSError **)error {
    @try {
        [engine connect:node to:destination format:format];
        return YES;
    } @catch (NSException *exception) {
        return [self failed:exception error:error];
    }
}

@end
