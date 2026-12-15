// SPDX-License-Identifier: GPL-3.0-or-later
import CoreTransferable
import Foundation
import KymataCore
import SwiftData
import UniformTypeIdentifiers

@Model
final class QSO {
    var call: String = ""
    var stationCallsign: String = ""
    var modeName: String = RadioMode.m17.rawValue
    var talkgroup: String = ""
    var name: String = ""
    var comment: String = ""
    var rstSent: String = "59"
    var rstReceived: String = "59"
    var dmrID: Int?
    var start: Date = Date.now
    var end: Date = Date.now

    init(call: String, stationCallsign: String, mode: RadioMode, talkgroup: String, comment: String = "", dmrID: Int? = nil, start: Date, end: Date) {
        self.call = call; self.stationCallsign = stationCallsign; modeName = mode.rawValue
        self.talkgroup = talkgroup; self.comment = comment; self.dmrID = dmrID; self.start = start; self.end = end
    }
    var mode: RadioMode {
        get { RadioMode(rawValue: modeName) ?? .m17 }
        set { modeName = newValue.rawValue }
    }
    var record: QSORecord {
        QSORecord(call: call, stationCallsign: stationCallsign, mode: mode, talkgroup: talkgroup, name: name, comment: comment,
                  start: start, end: end, rstSent: rstSent, rstReceived: rstReceived, dmrID: dmrID)
    }
    func matches(_ text: String) -> Bool {
        text.isEmpty || [call, name, talkgroup, comment].contains { $0.localizedStandardContains(text) }
    }
}

/// The logbook as an .adi file for the share sheet.
struct ADIFFile: Transferable {
    let records: [QSORecord], version: String
    static let type = UTType(filenameExtension: "adi", conformingTo: .plainText) ?? .plainText

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: type) { SentTransferredFile(try $0.write()) }
    }
    func write() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: "adif", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: "KymataDigital-\(Date.now.formatted(.iso8601.year().month().day().dateSeparator(.omitted))).adi")
        try Data(ADIF.document(records, version: version).utf8).write(to: url, options: [.atomic, .completeFileProtection])
        return url
    }
}

extension Bundle {
    var version: String { infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0" }
    var build: String { infoDictionary?["CFBundleVersion"] as? String ?? "1" }
}
