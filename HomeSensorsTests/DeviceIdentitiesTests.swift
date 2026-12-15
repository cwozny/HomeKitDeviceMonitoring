import Foundation
import Testing
@testable import HomeSensors

@Suite("Device IDs")
@MainActor
struct DeviceIdentitiesTests
{
  /// A new folder for one test, so that tests don't share a file.
  private func makeFileURL() throws -> URL
  {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("DeviceIdentitiesTests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    return folder.appendingPathComponent("device-ids.json")
  }

  @Test("A device keeps its first ID when HomeKit gives it a new identifier")
  func keepsFirstID() throws
  {
    let identities = DeviceIdentities(fileURL: try makeFileURL())
    let first = UUID()
    let later = UUID()
    let before = identities.ids(for: [DeviceIdentities.Entry(uniqueIdentifier: first, stableKey: "matter:1")])
    let after = identities.ids(for: [DeviceIdentities.Entry(uniqueIdentifier: later, stableKey: "matter:1")])
    #expect(before == [first])
    #expect(after == [first])
  }

  @Test("The saved IDs stay when the app starts again")
  func keepsIDsAcrossLaunches() throws
  {
    let url = try makeFileURL()
    let first = UUID()
    _ = DeviceIdentities(fileURL: url).ids(for: [DeviceIdentities.Entry(uniqueIdentifier: first, stableKey: "serial:Maker|Model|123")])
    let ids = DeviceIdentities(fileURL: url).ids(for: [DeviceIdentities.Entry(uniqueIdentifier: UUID(), stableKey: "serial:Maker|Model|123")])
    #expect(ids == [first])
  }

  @Test("A device without a stable key, or with a key that another device also has, keeps HomeKit's identifier")
  func keepsIdentifierWithoutUsableKey() throws
  {
    let url = try makeFileURL()
    let identities = DeviceIdentities(fileURL: url)
    let entries = [
      DeviceIdentities.Entry(uniqueIdentifier: UUID(), stableKey: nil),
      DeviceIdentities.Entry(uniqueIdentifier: UUID(), stableKey: "serial:Maker|Bridge|1"),
      DeviceIdentities.Entry(uniqueIdentifier: UUID(), stableKey: "serial:Maker|Bridge|1"),
    ]
    let ids = identities.ids(for: entries)
    var expected: [UUID] = []
    for entry in entries
    {
      expected.append(entry.uniqueIdentifier)
    }

    #expect(ids == expected)
    #expect(!FileManager.default.fileExists(atPath: url.path))
  }

  @Test("A file that the app can't read moves aside, and the app saves new IDs in a new file")
  func setsAsideUnreadableFile() throws
  {
    let url = try makeFileURL()
    try Data("not JSON".utf8).write(to: url)
    let identities = DeviceIdentities(fileURL: url)
    let first = UUID()
    let ids = identities.ids(for: [DeviceIdentities.Entry(uniqueIdentifier: first, stableKey: "matter:7")])
    let names = try FileManager.default.contentsOfDirectory(atPath: url.deletingLastPathComponent().path)
    var setAside = 0
    for name in names
    {
      if name.hasPrefix("device-ids-unreadable-")
      {
        setAside += 1
      }
    }

    let reloaded = DeviceIdentities(fileURL: url).ids(for: [DeviceIdentities.Entry(uniqueIdentifier: UUID(), stableKey: "matter:7")])
    #expect(ids == [first])
    #expect(setAside == 1)
    #expect(reloaded == [first])
  }

  @Test("The stable key is the Matter node ID first, then the serial number with the maker and model")
  func stableKeys()
  {
    let matter = DeviceIdentities.stableKey(matterNodeID: 42, serialNumber: "123", manufacturer: "Maker", model: "Model")
    let serial = DeviceIdentities.stableKey(matterNodeID: 0, serialNumber: " 123 ", manufacturer: "Maker", model: "Model")
    let none = DeviceIdentities.stableKey(matterNodeID: nil, serialNumber: "  ", manufacturer: "Maker", model: "Model")
    #expect(matter == "matter:42")
    #expect(serial == "serial:Maker|Model|123")
    #expect(none == nil)
  }
}
