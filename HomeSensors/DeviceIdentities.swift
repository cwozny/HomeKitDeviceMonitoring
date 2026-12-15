import Foundation
import os

/// Gives each device the same ID across launches.
///
/// The history files and the web page find the readings of a device by its ID. HomeKit can give all accessories new
/// identifiers, for example when the Mac starts again, and then the history of each device seemed to start again. A key
/// that doesn't change, such as the Matter node ID or the serial number of the device, keeps the first ID that the app
/// saved for the device. The keys and IDs are in device-ids.json, next to the history files.
@MainActor
final class DeviceIdentities
{
  /// One device: the identifier that HomeKit gives it now, and its stable key if it has one.
  struct Entry
  {
    var uniqueIdentifier: UUID
    var stableKey: String?
  }

  private let fileURL: URL?
  private var saved: [String: UUID] = [:]
  /// False after the file couldn't be read or moved aside, so that the app doesn't write over the saved IDs.
  private var canSave = true
  /// The keys whose new HomeKit identifier is already in the log for this launch.
  private var reported: Set<String> = []

  private static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "HomeSensors", category: "Devices")

  init(fileURL: URL?)
  {
    self.fileURL = fileURL
    load()
  }

  static func forLaunch() -> DeviceIdentities
  {
    DeviceIdentities(fileURL: ReadingHistory.defaultFolder()?.appendingPathComponent("device-ids.json"))
  }

  /// The stable key of a device, or nil if it has none. A Matter node ID comes first. Other devices use the serial
  /// number, together with the manufacturer and model, because two makers can use the same serial number.
  nonisolated static func stableKey(matterNodeID: UInt64?, serialNumber: String?, manufacturer: String?, model: String?) -> String?
  {
    if let matterNodeID, matterNodeID != 0
    {
      return "matter:\(matterNodeID)"
    }

    let serial = serialNumber?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    guard !serial.isEmpty else
    {
      return nil
    }

    return "serial:\(manufacturer ?? "")|\(model ?? "")|\(serial)"
  }

  /// The ID of each entry, in the same order. A known key gives its saved ID, and a new key saves HomeKit's identifier.
  /// An entry without a key keeps HomeKit's identifier. So does an entry whose key another entry also has, because
  /// then the key doesn't tell the devices apart.
  func ids(for entries: [Entry]) -> [UUID]
  {
    var counts: [String: Int] = [:]
    for entry in entries
    {
      if let key = entry.stableKey
      {
        counts[key, default: 0] += 1
      }
    }

    var added = false
    var result: [UUID] = []
    for entry in entries
    {
      guard let key = entry.stableKey, counts[key] == 1 else
      {
        result.append(entry.uniqueIdentifier)
        continue
      }

      if let id = saved[key]
      {
        if id != entry.uniqueIdentifier && !reported.contains(key)
        {
          reported.insert(key)
          Self.logger.notice("HomeKit gave \(key, privacy: .public) a new identifier. The device keeps its saved ID.")
        }

        result.append(id)
      }
      else
      {
        saved[key] = entry.uniqueIdentifier
        added = true
        Self.logger.notice("Saved the ID of a new device, \(key, privacy: .public)")
        result.append(entry.uniqueIdentifier)
      }
    }

    if added
    {
      save()
    }

    return result
  }

  private func load()
  {
    guard let fileURL, FileManager.default.fileExists(atPath: fileURL.path) else
    {
      return
    }

    do
    {
      let data = try Data(contentsOf: fileURL)
      let text = try JSONDecoder().decode([String: String].self, from: data)
      for (key, value) in text
      {
        if let id = UUID(uuidString: value)
        {
          saved[key] = id
        }
      }
    }
    catch
    {
      setAside(fileURL, error: error)
    }
  }

  /// Moves a file that the app can't read out of the way, so that the app doesn't write over it.
  private func setAside(_ url: URL, error: Error)
  {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = "yyyy-MM-dd-HHmmss"
    let name = url.deletingPathExtension().lastPathComponent + "-unreadable-" + formatter.string(from: .now) + "." + url.pathExtension
    do
    {
      try FileManager.default.moveItem(at: url, to: url.deletingLastPathComponent().appendingPathComponent(name))
      Self.logger.error("Couldn't read \(url.lastPathComponent, privacy: .public), so it moved to \(name, privacy: .public): \(error.localizedDescription, privacy: .public)")
    }
    catch
    {
      canSave = false
      Self.logger.error("Couldn't read \(url.lastPathComponent, privacy: .public) or move it aside. The app saves no device IDs until it starts again.")
    }
  }

  private func save()
  {
    guard canSave, let fileURL else
    {
      return
    }

    var text: [String: String] = [:]
    for (key, id) in saved
    {
      text[key] = id.uuidString
    }

    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    do
    {
      try encoder.encode(text).write(to: fileURL, options: .atomic)
    }
    catch
    {
      Self.logger.error("Couldn't save \(fileURL.lastPathComponent, privacy: .public): \(error.localizedDescription, privacy: .public)")
    }
  }
}
