//
//  NJInputController.m
//  Enjoyable
//

#import "NJInputController.h"
#import "NSRunningApplication+NJPossibleNames.h"
#import "NSProcessInfo+Debugging.h"
#import "NSMutableArray+MoveObject.h"
#import "NJMapping.h"
#import "NJDevice.h"
#import "NJInput.h"
#import "NJOutput.h"
#import "NJEvents.h"

#import <CoreVideo/CoreVideo.h>
#import <ApplicationServices/ApplicationServices.h>

@interface NJInputController ()

- (void)updateContinuousOutputs;

@end

static CVReturn _updateDL(CVDisplayLinkRef displayLink,
                          const CVTimeStamp *inNow,
                          const CVTimeStamp *inOutputTime,
                          CVOptionFlags flagsIn,
                          CVOptionFlags *flagsOut,
                          void *ctxManager) {
    NJInputController *manager = (__bridge NJInputController *)ctxManager;
    [manager performSelectorOnMainThread:@selector(updateContinuousOutputs)
                              withObject:nil
                           waitUntilDone:NO];
    return kCVReturnSuccess;
}

@implementation NJInputController {
    NJHIDManager *_HIDManager;
    NSMutableArray *_continousOutputs;
    NSMutableArray *_devices;
    NSMutableArray *_mappings;
    NJMapping *_manualMapping;
    CVDisplayLinkRef _displayLink;
    // Maps input UID -> the output it has currently triggered. Releases
    // must untrigger this exact object; looking the output up in the
    // current mapping again is wrong whenever the mapping (or the
    // binding) changed while the input was held down.
    NSMutableDictionary *_activeOutputs;
}

#define NSSTR(e) ((NSString *)CFSTR(e))

- (id)init {
    self = [super init];
    if (self) {
        _devices = [[NSMutableArray alloc] initWithCapacity:16];
        _continousOutputs = [[NSMutableArray alloc] initWithCapacity:32];
        _activeOutputs = [[NSMutableDictionary alloc] initWithCapacity:32];

        CVReturn cvErr = CVDisplayLinkCreateWithActiveCGDisplays(&_displayLink);
        if (cvErr) {
            NSError *error = [NSError errorWithDomain:NSCocoaErrorDomain
                                                 code:cvErr
                                             userInfo:nil];
            [self.delegate inputController:self didError:error];
            NSLog(@"DisplayLink failed creation with error: %@", error);
            _displayLink = NULL;
        }
        CVDisplayLinkSetOutputCallback(_displayLink, _updateDL, (__bridge void *)self);
        
        _HIDManager = [[NJHIDManager alloc] initWithCriteria:@[
                       @{ NSSTR(kIOHIDDeviceUsagePageKey) : @(kHIDPage_GenericDesktop),
                       NSSTR(kIOHIDDeviceUsageKey) : @(kHIDUsage_GD_Joystick) },
                       @{ NSSTR(kIOHIDDeviceUsagePageKey) : @(kHIDPage_GenericDesktop),
                       NSSTR(kIOHIDDeviceUsageKey) : @(kHIDUsage_GD_GamePad) },
                       @{ NSSTR(kIOHIDDeviceUsagePageKey) : @(kHIDPage_GenericDesktop),
                       NSSTR(kIOHIDDeviceUsageKey) : @(kHIDUsage_GD_MultiAxisController) }
                       ]
                                                    delegate:self];

        _mappings = [[NSMutableArray alloc] init];
        _currentMapping = [[NJMapping alloc] initWithName:
                           NSLocalizedString(@"(default)", @"default name for first the mapping")];
        _manualMapping = _currentMapping;
        [_mappings addObject:_currentMapping];

        // The HID manager uses 5-10ms per second doing basically
        // nothing if a noisy device is plugged in (the % of that
        // spent in input_callback is negligible, so it's not
        // something we can make faster). I don't really think that's
        // acceptable, CPU/power wise. So if simulation is disabled
        // and the window is closed, just switch off the HID manager
        // entirely. This probably also has some marginal benefits for
        // compatibility with other applications that want exclusive
        // grabs.
        [NSNotificationCenter.defaultCenter
            addObserver:self
            selector:@selector(stopHidIfDisabled:)
            name:NSApplicationDidResignActiveNotification
            object:nil];
        [NSNotificationCenter.defaultCenter
            addObserver:self
            selector:@selector(becameActive:)
            name:NSApplicationDidBecomeActiveNotification
            object:nil];
        [NSNotificationCenter.defaultCenter
            addObserver:self
            selector:@selector(willTerminate:)
            name:NSApplicationWillTerminateNotification
            object:nil];
    }
    return self;
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
    if (_displayLink) {
        CVDisplayLinkStop(_displayLink);
        CVDisplayLinkRelease(_displayLink);
    }
}

