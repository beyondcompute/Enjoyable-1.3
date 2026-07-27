//
//  NJOutputKeyPress.m
//  Enjoy
//
//  Created by Sam McCall on 5/05/09.
//

#import "NJOutputKeyPress.h"

#import "NJKeyInputField.h"

#include <Carbon/Carbon.h>
    // Only used for kVK_... codes.

// Synthetic key events created with CGEventCreateKeyboardEvent carry no
// modifier flags, so a controller button mapped to Shift/Ctrl/Alt/Cmd
// would not actually modify other synthesized keys in many
// applications. We track how many mapped keys are currently holding
// each modifier and stamp the resulting flags onto every event we post.
// The count (rather than a plain bitmask) keeps things correct when two
// different buttons are both bound to the same modifier.
enum { kModifierCount = 5 };
static const CGEventFlags kModifierFlags[kModifierCount] = {
    kCGEventFlagMaskShift,
    kCGEventFlagMaskControl,
    kCGEventFlagMaskAlternate,
    kCGEventFlagMaskCommand,
    kCGEventFlagMaskSecondaryFn,
};
static NSInteger s_modifierHoldCounts[kModifierCount];

static NSInteger ModifierIndexForKeyCode(CGKeyCode keyCode) {
    switch (keyCode) {
        case kVK_Shift:
        case kVK_RightShift:
            return 0;
        case kVK_Control:
        case kVK_RightControl:
            return 1;
        case kVK_Option:
        case kVK_RightOption:
            return 2;
        case kVK_Command:
        case kVK_RightCommand:
            return 3;
        case kVK_Function:
            return 4;
        default:
            return -1;
    }
}

@implementation NJOutputKeyPress

+ (CGEventFlags)heldModifierFlags {
    CGEventFlags flags = 0;
    for (NSInteger i = 0; i < kModifierCount; ++i)
        if (s_modifierHoldCounts[i] > 0)
            flags |= kModifierFlags[i];
    return flags;
}

+ (NSString *)serializationCode {
    return @"key press";
}

- (NSDictionary *)serialize {
    return _keyCode != NJKeyInputFieldEmpty
        ? @{ @"type": self.class.serializationCode, @"key": @(_keyCode) }
        : nil;
}

+ (NJOutput *)outputWithSerialization:(NSDictionary *)serialization {
    NJOutputKeyPress *output = [[NJOutputKeyPress alloc] init];
    output.keyCode = [serialization[@"key"] shortValue];
    return output;
}

- (void)trigger {
    if (_keyCode == NJKeyInputFieldEmpty)
        return;
    NSInteger mod = ModifierIndexForKeyCode(_keyCode);
    if (mod >= 0)
        s_modifierHoldCounts[mod]++;
    CGEventRef keyDown = CGEventCreateKeyboardEvent(NULL, _keyCode, YES);
    CGEventSetFlags(keyDown, [NJOutputKeyPress heldModifierFlags]);
    CGEventPost(kCGHIDEventTap, keyDown);
    CFRelease(keyDown);
}

- (void)untrigger {
    if (_keyCode == NJKeyInputFieldEmpty)
        return;
    NSInteger mod = ModifierIndexForKeyCode(_keyCode);
    if (mod >= 0 && s_modifierHoldCounts[mod] > 0)
        s_modifierHoldCounts[mod]--;
    CGEventRef keyUp = CGEventCreateKeyboardEvent(NULL, _keyCode, NO);
    CGEventSetFlags(keyUp, [NJOutputKeyPress heldModifierFlags]);
    CGEventPost(kCGHIDEventTap, keyUp);
    CFRelease(keyUp);
}

@end
