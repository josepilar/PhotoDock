#import "Device.h"

// Each standalone executable links one probe in place of the application entry point.
static unsigned long long simulatedMB;
unsigned long long DockPhysicalMemory(void) {
    return simulatedMB ? simulatedMB * 1024 * 1024 : [NSProcessInfo processInfo].physicalMemory;
}
