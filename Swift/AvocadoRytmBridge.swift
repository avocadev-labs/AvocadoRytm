import Cocoa
import ObjectiveC

// Avocado Rytm plug-in ⇄ the monitor's Rytm panel. This file is compiled together with the app's sources (see
// cmake/RytmPanelLibrary.cmake) into libAvocadoRytmUI.dylib and is the only code that knows it runs inside a host.
// The C API at the bottom is declared in Source/RytmBridge.h.

public typealias AvocadoRytmSizeCallback = @convention(c) (UnsafeMutableRawPointer?, Double, Double) -> Void
public typealias AvocadoRytmMidiCallback = @convention(c) (UnsafeMutableRawPointer?, UnsafePointer<UInt8>?, Int32) -> Void

/// Holds the 720 pt panel and scales it to whatever frame the host gives, keeping the aspect ratio (the editor keeps the
/// same ratio, so the panel fills the window). Bounds scaling: AppKit draws vectors and text at the new size, nothing blurs.
final class RytmScaledView: NSView {
    let content: NSView
    var nativeSize: NSSize { didSet { if nativeSize != oldValue { rescale() } } }

    init(content: NSView) {
        self.content = content
        nativeSize = content.frame.size
        super.init(frame: NSRect(origin: .zero, size: nativeSize))
        addSubview(content)
    }
    required init?(coder: NSCoder) { nil }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        rescale()
    }
    override func draw(_ dirtyRect: NSRect) {
        RytmFinish.current.panelBase.setFill()
        bounds.fill()
    }
    /// The host puts this view into its window when the editor opens and takes it out when it closes: the performance
    /// clock suspends every panel redraw while it is out.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        RytmUIClock.shared.refreshActivity()
    }
    private func rescale() {
        guard nativeSize.width > 0, nativeSize.height > 0, frame.width > 0, frame.height > 0 else { return }
        let scale = min(frame.width / nativeSize.width, frame.height / nativeSize.height)
        let logical = NSSize(width: frame.width / scale, height: frame.height / scale)
        setBoundsOrigin(.zero)
        setBoundsSize(logical)
        content.frame = NSRect(x: ((logical.width - nativeSize.width) / 2).rounded(), y: ((logical.height - nativeSize.height) / 2).rounded(),
                               width: nativeSize.width, height: nativeSize.height)
        needsDisplay = true
    }
}

/// One plug-in instance's Rytm panel: the `LaneControls` Rytm.app shows in its popover, the two timers `Monitor` runs
/// for it (transport poll, Auto CUE), and the host hooks (MIDI mirror, tempo / transport follow, state).
final class AvocadoRytmPanelHost: NSObject {
    static let defaultsSuite = "local.monitor.rytm"
    static let stateVersion = 1
    /// Settings the plug-in state carries, so a Live set or preset brings the panel back as saved.
    static let stateKeys = ["rytmFinish", "rytmPadMode", "rytmChromaticBase", "rytmSoundTab", "rytmSoundTrigBlock", "rytmSmplFXBlock",
                            "rytmSamplerTrack", "rytmSamplerPage", "rytmAutoCue", "rytmSmplLibraryDrive", "rytmKeyboardCapture",
                            "rytmKeyboardPreset", "rytmPadVelocity", "rytmLocalPattern", "rytmClockOut", "rytmClockBPM", "rytmHostSync",
                            "rytmSectionsExpanded", "rytmSectionSelected",
                            RytmPerformanceMode.defaultsKey]
    private static var instances: [AvocadoRytmPanelHost] = []
    private static weak var lastActive: AvocadoRytmPanelHost?

    let context: UnsafeMutableRawPointer?
    let sizeChanged: AvocadoRytmSizeCallback?
    let midiOut: AvocadoRytmMidiCallback?
    let content = NSView(frame: NSRect(x: 0, y: 0, width: 390, height: 320))
    let scaled: RytmScaledView
    let panel: LaneControls
    private let refreshKey = NSButton(title: "Refresh", target: nil, action: nil)
    private let syncKey = NSButton(title: "SYNC", target: nil, action: nil)
    private let note = NSTextField(labelWithString: "HOST MIDI OUT · SYNC = HOST TEMPO + PLAY")
    private let idleImage = brandImage(deluge: false)
    private var pollTimer: Timer?, cueTimer: Timer?
    /// UI-only jobs on the performance clock: the waveform mark and the finish / appearance check.
    private var markTicker: RytmUITicker?, appearanceTicker: RytmUITicker?
    /// Host MIDI being forwarded to the Rytm: not mirrored back to the host.
    private var forwarding = false
    private var hostPlaying: Bool?
    private var hostBPM: Double?
    /// SYNC key: the clock follows the host tempo, Start / Stop follow the host transport.
    var followHost: Bool {
        get { monitorDefaults.bool(forKey: "rytmHostSync") }
        set { monitorDefaults.set(newValue, forKey: "rytmHostSync"); showSync() }
    }

