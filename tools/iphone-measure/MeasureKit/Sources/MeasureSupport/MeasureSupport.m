// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

#import "MeasureSupport.h"
#import <TargetConditionals.h>
#import <mach/mach.h>
#if TARGET_OS_IPHONE
#import <os/proc.h>
#endif

NSError *_Nullable MeasureCatchException(void (NS_NOESCAPE ^block)(void)) {
    @try {
        block();
        return nil;
    } @catch (NSException *exception) {
        NSString *text = [NSString stringWithFormat:@"%@: %@", exception.name, exception.reason ?: @""];
        return [NSError errorWithDomain:@"NSException" code:0 userInfo:@{NSLocalizedDescriptionKey: text}];
    }
}

uint64_t MeasureFootprint(void) {
    task_vm_info_data_t info;
    mach_msg_type_number_t count = TASK_VM_INFO_COUNT;
    kern_return_t result = task_info(mach_task_self(), TASK_VM_INFO, (task_info_t)&info, &count);
    return result == KERN_SUCCESS ? info.phys_footprint : 0;
}

uint64_t MeasureAvailableMemory(void) {
#if TARGET_OS_IPHONE
    return os_proc_available_memory();
#else
    return 0;
#endif
}