- (void)addRunningOutput:(NJOutput *)output {
    // Axis events will trigger every small movement, don't keep
    // re-adding them or they trigger multiple times each time.
    if (![_continousOutputs containsObject:output]) {
        [_continousOutputs addObject:output];
    }
    if (_displayLink && !CVDisplayLinkIsRunning(_displayLink)) {
        CVDisplayLinkStart(_displayLink);
    }
}

- (void)runOutputForValue:(IOHIDValueRef)value {
    IOHIDElementRef elt = value ? IOHIDValueGetElement(value) : NULL;
    IOHIDDeviceRef device = elt ? IOHIDElementGetDevice(elt) : NULL;
    NJDevice *dev = [self findDeviceByRef:device];
    NJInput *mainInput = [dev inputForEvent:value];
    [mainInput notifyEvent:value];
    NSArray *children = mainInput.children ? mainInput.children : mainInput ? @[mainInput] : @[];
    for (NJInput *subInput in children) {
        NSString *uid = subInput.uid;
        NJOutput *output = _activeOutputs[uid];
        if (!output)
            output = self.currentMapping[subInput];
        output.magnitude = subInput.magnitude;
        output.running = subInput.active;
        if (output.running) {
            _activeOutputs[uid] = output;
        } else {
            [_activeOutputs removeObjectForKey:uid];
        }
        if ((output.running || output.magnitude != 0) && output.isContinuous) {
            [self addRunningOutput:output];
        }
    }
}

- (void)untriggerActiveOutputs {
    for (NJOutput *output in _activeOutputs.allValues) {
        output.magnitude = 0;
        output.running = NO;
    }
    [_activeOutputs removeAllObjects];
}

- (void)untriggerActiveOutputsForDevice:(NJDevice *)device {
    NSString *prefix = [device.uid stringByAppendingString:@"~"];
    for (NSString *uid in _activeOutputs.allKeys) {
        if ([uid hasPrefix:prefix]) {
            NJOutput *output = _activeOutputs[uid];
            output.magnitude = 0;
            output.running = NO;
            [_activeOutputs removeObjectForKey:uid];
        }
    }
}

- (void)showOutputForValue:(IOHIDValueRef)value {
    IOHIDElementRef elt = value ? IOHIDValueGetElement(value) : NULL;
    IOHIDDeviceRef device = elt ? IOHIDElementGetDevice(elt) : NULL;
    NJDevice *dev = [self findDeviceByRef:device];
    NJInput *handler = [dev handlerForEvent:value];
    if (!handler) {
        return;
    }
    
    [self.delegate inputController:self didInput:handler];
}

- (void)HIDManager:(NJHIDManager *)manager valueChanged:(IOHIDValueRef)value {
    if (self.simulatingEvents && !NSApplication.sharedApplication.isActive) {
        [self runOutputForValue:value];
    } else {
        [self showOutputForValue:value];
    }
}

- (void)addDevice:(NJDevice *)device {
    BOOL available;
    do {
        available = YES;
        for (NJDevice *used in _devices) {
            if ([used isEqual:device]) {
                device.index += 1;
                available = NO;
            }
        }
    } while (!available);
    
    [_devices addObject:device];
}

- (void)HIDManager:(NJHIDManager *)manager deviceAdded:(IOHIDDeviceRef)device {
    NJDevice *match = [[NJDevice alloc] initWithDevice:device];
    [self addDevice:match];
    // uid is vendor:product:index, so a device that reports a different
    // product ID (a gamepad booted into another mode) gets a different uid
    // and none of its saved bindings apply. Log what we actually saw, so
    // that's diagnosable without reading the preferences plist by hand.
    NSLog(@"Added device %@ (uid %@, serial %@, location %@).",
          match.name,
          match.uid,
          IOHIDDeviceGetProperty(device, CFSTR(kIOHIDSerialNumberKey)),
          IOHIDDeviceGetProperty(device, CFSTR(kIOHIDLocationIDKey)));
    [self.delegate inputController:self didAddDevice:match];
}

- (NJDevice *)findDeviceByRef:(IOHIDDeviceRef)device {
    for (NJDevice *dev in _devices) {
        if (dev.device == device)  {
            return dev;
        }
    }
    return nil;
}