    init(context: UnsafeMutableRawPointer?, sizeChanged: AvocadoRytmSizeCallback?, midiOut: AvocadoRytmMidiCallback?) {
        Self.installProcessHooks()
        self.context = context; self.sizeChanged = sizeChanged; self.midiOut = midiOut
        panel = LaneControls(title: "Analog Rytm MKII", preferred: "rytm", y: 115, view: content)
        scaled = RytmScaledView(content: content)
        super.init()
        for (key, light) in [(refreshKey, rytmWhite), (syncKey, ledPlayGreen)] {
            let cell = OctaKeyCell(); cell.fontSize = 14; cell.lightColor = light
            applyOctaCell(key, cell); key.setButtonType(.momentaryPushIn); key.target = self
            content.addSubview(key)
        }
        refreshKey.action = #selector(refreshClicked); refreshKey.toolTip = "Look for the Rytm's USB audio and MIDI again."
        syncKey.action = #selector(syncClicked)
        syncKey.toolTip = "Follow the host: its tempo sets the clock, its Play / Stop start and stop the Rytm."
        content.addSubview(note)
        panel.hardwareFooter = [refreshKey, syncKey, note]
        panel.sizeChanged = { [weak self] size in self?.panelResized(size) }
        panel.layoutCompact()
        scaled.appearance = RytmFinish.current.appearance
        showSync()
        Self.instances.append(self)
        Self.lastActive = self
        panel.reload()
        panel.keepCueOn()
        let poll = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(poll, forMode: .common); pollTimer = poll
        cueTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.panel.keepCueOn() }
        RytmUIClock.shared.attachPanel(content)
        markTicker = RytmUIClock.shared.add(.visualization, view: panel.playbackMark, polls: true) { [weak self] in self?.showPlaybackMark() }
        appearanceTicker = RytmUIClock.shared.add(.statusPoll, view: content, polls: true) { [weak self] in self?.followFinish() }
    }

    func destroy() {
        pollTimer?.invalidate(); cueTimer?.invalidate()
        markTicker = nil; appearanceTicker = nil
        RytmUIClock.shared.detachPanel(content)
        panel.lane?.stop(); panel.lane = nil
        panel.rytmLink?.stopPolling()
        panel.transport?.setClock(on: false)
        scaled.removeFromSuperview()
        Self.instances.removeAll { $0 === self }
    }

    // MARK: - Process-wide hooks

    /// Runs once per host process, before the first panel: settings and fonts come from the plug-in, not the host.
    private static func installProcessHooks() {
        guard !MonitorHost.isPlugin else { return }
        MonitorHost.isPlugin = true
        MonitorHost.defaults = UserDefaults(suiteName: defaultsSuite) ?? .standard
        MonitorHost.resourceBundle = resourceBundle()
        MonitorHost.midiOut = { bytes in route(bytes) }
    }

    /// The bundle the dylib sits in (`Something.vst3/Contents/MacOS/libAvocadoRytmUI.dylib` → `Something.vst3`), which carries `Fonts/`.
    private static func resourceBundle() -> Bundle {
        let byClass = Bundle(for: AvocadoRytmPanelHost.self)
        if byClass.url(forResource: "elektron-pixel-font", withExtension: "otf", subdirectory: "Fonts") != nil { return byClass }
        guard let image = class_getImageName(AvocadoRytmPanelHost.self) else { return byClass }
        let bundleURL = URL(fileURLWithPath: String(cString: image)).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return Bundle(url: bundleURL) ?? byClass
    }

    /// The panel whose window the current event belongs to gets the mirror; with no event (timers), the last active one.
    private static func route(_ bytes: [UInt8]) {
        let target = instances.first { $0.content.window != nil && $0.content.window === NSApp.currentEvent?.window } ?? lastActive ?? instances.first
        target?.mirror(bytes)
    }

    private func mirror(_ bytes: [UInt8]) {
        guard !forwarding, let midiOut else { return }
        bytes.withUnsafeBufferPointer { midiOut(context, $0.baseAddress, Int32($0.count)) }
    }

    // MARK: - Timers (what `Monitor.updatePlaybackMarks` does for every row)

    /// 20 Hz engine poll, editor open or closed: transport state, connection phase and AUTO CUE follow (`followMachine`).
    /// Its views redraw only when a value changes; the pure drawing jobs below run on the performance clock instead.
    private func tick() {
        panel.updateTransportStatus()
        if content.window?.isKeyWindow == true { Self.lastActive = self }
    }
    private func showPlaybackMark() {
        guard let lane = panel.lane else {
            if panel.playbackMark.image !== idleImage { panel.playbackMark.image = idleImage; panel.playbackMark.toolTip = "Click to listen" }
            return
        }
        panel.playbackMark.image = waveformImage(lane.visualEnvelope())
        panel.playbackMark.toolTip = "Click to stop"
    }
    private func followFinish() {
        let appearance = RytmFinish.current.appearance
        if scaled.appearance !== appearance { scaled.appearance = appearance; scaled.needsDisplay = true }
    }

    private func panelResized(_ size: NSSize) {
        scaled.nativeSize = size
        sizeChanged?(context, size.width, size.height)
    }

    @objc private func refreshClicked() { panel.reload() }
    @objc private func syncClicked() { followHost.toggle() }

    private func showSync() {
        syncKey.state = .off
        setOctaLit(syncKey, followHost)
        if !followHost { hostPlaying = nil; hostBPM = nil }
    }

    // MARK: - Host

    func hostTransport(bpm: Double, playing: Bool, valid: Bool) {
        guard followHost, valid else { hostPlaying = nil; hostBPM = nil; return }
        if hostBPM.map({ abs($0 - bpm) > 0.005 }) ?? true, bpm > 0 { hostBPM = bpm; panel.applyTempo(bpm) }
        guard hostPlaying != playing else { return }
        let first = hostPlaying == nil
        hostPlaying = playing
        // Loading a set while the host is stopped sends nothing; only transitions reach the Rytm.
        guard !first || playing else { return }
        _ = playing ? panel.transport?.play() : panel.transport?.stop()
        panel.updateTransportStatus()
    }

    func hostMIDI(_ bytes: [UInt8]) {
        guard let status = bytes.first, status < 0xF0 else { return }
        if status & 0xF0 == 0x90, bytes.count > 2, bytes[2] > 0 { panel.rytmNoteReceived(channel: status & 0x0F) }
        forwarding = true; defer { forwarding = false }
        _ = panel.rytmLink?.send(bytes)
    }

    var deviceConnected: Bool { panel.transport?.snapshot().2 == true }

    // MARK: - State

    func stateJSON() -> String {
        var defaults: [String: Any] = [:]
        for key in Self.stateKeys {
            guard let value = monitorDefaults.object(forKey: key) else { continue }
            defaults[key] = (value as? Data).map { ["__data": $0.base64EncodedString()] } ?? value
        }
        let state: [String: Any] = ["version": Self.stateVersion, "view": panel.rytmView.rawValue, "defaults": defaults]
        guard JSONSerialization.isValidJSONObject(state), let data = try? JSONSerialization.data(withJSONObject: state, options: [.sortedKeys]) else { return "{}" }
        return String(decoding: data, as: UTF8.self)
    }

    func applyState(_ json: String) {
        guard let data = json.data(using: .utf8), let state = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return }
        for (key, value) in state["defaults"] as? [String: Any] ?? [:] where Self.stateKeys.contains(key) {
            if let wrapped = value as? [String: String], let base64 = wrapped["__data"] { monitorDefaults.set(Data(base64Encoded: base64), forKey: key) }
            else { monitorDefaults.set(value, forKey: key) }
        }
        RytmPerformanceMode.storedValueChanged()
        panel.rytmFinishSwitch.finish = RytmFinish.current
        panel.applyRytmFinish()
        if let raw = monitorDefaults.object(forKey: "rytmPadMode") as? Int, let mode = RytmPadMode(rawValue: raw) { panel.rytmPadModes.mode = mode }
        let clockOn = monitorDefaults.bool(forKey: "rytmClockOut")
        panel.clockToggle.state = clockOn ? .on : .off
        panel.transport?.setClock(on: clockOn)
        if let bpm = monitorDefaults.object(forKey: "rytmClockBPM") as? Double { panel.applyTempo(bpm) }
        if let keyboard = panel.rytmKeyboard {
            keyboard.settings.capture = monitorDefaults.object(forKey: "rytmKeyboardCapture") as? Bool ?? true
            keyboard.showState()
        }
        if let raw = state["view"] as? Int, let view = RytmView(rawValue: raw) { panel.showRytmView(view) }
        panel.layoutRytm(); panel.showRytmMutes()
        showSync()
    }

    // MARK: - Parameters

    func setLevel(_ index: Int, _ value: Int) { panel.rytmLink?.setLevel(index, value: value) }
    func level(_ index: Int) -> Int { panel.rytmLink.map { $0.levels.indices.contains(index) ? $0.levels[index] : 100 } ?? 100 }
    func setMute(_ track: Int, _ muted: Bool) { panel.rytmLink?.setMute(track, enabled: muted) }
    func mute(_ track: Int) -> Bool { panel.rytmLink.map { $0.muted.indices.contains(track) ? $0.muted[track] : false } ?? false }
}

