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
// nil leaves an already muted input alone in mute-only mode.
func swipeTarget(muted: Bool, toggle: Bool) -> Bool? {
    if muted && !toggle { return nil }
    return !muted
}

struct MicSession {
    private var idleSince: Double?
    private var seenActive = false

    mutating func started(active: Bool, at time: Double) -> Bool {
        guard active else {
            if idleSince == nil { idleSince = time }
            return false
        }
        defer { idleSince = nil; seenActive = true }
        // Attaching to an active mic or losing one reading isn't a new session.
        guard let idleSince else { return false }
        return !seenActive || time - idleSince >= 1
    }
}
if CommandLine.arguments.contains("--self-test") {
    precondition(swipeTarget(muted:true, toggle:true) == false)
    precondition(swipeTarget(muted:false, toggle:true) == true)
    precondition(swipeTarget(muted:true, toggle:false) == nil)
    precondition(swipeTarget(muted:false, toggle:false) == true)
    var session = MicSession()
    precondition(!session.started(active:true,at:0))  // Helper restarted during a call.
    precondition(!session.started(active:false,at:1))
    precondition(!session.started(active:true,at:1.2)) // Brief route change.
    precondition(!session.started(active:false,at:2))
    precondition(session.started(active:true,at:4))
    precondition(!session.started(active:true,at:8))  // A later manual mute survives.
    precondition(!session.started(active:false,at:9))
    precondition(session.started(active:true,at:11))
    var newListener = MicSession()
    precondition(!newListener.started(active:false,at:0))
    precondition(newListener.started(active:true,at:0.4))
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
    print("Passed down-slide, restoration, duplicate, gap and microphone-session entry checks.")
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
var micSession = MicSession()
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
    let starting = micSession.started(active:active != nil, at:now)
    if active?.input != inputID || active?.output != outputID || now - lastSampleTime > 1 {
        detector = VolumeDown()
        inputID = active?.input; outputID = active?.output; routeSince = now
    }
    lastSampleTime = now
    guard let current = active else { status("Waiting for an app to use the Liberty microphone."); return }
    if starting && armed && toggle && current.muted,
       let live = snapshot(), live.capturing, live.muted, live.input == current.input, live.output == current.output {
        report(setMuted(false,on:live.input) ? "Session started: Mac microphone opened." : "Session started: Mac declined to open the microphone.")
    }
    guard now - routeSince >= 0.75 else { return }
    guard let level = outputVolume(current.output), level.isFinite, (0...1).contains(level) else {
        detector = VolumeDown()
        status("Cannot read Liberty output volume."); return
    }
    if lastStatus.hasPrefix("Waiting") || lastStatus.hasPrefix("Cannot") { status("Ready for Slide Down.") }
    guard let previous = detector.sample(level,at:now) else { return }
    guard armed else { report("Observed Liberty volume decrease."); return }
    guard let verified = snapshot(), verified.capturing, verified.input == current.input,
          verified.output == current.output else { detector = VolumeDown(); return }
    if outputVolume(current.output) == level && !restoreVolume(previous,on:current.output) {
        report("macOS declined to restore the listening volume.")
    }
    if let target = swipeTarget(muted:verified.muted, toggle:toggle) {
        let confirmed = setMuted(target,on:verified.input)
        report(confirmed ? (target ? "Slide down: Mac microphone muted." : "Slide down: Mac microphone open.")
                         : "Microphone change unconfirmed. Check the call.")
    } else {
        report("Mac microphone was already muted. It stays muted.")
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
if toggle { report("Toggle enabled. A new Liberty mic session starts open. Slide down to mute or unmute.") }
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
                    print(toggle ? "Slide down to mute and unmute." : "Slide down to mute.")
                }
            case "observe": detector = VolumeDown(); armed = false; print("Observing.")
            case "unmute":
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
