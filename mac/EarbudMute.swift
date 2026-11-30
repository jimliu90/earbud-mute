import CoreAudio
import Foundation
import OSLog

typealias Scope = AudioObjectPropertyScope
typealias Selector = AudioObjectPropertySelector

func address(_ selector: Selector, _ scope: Scope, _ channel: UInt32 = 0) -> AudioObjectPropertyAddress {
    AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: channel)
}

func read<T>(_ device: AudioObjectID, _ property: AudioObjectPropertyAddress, _ initial: T) -> T? {
    var key = property
    var value = initial
    var bytes = UInt32(MemoryLayout<T>.size)
    guard AudioObjectHasProperty(device, &key) else { return nil }
    let result = withUnsafeMutableBytes(of: &value) {
        AudioObjectGetPropertyData(device, &key, 0, nil, &bytes, $0.baseAddress!)
    }
    return result == noErr ? value : nil
}

func deviceName(_ device: AudioObjectID) -> String? {
    var key = address(kAudioObjectPropertyName, kAudioObjectPropertyScopeGlobal)
    var name: Unmanaged<CFString>?
    var bytes = UInt32(MemoryLayout.size(ofValue: name))
    guard AudioObjectGetPropertyData(device, &key, 0, nil, &bytes, &name) == noErr else { return nil }
    return name?.takeRetainedValue() as String?
}

struct Snapshot {
    let input: AudioObjectID
    let output: AudioObjectID
    let capturing: Bool
    let muted: Bool
}

func snapshot() -> Snapshot? {
    let system = AudioObjectID(kAudioObjectSystemObject)
    let global = kAudioObjectPropertyScopeGlobal
    guard let input = read(system, address(kAudioHardwarePropertyDefaultInputDevice,global), UInt32(0)),
          let output = read(system, address(kAudioHardwarePropertyDefaultOutputDevice,global), UInt32(0)),
          input != output,
          deviceName(input)?.lowercased() == "soundcore liberty 5 pro",
          deviceName(output)?.lowercased() == "soundcore liberty 5 pro",
          let running = read(input, address(kAudioDevicePropertyDeviceIsRunningSomewhere,global), UInt32(0)),
          let muted = read(input, address(kAudioDevicePropertyMute,kAudioDevicePropertyScopeInput), UInt32(0))
    else { return nil }
    return Snapshot(input: input, output: output, capturing: running != 0, muted: muted != 0)
}

func setMuted(_ state: Bool, on device: AudioObjectID) -> Bool {
    var key = address(kAudioDevicePropertyMute,kAudioDevicePropertyScopeInput)
    var writable = DarwinBoolean(false)
    guard AudioObjectIsPropertySettable(device, &key, &writable) == noErr, writable.boolValue else { return false }
    var value: UInt32 = state ? 1 : 0
    guard AudioObjectSetPropertyData(device, &key, 0, nil, UInt32(MemoryLayout.size(ofValue: value)), &value) == noErr else { return false }
    return read(device,key,UInt32(0)) == value
}

struct ModeChange {
    private var previous: Int32?
    private var timestamp = 0.0
    mutating func receive(_ mode: Int32, ready: Bool, at time: Double) -> Bool {
        guard ready, (0...3).contains(mode) else { self = Self(); return false }
        defer { previous = mode; timestamp = time }
        return previous != nil && previous != mode && time - timestamp < 2.5
    }
}
enum MicAction { case mute, open, keepMuted }
func nextAction(muted: Bool, owned: Bool, toggle: Bool) -> MicAction {
    if !muted { return .mute }
    return toggle && owned ? .open : .keepMuted
}
if CommandLine.arguments.contains("--self-test") {
    precondition(nextAction(muted:false,owned:false,toggle:true) == .mute)
    precondition(nextAction(muted:true,owned:true,toggle:true) == .open)
    precondition(nextAction(muted:true,owned:false,toggle:true) == .keepMuted)
    precondition(nextAction(muted:true,owned:true,toggle:false) == .keepMuted)
    var detector = ModeChange()
    precondition(!detector.receive(2,ready:true,at:0))
    precondition(!detector.receive(2,ready:true,at:0.7))
    precondition(detector.receive(1,ready:true,at:1.4))
    precondition(!detector.receive(0,ready:true,at:6.0))
    precondition(!detector.receive(1,ready:false,at:6.7))
    precondition(!detector.receive(2,ready:true,at:7.4))
    print("Passed mode-change, duplicate, reconnect and configuration checks.")
    exit(0)
}
let background = CommandLine.arguments.contains("--background") ||
    (CommandLine.arguments.count == 1 && Bundle.main.bundleURL.pathExtension == "app")
