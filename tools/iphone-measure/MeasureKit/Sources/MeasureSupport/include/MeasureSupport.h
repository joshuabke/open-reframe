// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// AVFoundation raises Objective-C exceptions for settings a device does not support, and Swift cannot catch them.
/// Runs the block and hands an exception back as an error.
NSError *_Nullable MeasureCatchException(void (NS_NOESCAPE ^block)(void));

/// What the system counts against this app's memory limit, in bytes. 0 if it cannot be read.
uint64_t MeasureFootprint(void);

/// How much more memory the app may use before the system ends it, in bytes. 0 where there is no limit (macOS).
uint64_t MeasureAvailableMemory(void);

NS_ASSUME_NONNULL_END