// MARK: - C API (Source/RytmBridge.h)

private func host(_ pointer: UnsafeMutableRawPointer?) -> AvocadoRytmPanelHost? {
    pointer.map { Unmanaged<AvocadoRytmPanelHost>.fromOpaque($0).takeUnretainedValue() }
}

@_cdecl("avocado_rytm_create")
public func avocado_rytm_create(_ context: UnsafeMutableRawPointer?, _ sizeChanged: AvocadoRytmSizeCallback?, _ midiOut: AvocadoRytmMidiCallback?) -> UnsafeMutableRawPointer? {
    let panel = AvocadoRytmPanelHost(context: context, sizeChanged: sizeChanged, midiOut: midiOut)
    return Unmanaged.passRetained(panel).toOpaque()
}

@_cdecl("avocado_rytm_destroy")
public func avocado_rytm_destroy(_ pointer: UnsafeMutableRawPointer?) {
    guard let pointer else { return }
    let panel = Unmanaged<AvocadoRytmPanelHost>.fromOpaque(pointer).takeRetainedValue()
    panel.destroy()
}

@_cdecl("avocado_rytm_view")
public func avocado_rytm_view(_ pointer: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    host(pointer).map { Unmanaged.passUnretained($0.scaled).toOpaque() }
}

@_cdecl("avocado_rytm_native_size")
public func avocado_rytm_native_size(_ pointer: UnsafeMutableRawPointer?, _ width: UnsafeMutablePointer<Double>?, _ height: UnsafeMutablePointer<Double>?) {
    let size = host(pointer)?.scaled.nativeSize ?? NSSize(width: 720, height: 600)
    width?.pointee = size.width; height?.pointee = size.height
}