let logger = Logger(subsystem: "local.jim.earbudmute.mac", category: "listener")
func report(_ text: String) {
    if background { logger.notice("\(text, privacy: .public)") } else { print(text) }
}
func explicitlyUnmute() -> Bool {
    guard let device = snapshot() else { print("Select the Liberty microphone and output first."); return false }
    let opened = setMuted(false, on: device.input)
    print(opened ? "macOS reports the earbud microphone open. Check the call app too." : "Unmute failed.")
    return opened
}
let checkLink = CommandLine.arguments.contains("--check-link")
let diagnostic = checkLink || CommandLine.arguments.contains("--probe")
var detector = ModeChange()
var armed = !diagnostic && (background || CommandLine.arguments.contains("--arm"))
var toggle = background || CommandLine.arguments.contains("--toggle")
var ownsMute = false
var lastSampleTime = 0.0
var routeID: AudioObjectID?
var routeSince = 0.0
var lastStatus = ""
func status(_ msg: String) {
    if lastStatus != msg { report(msg); lastStatus = msg }
}
func receive(_ mode: Int32, _ ready: Bool, _ message: UnsafePointer<CChar>?) {
    guard let message else { return }
    let input = snapshot()
    let active = input?.capturing == true && input?.input == routeID
    let time = ProcessInfo.processInfo.systemUptime
    if !ready || !active || time - lastSampleTime >= 2.5 { ownsMute = false }
    lastSampleTime = time
    let changed = detector.receive(mode, ready: ready && (active || diagnostic), at: time)
    status(String(cString:message))
    if checkLink && ready {
        // Let the RFCOMM data delegate finish processing its input buffer first.
        DispatchQueue.main.async { closeLink(); exit(0) }
    }
    if changed {
        if armed, !diagnostic, active, let input {
            switch nextAction(muted:input.muted, owned:ownsMute, toggle:toggle) {
            case .keepMuted: report("Mac microphone was already muted. It stays muted.")
            case .mute:
                ownsMute = setMuted(true,on:input.input)
                report(ownsMute ? "macOS reports the earbud microphone muted." : "Mute failed. Use the call’s mute control.")
            case .open:
                let opened = setMuted(false,on:input.input)
                ownsMute = false
                report(opened ? "macOS reports the earbud microphone open." : "Unmute unconfirmed. Check the call controls.")
            }
        } else { report("Observed ambient-mode change.") }
    }
}
func poll() {
    let input = snapshot()
    let id = input?.capturing == true ? input?.input : nil
    if input?.muted != true { ownsMute = false }
    let now = ProcessInfo.processInfo.systemUptime
    if id != routeID {
        closeLink(); detector = ModeChange(); ownsMute = false
        routeID = id; routeSince = now
    }
    // Audio applications can briefly start the mic while switching devices.
    linkTick(diagnostic || (id != nil && now - routeSince >= 0.75), receive)
    if !diagnostic && id == nil {
        status(input == nil ? "Select Liberty 5 Pro as the Mac input and output." : "Waiting for an app to use the earbud mic.")
    }
}
if CommandLine.arguments.contains("--status") {
    let s = snapshot()
    print("Liberty input and output selected: \(s != nil). Input busy: \(s?.capturing == true). Muted: \(s?.muted == true).")
    exit(0)
}
if CommandLine.arguments.contains("--unmute") { exit(explicitlyUnmute() ? 0 : 1) }

// One listener per user, even if the app is opened by hand during login.
var listenerLock: Int32 = -1
if !diagnostic {
    let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    let directory = support.appendingPathComponent("Earbud Mute", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    listenerLock = open(directory.appendingPathComponent("listener.lock").path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
    guard listenerLock >= 0 else { report("Could not open the listener lock."); exit(1) }
    guard flock(listenerLock, LOCK_EX | LOCK_NB) == 0 else {
        let inUse = errno == EWOULDBLOCK
        report(inUse ? "The Mac helper is already running." : "Could not lock the listener.")
        exit(inUse ? 0 : 1)
    }
}
setbuf(stdout,nil)
report(diagnostic ? "Reading earbud settings. Audio mute is disabled in this mode." : (armed ? "Armed. During a connected call, squeeze and hold either stem for two seconds. Slide for volume." : "Observe mode. Use both Liberty 5 Pro input and output in macOS and your call app."))
if toggle { report("Toggle enabled. A second hold can reopen a mic this helper muted. Changing listening mode from the case or app can do the same.") }
if checkLink {
    DispatchQueue.main.asyncAfter(deadline:.now()+18) {
        print("No compatible status reply. The earbud hold is unavailable on this connection.")
        closeLink(); exit(1)
    }
} else if !background {
    print("Commands: toggle, mute-only, observe, unmute, quit. Press Return after a command.")
}
poll()
let timer = Timer.scheduledTimer(withTimeInterval:0.25,repeats:true) { _ in poll() }
func readCommands() {
    while let line = readLine() {
        DispatchQueue.main.async {
            switch line.trimmingCharacters(in:.whitespacesAndNewlines).lowercased() {
            case "arm","mute-only","toggle":
                if !diagnostic {
                    detector = ModeChange(); armed = true; toggle = line.lowercased() == "toggle"
                    ownsMute = false
                    print(toggle ? "Hold to mute and unmute." : "Hold to mute.")
                }
            case "observe": detector = ModeChange(); ownsMute = false; armed = false; print("Observing.")
            case "unmute":
                ownsMute = false
                _ = explicitlyUnmute()
            case "quit": closeLink(); exit(0)
            default: print("Commands: toggle, mute-only, observe, unmute, quit.")
            }
        }
    }
    if !diagnostic { DispatchQueue.main.async { closeLink(); exit(0) } }
}
if !background { DispatchQueue.global().async { readCommands() } }
signal(SIGTERM, SIG_IGN)
let termination = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
termination.setEventHandler { closeLink(); exit(0) }
termination.resume()
RunLoop.main.run()
