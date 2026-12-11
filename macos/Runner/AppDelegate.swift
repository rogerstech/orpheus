import Cocoa
import FlutterMacOS
import UniformTypeIdentifiers

@main
class AppDelegate: FlutterAppDelegate {
  /// Files opened from Finder before Dart asked for them (cold start).
  var pendingFiles: [String] = []
  var filesChannel: FlutterMethodChannel?
  var dartReady = false

  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return true
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }

  // Double-click / "Open With" / drop on the Dock icon.
  override func application(_ application: NSApplication, open urls: [URL]) {
    let paths = urls.filter { $0.isFileURL }.map { $0.path }
    if paths.isEmpty { return }
    if dartReady, let ch = filesChannel {
      ch.invokeMethod("open", arguments: paths)
      mainFlutterWindow?.makeKeyAndOrderFront(nil)
    } else {
      pendingFiles.append(contentsOf: paths)
    }
  }

  func attachFilesChannel(_ messenger: FlutterBinaryMessenger) {
    let ch = FlutterMethodChannel(name: "orpheus/files", binaryMessenger: messenger)
    ch.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { return }
      switch call.method {
      case "takePending":
        self.dartReady = true
        result(self.pendingFiles)
        self.pendingFiles.removeAll()
      case "makeDefault":
        let exts = ((call.arguments as? [String: Any])?["extensions"] as? [String]) ?? []
        self.makeDefault(exts, result: result)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    filesChannel = ch
  }

  /// Sets Orpheus as the default app for each extension. Returns the ones macOS refused.
  private func makeDefault(_ exts: [String], result: @escaping FlutterResult) {
    let app = Bundle.main.bundleURL
    var seen = Set<String>()
    var jobs: [(String, UTType)] = []
    for e in exts {
      guard let t = UTType(filenameExtension: e), !seen.contains(t.identifier) else { continue }
      seen.insert(t.identifier)
      jobs.append((e, t))
    }
    var failed: [String] = []
    let group = DispatchGroup()
    let lock = NSLock()
    for (e, t) in jobs {
      group.enter()
      NSWorkspace.shared.setDefaultApplication(at: app, toOpen: t) { err in
        if err != nil { lock.lock(); failed.append(e); lock.unlock() }
        group.leave()
      }
    }
    group.notify(queue: .main) { result(failed.sorted()) }
  }
}