- (void)HIDManager:(NJHIDManager *)manager deviceRemoved:(IOHIDDeviceRef)device {
    NJDevice *match = [self findDeviceByRef:device];
    if (match) {
        [self untriggerActiveOutputsForDevice:match];
        NSInteger idx = [_devices indexOfObjectIdenticalTo:match];
        [_devices removeObjectAtIndex:idx];
        [self.delegate inputController:self didRemoveDeviceAtIndex:idx];
    }
}

- (void)updateContinuousOutputs {
    self.mouseLoc = [NSEvent mouseLocation];
    for (NJOutput *output in [_continousOutputs copy]) {
        if (![output update:self]) {
            [_continousOutputs removeObject:output];
        }
    }
    if (!_continousOutputs.count && _displayLink) {
        CVDisplayLinkStop(_displayLink);
    }
}

- (void)HIDManager:(NJHIDManager *)manager didError:(NSError *)error {
    // A failed start leaves no manager to stop, so HIDManagerDidStop: — the
    // only other place _devices is emptied — never runs. The stale NJDevices
    // hold dead IOHIDDeviceRefs that deviceRemoved: can no longer match, so
    // they linger and push the next real connection's index (and therefore
    // its uid) up by one, orphaning its bindings. Tear down through the same
    // path a clean stop takes, so the device list view stays in sync.
    [self HIDManagerDidStop:manager];
    [self.delegate inputController:self didError:error];
    self.simulatingEvents = NO;
    if (_displayLink) {
        CVDisplayLinkStop(_displayLink);
    }
}

- (void)HIDManagerDidStart:(NJHIDManager *)manager {
    [self.delegate inputControllerDidStartHID:self];
}

- (void)HIDManagerDidStop:(NJHIDManager *)manager {
    [self untriggerActiveOutputs];
    [_devices removeAllObjects];
    if (_displayLink) {
        CVDisplayLinkStop(_displayLink);
    }
    [self.delegate inputControllerDidStopHID:self];
}

- (void)startHid {
    [_HIDManager start];
}

- (void)becameActive:(NSNotification *)notification {
    // While the application is active, events are routed to the UI
    // instead of the outputs, so anything still triggered would never
    // see its release event.
    [self untriggerActiveOutputs];
    [self startHid];
}

- (void)willTerminate:(NSNotification *)notification {
    [self untriggerActiveOutputs];
}

- (void)stopHid {
    [_HIDManager stop];
}

- (void)promptForAccessibilityIfNeeded {
    // CGEventPost is silently ignored unless the process is trusted for
    // Accessibility, which is the usual reason mappings appear to do
    // nothing. Prompt the user toward the setting instead of failing
    // mysteriously; permission can be granted while running.
    NSDictionary *options = @{ (__bridge id)kAXTrustedCheckOptionPrompt: @YES };
    if (!AXIsProcessTrustedWithOptions((__bridge CFDictionaryRef)options))
        NSLog(@"Accessibility permission not granted; simulated input "
              @"will be ignored until Enjoyable is enabled in System "
              @"Settings > Privacy & Security > Accessibility.");
}

- (void)setSimulatingEvents:(BOOL)simulatingEvents {
    if (simulatingEvents != _simulatingEvents) {
        if (simulatingEvents)
            [self promptForAccessibilityIfNeeded];
        _simulatingEvents = simulatingEvents;
        NSString *name = simulatingEvents
            ? NJEventSimulationStarted
            : NJEventSimulationStopped;
        [NSNotificationCenter.defaultCenter postNotificationName:name
                                                          object:self];

        if (!simulatingEvents) {
            [self untriggerActiveOutputs];
        }

        if (!simulatingEvents && !NSApplication.sharedApplication.isActive) {
            [self stopHid];
        } else {
            [self startHid];
        }
    }
}

- (void)stopHidIfDisabled:(NSNotification *)application {
    if (!self.simulatingEvents && !NSProcessInfo.processInfo.isBeingDebugged) {
        [self stopHid];
    }
}

- (NJInputPathElement *)elementForUID:(NSString *)uid {
    for (NJDevice *dev in _devices) {
        id item = [dev elementForUID:uid];
        if (item) {
            return item;
        }
    }
    return nil;
}

- (NJMapping *)mappingForKey:(NSString *)name {
    for (NJMapping *mapping in _mappings) {
        if ([name isEqualToString:mapping.name]) {
            return mapping;
        }
    }
    return nil;
}

- (void)mappingsSet {
    [self postLoadProcess];
    [NSNotificationCenter.defaultCenter
        postNotificationName:NJEventMappingListChanged
        object:self
        userInfo:@{ NJMappingListKey: _mappings,
                    NJMappingKey: _currentMapping }];
}

