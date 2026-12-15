#include "Steam.h"
#include <IOKit/hid/IOHIDManager.h>
#include <string.h>

// A Puck exposes multiple composite HID interfaces, even for empty slots.
typedef struct { IOHIDDeviceRef device; unsigned char bytes[128]; int active; } Slot;
static void received(void *context, IOReturn result, void *sender, IOHIDReportType type,
                     uint32_t id, uint8_t *bytes, CFIndex length) {
    if (!result && id == 0x42 && length >= 53) ((Slot *)context)->active = 1;
}
static int number(IOHIDDeviceRef device, CFStringRef key) {
    CFNumberRef value = IOHIDDeviceGetProperty(device,key);
    int result = 0;
    if (value) CFNumberGetValue(value,kCFNumberIntType,&result);
    return result;
}
void *steamConnect(int *status) {
    *status = 1;
    IOHIDManagerRef manager = IOHIDManagerCreate(NULL,0);
    // Only enumerate Valve's supported controller and Puck. The callback
    // checks slot activity, without decoding keyboard or mouse events.
    const int32_t vendor = 0x28de;
    const int32_t products[2] = {0x1302, 0x1304};
    CFNumberRef vid = CFNumberCreate(NULL, kCFNumberSInt32Type, &vendor);
    CFMutableArrayRef matches = CFArrayCreateMutable(NULL, 2, &kCFTypeArrayCallBacks);
    for (int i = 0; i < 2; i++) {
        CFNumberRef pid = CFNumberCreate(NULL, kCFNumberSInt32Type, &products[i]);
        const void *keys[] = {CFSTR("VendorID"), CFSTR("ProductID")};
        const void *values[] = {vid, pid};
        CFDictionaryRef match = CFDictionaryCreate(NULL, keys, values, 2,
            &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
        CFArrayAppendValue(matches, match);
        CFRelease(match);
        CFRelease(pid);
    }
    IOHIDManagerSetDeviceMatchingMultiple(manager, matches);
    CFRelease(matches);
    CFRelease(vid);
    CFSetRef devices = IOHIDManagerCopyDevices(manager);
    if (!devices) { CFRelease(manager); return NULL; }
    IOHIDDeviceRef list[CFSetGetCount(devices)+1];
    CFSetGetValues(devices,(const void **)list);
    Slot slots[16] = {0};
    int count = 0;
    IOReturn failure = 0;
    CFRunLoopRef loop = CFRunLoopGetCurrent();
    CFStringRef mode = CFSTR("TrackpadMIDI.SteamProbe");
    for (int i=0;i<CFSetGetCount(devices) && count<16;i++) {
        IOHIDDeviceRef d = list[i];
        if (number(d,CFSTR("VendorID")) != 0x28de) continue;
        int pid = number(d,CFSTR("ProductID"));
        if (pid != 0x1304 && pid != 0x1302) continue;
        *status = 2;
        CFDataRef desc = IOHIDDeviceGetProperty(d,CFSTR("ReportDescriptor"));
        const unsigned char marker[] = {0x85,0x83};
        if (!desc || !memmem(CFDataGetBytePtr(desc),CFDataGetLength(desc),marker,2)) continue;
        IOReturn result = IOHIDDeviceOpen(d,0);
        if (result) { failure = result; continue; }
        Slot *s = &slots[count++];
        s->device = d;
        IOHIDDeviceRegisterInputReportCallback(d,s->bytes,sizeof(s->bytes),received,s);
        IOHIDDeviceScheduleWithRunLoop(d,loop,mode);
    }
    if (!count && failure) *status = failure;
    if (count) CFRunLoopRunInMode(mode,0.16,false);
    IOHIDDeviceRef selected = NULL;
    for (int i=0;i<count;i++) {
        IOHIDDeviceRef d = slots[i].device;
        IOHIDDeviceUnscheduleFromRunLoop(d,loop,mode);
        IOHIDDeviceRegisterInputReportCallback(d,slots[i].bytes,sizeof(slots[i].bytes),NULL,NULL);
        if (!selected && slots[i].active) { selected = d; CFRetain(d); *status = 0; }
        else IOHIDDeviceClose(d,0);
    }
    CFRelease(devices);
    CFRelease(manager);
    return selected;
}
// SteamHapticsSinger Triton protocol. macOS descriptor specifies ID + 9 bytes.
int steamSend(void *device,int channel,int frequency,int gain) {
    uint8_t packet[10] = {0x83,channel,frequency ? gain : 0x80,
        frequency%255,frequency/255,frequency ? 255 : 0,frequency ? 127 : 128};
    return IOHIDDeviceSetReport(device,kIOHIDReportTypeOutput,0x83,packet,sizeof(packet));
}
void steamDisconnect(void *device) {
    IOHIDDeviceClose(device,0);
    CFRelease(device);
}
