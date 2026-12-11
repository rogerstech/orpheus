import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    // Orpheus is always dark: dark title bar, dark window before the first frame.
    self.appearance = NSAppearance(named: .darkAqua)
    self.backgroundColor = NSColor(srgbRed: 0x0B / 255.0, green: 0x0C / 255.0, blue: 0x0F / 255.0, alpha: 1)
    self.titlebarAppearsTransparent = true
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)
    (NSApp.delegate as? AppDelegate)?.attachFilesChannel(flutterViewController.engine.binaryMessenger)

    super.awakeFromNib()
  }
}
