import Cocoa

// Renders the plug-in's panel offscreen through the same C API the JUCE editor uses, so the hosted UI can be checked
// without a DAW: loads libAvocadoRytmUI.dylib, creates a panel, reports its native size, draws it at a few window
// sizes (the editor scales it the same way) to PNGs, and round-trips the JSON state.
//   panelrender <libAvocadoRytmUI.dylib> <output folder>
// Creates real CoreMIDI clients (no device needed, nothing is sent while the Rytm is absent) and no audio.

typealias CreateFn = @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer?
typealias ViewFn = @convention(c) (UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer?
typealias SizeFn = @convention(c) (UnsafeMutableRawPointer?, UnsafeMutablePointer<Double>?, UnsafeMutablePointer<Double>?) -> Void
typealias CopyStateFn = @convention(c) (UnsafeMutableRawPointer?) -> UnsafeMutablePointer<CChar>?
typealias ApplyStateFn = @convention(c) (UnsafeMutableRawPointer?, UnsafePointer<CChar>?) -> Void
typealias FreeFn = @convention(c) (UnsafeMutablePointer<CChar>?) -> Void
typealias IntFn = @convention(c) (UnsafeMutableRawPointer?) -> Int32
typealias LevelFn = @convention(c) (UnsafeMutableRawPointer?, Int32) -> Int32
typealias SetLevelFn = @convention(c) (UnsafeMutableRawPointer?, Int32, Int32) -> Void
typealias DestroyFn = @convention(c) (UnsafeMutableRawPointer?) -> Void

func fail(_ text: String) -> Never { FileHandle.standardError.write(Data((text + "\n").utf8)); exit(1) }

let arguments = CommandLine.arguments
guard arguments.count == 3 else { fail("usage: panelrender <libAvocadoRytmUI.dylib> <output folder>") }
let library = arguments[1], folder = URL(fileURLWithPath: arguments[2])
try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
guard let handle = dlopen(library, RTLD_NOW) else { fail("dlopen failed: \(String(cString: dlerror()))") }
func symbol<T>(_ name: String, _: T.Type) -> T {
    guard let pointer = dlsym(handle, name) else { fail("missing symbol \(name)") }
    return unsafeBitCast(pointer, to: T.self)
}
let create = symbol("avocado_rytm_create", CreateFn.self), viewOf = symbol("avocado_rytm_view", ViewFn.self)
let nativeSize = symbol("avocado_rytm_native_size", SizeFn.self), copyState = symbol("avocado_rytm_copy_state", CopyStateFn.self)
let applyState = symbol("avocado_rytm_apply_state", ApplyStateFn.self), freeText = symbol("avocado_rytm_free", FreeFn.self)
let connected = symbol("avocado_rytm_device_connected", IntFn.self), level = symbol("avocado_rytm_level", LevelFn.self)
let setLevel = symbol("avocado_rytm_set_level", SetLevelFn.self), destroy = symbol("avocado_rytm_destroy", DestroyFn.self)

_ = NSApplication.shared
NSApp.setActivationPolicy(.prohibited)
guard let panel = create(nil, nil, nil), let viewPointer = viewOf(panel) else { fail("create failed") }
let view = Unmanaged<NSView>.fromOpaque(viewPointer).takeUnretainedValue()
var width = 0.0, height = 0.0
nativeSize(panel, &width, &height)
print("native size: \(Int(width)) × \(Int(height)); device connected: \(connected(panel)); BD level: \(level(panel, 0))")

let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: height), styleMask: .borderless, backing: .buffered, defer: false)
window.contentView = view
func settle(_ seconds: TimeInterval) { RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds)) }
settle(0.5)

func render(_ name: String, scale: Double) {
    let size = NSSize(width: (width * scale).rounded(), height: (height * scale).rounded())
    window.setContentSize(size)
    view.frame = NSRect(origin: .zero, size: size)
    view.layoutSubtreeIfNeeded()
    settle(0.2)
    guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { fail("no bitmap for \(name)") }
    view.cacheDisplay(in: view.bounds, to: bitmap)
    let url = folder.appendingPathComponent(name + ".png")
    try? bitmap.representation(using: .png, properties: [:])?.write(to: url)
    print("rendered \(name).png at \(Int(bitmap.pixelsWide)) × \(Int(bitmap.pixelsHigh)) px (window \(Int(size.width)) × \(Int(size.height)) pt)")
}
render("panel-native", scale: 1)
render("panel-half", scale: 0.5)
render("panel-large", scale: 1.5)

guard let json = copyState(panel) else { fail("no state") }
let state = String(cString: json); freeText(json)
try? state.write(to: folder.appendingPathComponent("state.json"), atomically: true, encoding: .utf8)
print("state: \(state.count) bytes, keys: \((try? JSONSerialization.jsonObject(with: Data(state.utf8))) as? [String: Any] ?? [:])".prefix(600))
state.withCString { applyState(panel, $0) }
settle(0.2)
guard let again = copyState(panel) else { fail("no state after apply") }
let second = String(cString: again); freeText(again)
print(second == state ? "state round trip: identical" : "state round trip: DIFFERS\n\(second)")
setLevel(panel, 0, 64)
print("set BD level 64 → reads \(level(panel, 0)) (stays 100 with no Rytm port: the mixer only takes a value the machine accepted)")
nativeSize(panel, &width, &height)
print("native size after state: \(Int(width)) × \(Int(height))")
destroy(panel)
print("destroyed")
exit(0)
