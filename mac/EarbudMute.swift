import AudioToolbox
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

// Virtual main volume also covers headsets that expose only per-channel scalar volume.
func outputVolume(_ device: AudioObjectID) -> Float32? {
    read(device, address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                         kAudioDevicePropertyScopeOutput), Float32(0))
}
func restoreVolume(_ level: Float32, on device: AudioObjectID) -> Bool {
    var key = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyScopeOutput)
    var value = level
    return AudioObjectSetPropertyData(device, &key, 0, nil, UInt32(MemoryLayout.size(ofValue: value)), &value) == noErr
}

struct VolumeDown {
    private var previous: Float32?
    private var lastSample = 0.0
    private var ignoreUntil = 0.0

    mutating func sample(_ level: Float32, at time: Double) -> Float32? {
        defer { previous = level; lastSample = time }
        guard let previous, time >= lastSample, time - lastSample <= 1,
              time >= ignoreUntil, previous - level > 0.001 else { return nil }
        ignoreUntil = time + 0.65
        return previous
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
    var detector = VolumeDown()
    precondition(detector.sample(0.5,at:0) == nil)
    precondition(detector.sample(0.6,at:0.2) == nil)
    precondition(detector.sample(0.5,at:0.3) == 0.6)
    precondition(detector.sample(0.6,at:0.4) == nil) // Volume restoration.
    precondition(detector.sample(0.5,at:0.45) == nil) // Delayed Bluetooth echo.
    precondition(detector.sample(0.6,at:0.5) == nil)
    precondition(detector.sample(0.6,at:1.1) == nil)
    precondition(detector.sample(0.5,at:1.2) == 0.6)
    precondition(detector.sample(0.2,at:4) == nil) // Gap establishes a new baseline.
    print("Passed down-slide, restoration, duplicate, gap and mute-ownership checks.")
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
var detector = VolumeDown()
var armed = !diagnostic && (background || CommandLine.arguments.contains("--arm"))
var toggle = background || CommandLine.arguments.contains("--toggle")
var ownsMute = false
var lastSampleTime = 0.0
var inputID: AudioObjectID?
var outputID: AudioObjectID?
var routeSince = 0.0
var lastStatus = ""
func status(_ msg: String) {
    if lastStatus != msg { report(msg); lastStatus = msg }
}

// Optional read-only firmware diagnostic. Normal operation uses Core Audio only.
func receive(_ mode: Int32, _ ready: Bool, _ message: UnsafePointer<CChar>?) {
    if let message { status(String(cString:message)) }
    if checkLink && ready { DispatchQueue.main.async { closeLink(); exit(0) } }
}

func poll() {
    if diagnostic { linkTick(true,receive); return }
    let s = snapshot()
    let active = s?.capturing == true ? s : nil
    let now = ProcessInfo.processInfo.systemUptime
    if active?.input != inputID || active?.output != outputID || now - lastSampleTime > 1 {
        detector = VolumeDown(); ownsMute = false
        inputID = active?.input; outputID = active?.output; routeSince = now
    }
    lastSampleTime = now
    guard let current = active else { status("Waiting for an app to use the Liberty microphone."); return }
    if !current.muted { ownsMute = false }
    guard now - routeSince >= 0.75 else { return }
    guard let level = outputVolume(current.output), level.isFinite, (0...1).contains(level) else {
        detector = VolumeDown(); ownsMute = false
        status("Cannot read Liberty output volume."); return
    }
    if lastStatus.hasPrefix("Waiting") || lastStatus.hasPrefix("Cannot") { status("Ready for Slide Down.") }
    guard let previous = detector.sample(level,at:now) else { return }
    guard armed else { report("Observed Liberty volume decrease."); return }
    guard let verified = snapshot(), verified.capturing, verified.input == current.input,
          verified.output == current.output else { detector = VolumeDown(); ownsMute = false; return }
    if outputVolume(current.output) == level && !restoreVolume(previous,on:current.output) {
        report("macOS declined to restore the listening volume.")
    }
    switch nextAction(muted:verified.muted, owned:ownsMute, toggle:toggle) {
    case .keepMuted: report("Mac microphone was already muted. It stays muted.")
    case .mute:
        ownsMute = setMuted(true,on:verified.input)
        report(ownsMute ? "Slide down: Mac microphone muted." : "Mute failed. Check the call.")
    case .open:
        let opened = setMuted(false,on:verified.input)
        ownsMute = false
        report(opened ? "Slide down: Mac microphone open." : "Unmute unconfirmed. Check the call.")
    }
}
if CommandLine.arguments.contains("--status") {
    let s = snapshot()
    print("Liberty input and output selected: \(s != nil). Input busy: \(s?.capturing == true). Muted: \(s?.muted == true).")
    if let s, let level = outputVolume(s.output) { print("Liberty output volume: \(level)") }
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
report(diagnostic ? "Reading earbud settings. Audio mute is disabled in this mode." : (armed ? "Armed. Slide down on either stem during a Liberty call." : "Observe mode. Use both Liberty 5 Pro input and output in macOS and your call app."))
if toggle { report("Toggle enabled. A second volume decrease reopens a mic this helper muted in this session.") }
if checkLink {
    DispatchQueue.main.asyncAfter(deadline:.now()+18) {
        print("No compatible firmware status reply.")
        closeLink(); exit(1)
    }
} else if !background {
    print("Commands: toggle, mute-only, observe, unmute, quit. Press Return after a command.")
}
func schedulePoll() {
    poll()
    let interval = diagnostic || inputID != nil ? 0.12 : 0.8
    DispatchQueue.main.asyncAfter(deadline: .now() + interval, execute: schedulePoll)
}
schedulePoll()
func readCommands() {
    while let line = readLine() {
        DispatchQueue.main.async {
            switch line.trimmingCharacters(in:.whitespacesAndNewlines).lowercased() {
            case "arm","mute-only","toggle":
                if !diagnostic {
                    detector = VolumeDown(); armed = true; toggle = line.lowercased() == "toggle"
                    ownsMute = false
                    print(toggle ? "Slide down to mute and unmute." : "Slide down to mute.")
                }
            case "observe": detector = VolumeDown(); ownsMute = false; armed = false; print("Observing.")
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
