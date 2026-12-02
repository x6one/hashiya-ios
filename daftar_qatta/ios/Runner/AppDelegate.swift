import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, UIDocumentPickerDelegate {
  private var pending: FlutterResult?
  private var exportFolder: URL?
  private let queue = DispatchQueue(label: "app.daftar.local-files")

  override func application(_ application: UIApplication,
    didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
    GeneratedPluginRegistrant.register(with: self)
    if let controller = window?.rootViewController as? FlutterViewController {
      FlutterMethodChannel(name: "daftar/local", binaryMessenger: controller.binaryMessenger)
        .setMethodCallHandler { [weak self] call, result in
          self?.handle(call, result: result)
        }
    }
    return super.application(application, didFinishLaunchingWithOptions: options)
  }

  private func storeURL() throws -> URL {
    let dir = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
      appropriateFor: nil, create: true)
    return dir.appendingPathComponent("ledger-v1.json")
  }
  private func error(_ result: FlutterResult, _ e: Error) {
    result(FlutterError(code: "local_file", message: e.localizedDescription, details: nil))
  }
  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "openUrl":
      guard let text = call.arguments as? String, let url = URL(string: text),
            url.scheme == "https", url.host == "x6one.github.io" else {
        result(false); return
      }
      UIApplication.shared.open(url, options: [:]) { opened in result(opened) }
    case "preferences":
      result(["reduceMotion": UIAccessibility.isReduceMotionEnabled,
              "reduceTransparency": UIAccessibility.isReduceTransparencyEnabled])
    case "load", "save":
      queue.async {
        do {
          let url = try self.storeURL()
          var value: String?
          if call.method == "save" {
            guard let raw = call.arguments as? String else { throw CocoaError(.fileWriteUnknown) }
            try Data(raw.utf8).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
          } else {
            do { value = try String(contentsOf: url, encoding: .utf8) }
            catch let e as NSError where e.domain == NSCocoaErrorDomain && e.code == NSFileReadNoSuchFileError { value = nil }
          }
          let output = value
          DispatchQueue.main.async { result(output) }
        } catch { DispatchQueue.main.async { self.error(result, error) } }
      }
    case "shareImages":
      guard pending == nil, let root = window?.rootViewController, root.presentedViewController == nil else {
        result(FlutterError(code: "busy", message: "Share sheet busy", details: nil)); return
      }
      guard let args = call.arguments as? [String: Any],
            let images = args["images"] as? [FlutterStandardTypedData], !images.isEmpty else {
        result(FlutterError(code: "invalid_images", message: "No images to share", details: nil)); return
      }
      let title = args["title"] as? String ?? "دفتر القطه"
      pending = result
      queue.async {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        do {
          try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
          var files: [URL] = []
          for (index, image) in images.enumerated() {
            let file = folder.appendingPathComponent("Daftar-Qatta-Statement-\(index + 1).png")
            try image.data.write(to: file, options: .atomic)
            files.append(file)
          }
          let attachments = files
          DispatchQueue.main.async {
            guard root.presentedViewController == nil else {
              self.pending = nil
              try? FileManager.default.removeItem(at: folder)
              result(FlutterError(code: "busy", message: "Share sheet busy", details: nil))
              return
            }
            let sheet = UIActivityViewController(activityItems: attachments, applicationActivities: nil)
            sheet.title = title
            sheet.completionWithItemsHandler = { _, completed, _, failure in
              self.pending = nil
              try? FileManager.default.removeItem(at: folder)
              if let failure = failure { self.error(result, failure) }
              else { result(completed) }
            }
            sheet.popoverPresentationController?.sourceView = root.view
            sheet.popoverPresentationController?.sourceRect = CGRect(x: root.view.bounds.midX, y: root.view.bounds.maxY - 1, width: 1, height: 1)
            root.present(sheet, animated: true)
          }
        } catch {
          try? FileManager.default.removeItem(at: folder)
          DispatchQueue.main.async { self.pending = nil; self.error(result, error) }
        }
      }
    case "import", "export":
      guard pending == nil, let root = window?.rootViewController, root.presentedViewController == nil else {
        result(FlutterError(code: "busy", message: "File chooser busy", details: nil)); return
      }
      do {
        let picker: UIDocumentPickerViewController
        if call.method == "export" {
          guard let raw = call.arguments as? String else { throw CocoaError(.fileWriteUnknown) }
          let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
          try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
          exportFolder = dir
          let file = dir.appendingPathComponent("Daftar-Qatta-Backup.json")
          try Data(raw.utf8).write(to: file, options: .atomic)
          picker = UIDocumentPickerViewController(url: file, in: .exportToService)
        } else {
          picker = UIDocumentPickerViewController(documentTypes: ["public.json"], in: .import)
        }
        pending = result
        picker.delegate = self
        picker.isModalInPresentation = true
        root.present(picker, animated: true)
      } catch { cleanup(); self.error(result, error) }
    default: result(FlutterMethodNotImplemented)
    }
  }
  private func cleanup() {
    if let folder = exportFolder { try? FileManager.default.removeItem(at: folder) }
    exportFolder = nil
    pending = nil
  }
  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    let callback = pending
    let exporting = exportFolder != nil
    cleanup()
    if exporting { callback?(false) } else { callback?(nil) }
  }
  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    guard let callback = pending else { return }
    if exportFolder != nil { cleanup(); callback(true); return }
    cleanup()
    guard let url = urls.first else { callback(nil); return }
    queue.async {
      let access = url.startAccessingSecurityScopedResource()
      defer { if access { url.stopAccessingSecurityScopedResource() } }
      do {
        let raw = try String(contentsOf: url, encoding: .utf8)
        DispatchQueue.main.async { callback(raw) }
      } catch { DispatchQueue.main.async { self.error(callback, error) } }
    }
  }
}