- (void)mappingsChanged {
    [self save];
    [self mappingsSet];
}

- (void)activateMappingForProcess:(NSRunningApplication *)app {
    NJMapping *oldMapping = _manualMapping;
    NSArray *names = app.possibleMappingNames;
    BOOL found = NO;
    for (NSString *name in names) {
        NJMapping *mapping = [self mappingForKey:name];
        if (mapping) {
            [self activateMapping:mapping];
            found = YES;
            break;
        }
    }
    
    if (!found) {
        [self activateMapping:oldMapping];
        if ([oldMapping.name.lowercaseString isEqualToString:@"@application"]
            || [oldMapping.name.lowercaseString isEqualToString:
                NSLocalizedString(@"@Application", nil).lowercaseString]) {
                [self renameMapping:oldMapping to:app.bestMappingName];
            }
    }
    _manualMapping = oldMapping;
}

- (void)activateMappingForcibly:(NJMapping *)mapping {
    NSLog(@"Switching to mapping %@.", mapping.name);
    _currentMapping = mapping;
    NSUInteger idx = [self indexOfMapping:_currentMapping];
    [NSNotificationCenter.defaultCenter
        postNotificationName:NJEventMappingChanged
        object:self
        userInfo:@{ NJMappingKey : _currentMapping,
                    NJMappingIndexKey: @(idx) }];
}

- (void)activateMapping:(NJMapping *)mapping {
    if (!mapping) {
        mapping = _manualMapping;
    }
    if (mapping == _currentMapping) {
        return;
    }
    _manualMapping = mapping;
    [self activateMappingForcibly:mapping];
}

- (void)save {
    NSLog(@"Saving mappings to defaults.");
    NSMutableArray *ary = [[NSMutableArray alloc] initWithCapacity:_mappings.count];
    for (NJMapping *mapping in _mappings) {
        [ary addObject:[mapping serialize]];
    }
    [NSUserDefaults.standardUserDefaults setObject:ary forKey:@"mappings"];
}

- (void)postLoadProcess {
    for (NJMapping *mapping in self.mappings) {
        [mapping postLoadProcess:self.mappings];
    }
}

- (void)load {
    NSUInteger selected = [NSUserDefaults.standardUserDefaults integerForKey:@"selected"];
    NSArray *storedMappings = [NSUserDefaults.standardUserDefaults arrayForKey:@"mappings"];
    NSMutableArray* newMappings = [[NSMutableArray alloc] initWithCapacity:storedMappings.count];
    
    for (NSDictionary *serialization in storedMappings) {
        [newMappings addObject:[[NJMapping alloc] initWithSerialization:serialization]];
    }
    
    if (newMappings.count) {
        _mappings = newMappings;
        if (selected >= newMappings.count) {
            selected = 0;
        }
        [self activateMapping:_mappings[selected]];
        [self mappingsSet];
    }
}

- (NSInteger)indexOfMapping:(NJMapping *)mapping {
    return [_mappings indexOfObjectIdenticalTo:mapping];
}

- (void)mergeMapping:(NJMapping *)mapping intoMapping:(NJMapping *)existing {
    [existing mergeEntriesFrom:mapping];
    [self mappingsChanged];
    if (existing == _currentMapping) {
        [self activateMappingForcibly:existing];
    }
}

- (void)renameMapping:(NJMapping *)mapping to:(NSString *)name {
    mapping.name = name;
    [self mappingsChanged];
    if (mapping == _currentMapping) {
        [self activateMappingForcibly:mapping];
    }
}

- (void)addMapping:(NJMapping *)mapping {
    [self insertMapping:mapping atIndex:_mappings.count];
}

- (void)insertMapping:(NJMapping *)mapping atIndex:(NSInteger)idx {
    [_mappings insertObject:mapping atIndex:idx];
    [self mappingsChanged];
}

- (void)removeMappingAtIndex:(NSInteger)idx {
    NSInteger currentIdx = [self indexOfMapping:_currentMapping];
    [_mappings removeObjectAtIndex:idx];
    NSInteger activeIdx = MIN(currentIdx, (NSInteger)_mappings.count - 1);
    [self activateMapping:self.mappings[activeIdx]];
    [self mappingsChanged];
}

- (void)moveMoveMappingFromIndex:(NSInteger)fromIdx toIndex:(NSInteger)toIdx {
    [_mappings moveObjectAtIndex:fromIdx toIndex:toIdx];
    [self mappingsChanged];
}

@end
