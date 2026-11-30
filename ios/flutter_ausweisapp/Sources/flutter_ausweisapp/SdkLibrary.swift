import Foundation

/// The C API of the AusweisApp SDK (`AusweisApp.h`), opened at runtime.
///
/// The SDK's binary needs iOS 17: it uses functions of the system libraries
/// that iOS 16 lacks. A library the app loads at launch with such gaps ends
/// the launch on iOS 16. So the app does not load the SDK at launch (see the
/// linker settings in `Package.swift`), and the plugin opens the embedded
/// framework itself, on iOS 17 or newer and only once a start needs it.
struct SdkLibrary {
  typealias Callback = @convention(c) (UnsafePointer<CChar>?) -> Void

  let initialize: @convention(c) (Callback?, UnsafePointer<CChar>?) -> Bool
  let shutdown: @convention(c) () -> Void
  let isRunning: @convention(c) () -> Bool
  let send: @convention(c) (UnsafePointer<CChar>?) -> Void

  /// Whether the system can run the SDK.
  static var systemSupported: Bool {
    if #available(iOS 17, *) { return true }
    return false
  }

  /// The opened SDK; `nil` before iOS 17, or if the framework cannot be
  /// opened. Opened on first use.
  static let shared: SdkLibrary? = open()

  private static func open() -> SdkLibrary? {
    guard systemSupported,
      // The install name of the embedded framework; the app's run path
      // search paths resolve @rpath to its Frameworks folder.
      let handle = dlopen("@rpath/AusweisApp2.framework/AusweisApp2", RTLD_NOW)
    else { return nil }
    func function<T>(_ name: String, _ type: T.Type) -> T? {
      dlsym(handle, name).map { unsafeBitCast($0, to: type) }
    }
    guard
      let initialize = function(
        "ausweisapp_init",
        (@convention(c) (Callback?, UnsafePointer<CChar>?) -> Bool).self),
      let shutdown = function("ausweisapp_shutdown", (@convention(c) () -> Void).self),
      let isRunning = function("ausweisapp_is_running", (@convention(c) () -> Bool).self),
      let send = function(
        "ausweisapp_send", (@convention(c) (UnsafePointer<CChar>?) -> Void).self)
    else { return nil }
    return SdkLibrary(
      initialize: initialize, shutdown: shutdown, isRunning: isRunning, send: send)
  }
}
