#import "Link.h"
#import <IOBluetooth/IOBluetooth.h>

static const UInt8 vendorID[] = {0x0c,0xf1,0x2d,0x31,0xfa,0xc3,0x45,0x53,0xbd,0x80,0xd6,0x83,0x2e,0x7b,0x39,0x56};
static UInt8 requestState[] = {8,238,0,0,0,1,1,10,0,2};
static const UInt8 incoming[] = {9,255,0,0,1};
static const char *modes[] = {"Noise Cancelling","Transparency","Normal","Adaptive"};
static ModeCallback report;
static NSTimeInterval now(void) { return NSProcessInfo.processInfo.systemUptime; }

// All transport and callback activity happens on the main run loop.
@interface EarbudLink : NSObject <IOBluetoothRFCOMMChannelDelegate>
@property IOBluetoothRFCOMMChannel *channel;
@property NSMutableData *buffer;
@property double opened, lastReply, lastWrite, retry;
@property BOOL opening, cancelAfterOpen;
@end
@implementation EarbudLink
- (void)releaseChannel:(BOOL)close {
    IOBluetoothRFCOMMChannel *old = self.channel;
    self.channel = nil;
    [old setDelegate:nil];
    if (close) [old closeChannel];
    self.buffer = [NSMutableData data];
    self.opened = self.lastReply = self.lastWrite = 0;
    self.opening = self.cancelAfterOpen = NO;
}
- (void)stop {
    // A pending open may complete after its call route disappears.
    // Keep the delegate until then so a late success is closed on arrival.
    if (self.opening) self.cancelAfterOpen = YES;
    else [self releaseChannel:YES];
}
- (void)failed:(const char *)message {
    [self releaseChannel:YES];
    self.retry = now()+2;
    report(-1, false, message);
}
- (void)rfcommChannelOpenComplete:(IOBluetoothRFCOMMChannel *)channel status:(IOReturn)error {
    if (channel != self.channel) return;
    self.opening = NO;
    if (error) {
        [self releaseChannel:NO];
        self.retry = now()+3;
        NSString *message = [NSString stringWithFormat:
            @"Mac Bluetooth could not open the earbud controls (0x%08x). Mute unavailable. Retrying…", (unsigned)error];
        report(-1, false, message.UTF8String);
    } else if (self.cancelAfterOpen) {
        [self releaseChannel:YES];
    } else {
        self.opened = now();
    }
}
- (void)expirePendingOpen {
    if (self.opening && now() - self.opened >= 15) {
        [self failed:"Mac Bluetooth did not finish opening the earbud controls. Mute unavailable. Retrying…"];
    }
}
- (void)tick {
    double t = now();
    [self expirePendingOpen];
    if (!self.channel) {
        if (t < self.retry) return;
        self.retry = t+2;
        IOBluetoothSDPUUID *uuid = [IOBluetoothSDPUUID uuidWithBytes:vendorID length:sizeof(vendorID)];
        for (IOBluetoothDevice *device in [IOBluetoothDevice pairedDevices]) {
            if (![device.name.lowercaseString isEqual:@"soundcore liberty 5 pro"] || !device.isConnected) continue;
            IOBluetoothSDPServiceRecord *service = [device getServiceRecordForUUID:uuid];
            BluetoothRFCOMMChannelID cid = 0;
            if (!service || [service getRFCOMMChannelID:&cid] != kIOReturnSuccess) continue;
            IOBluetoothRFCOMMChannel *opened = nil;
            IOReturn result = [device openRFCOMMChannelAsync:&opened withChannelID:cid delegate:self];
            if (result || !opened) { [self failed:"Soundcore control channel busy or unavailable. Close the Soundcore app and retry."]; return; }
            self.channel = opened;
            self.buffer = [NSMutableData data];
            self.opened = t;
            self.opening = !opened.isOpen;
            report(-1,false,"Connecting to the earbuds…");
            return;
        }
        report(-1,false,"Waiting for the paired Liberty 5 Pro and its Bluetooth service.");
        return;
    }
    if (self.opening) return;
    if (t - MAX(self.opened,self.lastReply) > 5) { [self failed:"Earbud controls stopped replying. Mute unavailable. Reconnecting…"]; return; }
    if (!self.channel.isOpen || t-self.lastWrite < 0.7) return;
    self.lastWrite = t;
    if ([self.channel writeSync:requestState length:sizeof(requestState)])
        [self failed:"Bluetooth read request failed. Reconnecting…"];
}
- (void)rfcommChannelClosed:(IOBluetoothRFCOMMChannel *)channel {
    if (channel != self.channel) return;
    [self releaseChannel:NO];
    self.retry = now()+2;
    report(-1,false,"Earbud controls disconnected. Mute unavailable. Reconnecting…");
}
- (void)rfcommChannelData:(IOBluetoothRFCOMMChannel *)channel data:(void *)pointer length:(size_t)length {
    if (channel != self.channel || self.cancelAfterOpen) return;
    [self.buffer appendBytes:pointer length:length];
    while (self.buffer.length >= 9) {
        const UInt8 *p = self.buffer.bytes;
        NSUInteger n = p[7] + 256*p[8];
        if (memcmp(p,incoming,5) || n < 10 || n > 8192) { [self failed:"Invalid Bluetooth frame. Reconnecting…"]; return; }
        if (self.buffer.length < n) return;
        UInt8 sum = 0;
        for (NSUInteger i=0; i<n-1; i++) sum += p[i];
        if (sum != p[n-1]) { [self failed:"Bluetooth checksum failed. Reconnecting…"]; return; }
        if (p[5]==1 && p[6]==1) {
            int mode=-1, easy=-1;
            NSString *versions[3] = {@"?",@"?",@"?"};
            NSUInteger i=9;
            while (i+2<=n-1) {
                int tag=p[i++], len=p[i++];
                if (i+len>n-1) { [self failed:"Incomplete Soundcore status."]; return; }
                if ((tag==5||tag==6||tag==9) && len==5)
                    versions[tag==9?2:tag-5] = [[NSString alloc] initWithBytes:p+i length:5 encoding:NSASCIIStringEncoding] ?: @"?";
                if (tag==27 && len>=2) easy=(p[i+1]&0x40)!=0;
                if (tag==36 && len>=2 && p[i]<=3) mode=p[i];
                i+=len;
            }
            if (i!=n-1) { [self failed:"Incomplete Soundcore status."]; return; }
            self.lastReply=now();
            bool versionsOK=[versions[0] isEqual:@"05.54"] && [versions[1] isEqual:@"05.54"] && [versions[2] isEqual:@"01.54"];
            bool ready=versionsOK && mode>=0 && easy==0;
            NSString *hint = !versionsOK ? @"Version mismatch" : easy!=0 ? @"Turn off Easy Chat in Soundcore" : @"";
            NSString *details=[NSString stringWithFormat:@"%@ / %@ · case %@ · %s  %@",versions[0],versions[1],versions[2],mode<0?"Unknown mode":modes[mode],hint];
            report(mode,ready,details.UTF8String);
        }
        [self.buffer replaceBytesInRange:NSMakeRange(0,n) withBytes:NULL length:0];
    }
}
@end
static EarbudLink *linkInstance;
void closeLink(void) { [linkInstance stop]; }
void linkTick(bool needed, ModeCallback callback) {
    report=callback;
    if (!linkInstance) linkInstance=[EarbudLink new];
    if (needed) [linkInstance tick];
    else if (linkInstance.channel) { [linkInstance stop]; [linkInstance expirePendingOpen]; }
}
