import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    self.contentViewController = flutterViewController

    // The UI is the mobile layout (single column, phone-shaped panels), so the
    // desktop window opens at a phone-like size instead of the 800x600 default
    // that leaves the cabinet stretched. Content still scales on resize.
    self.setContentSize(NSSize(width: 430, height: 932))
    self.minSize = NSSize(width: 360, height: 640)
    self.center()

    RegisterGeneratedPlugins(registry: flutterViewController)

    super.awakeFromNib()
  }
}