@_cdecl("avocado_rytm_copy_state")
public func avocado_rytm_copy_state(_ pointer: UnsafeMutableRawPointer?) -> UnsafeMutablePointer<CChar>? {
    strdup(host(pointer)?.stateJSON() ?? "{}")
}

@_cdecl("avocado_rytm_apply_state")
public func avocado_rytm_apply_state(_ pointer: UnsafeMutableRawPointer?, _ json: UnsafePointer<CChar>?) {
    guard let json else { return }
    host(pointer)?.applyState(String(cString: json))
}

@_cdecl("avocado_rytm_free")
public func avocado_rytm_free(_ text: UnsafeMutablePointer<CChar>?) { free(text) }

@_cdecl("avocado_rytm_host_transport")
public func avocado_rytm_host_transport(_ pointer: UnsafeMutableRawPointer?, _ bpm: Double, _ playing: Int32, _ valid: Int32) {
    host(pointer)?.hostTransport(bpm: bpm, playing: playing != 0, valid: valid != 0)
}

@_cdecl("avocado_rytm_host_midi")
public func avocado_rytm_host_midi(_ pointer: UnsafeMutableRawPointer?, _ bytes: UnsafePointer<UInt8>?, _ count: Int32) {
    guard let bytes, count > 0 else { return }
    host(pointer)?.hostMIDI(Array(UnsafeBufferPointer(start: bytes, count: Int(count))))
}

@_cdecl("avocado_rytm_device_connected")
public func avocado_rytm_device_connected(_ pointer: UnsafeMutableRawPointer?) -> Int32 { host(pointer)?.deviceConnected == true ? 1 : 0 }

@_cdecl("avocado_rytm_set_level")
public func avocado_rytm_set_level(_ pointer: UnsafeMutableRawPointer?, _ index: Int32, _ value: Int32) { host(pointer)?.setLevel(Int(index), Int(value)) }

@_cdecl("avocado_rytm_level")
public func avocado_rytm_level(_ pointer: UnsafeMutableRawPointer?, _ index: Int32) -> Int32 { Int32(host(pointer)?.level(Int(index)) ?? 100) }

@_cdecl("avocado_rytm_set_mute")
public func avocado_rytm_set_mute(_ pointer: UnsafeMutableRawPointer?, _ track: Int32, _ muted: Int32) { host(pointer)?.setMute(Int(track), muted != 0) }

@_cdecl("avocado_rytm_mute")
public func avocado_rytm_mute(_ pointer: UnsafeMutableRawPointer?, _ track: Int32) -> Int32 { host(pointer)?.mute(Int(track)) == true ? 1 : 0 }
