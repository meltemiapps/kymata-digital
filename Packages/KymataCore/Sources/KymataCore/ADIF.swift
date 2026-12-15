// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

public struct QSORecord: Sendable, Equatable {
    public var call, stationCallsign, talkgroup, name, comment: String
    public var mode: RadioMode
    public var start, end: Date
    public var rstSent, rstReceived: String
    public var dmrID: Int?

    public init(call: String, stationCallsign: String, mode: RadioMode, talkgroup: String = "", name: String = "",
                comment: String = "", start: Date, end: Date, rstSent: String = "59", rstReceived: String = "59",
                dmrID: Int? = nil) {
        self.call = call; self.stationCallsign = stationCallsign; self.mode = mode; self.talkgroup = talkgroup
        self.name = name; self.comment = comment; self.start = start; self.end = end
        self.rstSent = rstSent; self.rstReceived = rstReceived; self.dmrID = dmrID
    }
}

/// ADIF 3.1.4 (.adi) writer.
public enum ADIF {
    /// A data specifier. ADI String fields hold printable ASCII only, so other text is transliterated,
    /// which also keeps the declared length equal to the byte count.
    static func field(_ name: String, _ value: String) -> String {
        let latin = value.applyingTransform(.toLatin, reverse: false)?
            .applyingTransform(.stripCombiningMarks, reverse: false) ?? value
        let ascii = String(latin.unicodeScalars.map { (32...126).contains($0.value) ? Character($0) : "?" })
        return ascii.isEmpty ? "" : "<\(name):\(ascii.utf8.count)>\(ascii) "
    }

    static func stamp(_ date: Date, _ format: String) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = format
        return f.string(from: date)
    }

    public static func record(_ q: QSORecord) -> String {
        var s = field("CALL", q.call.uppercased())
        s += field("QSO_DATE", stamp(q.start, "yyyyMMdd")) + field("TIME_ON", stamp(q.start, "HHmmss"))
        s += field("QSO_DATE_OFF", stamp(q.end, "yyyyMMdd")) + field("TIME_OFF", stamp(q.end, "HHmmss"))
        s += field("MODE", "DIGITALVOICE") + field("SUBMODE", q.mode.adifSubmode ?? "")
        s += field("RST_SENT", q.rstSent) + field("RST_RCVD", q.rstReceived)
        s += field("STATION_CALLSIGN", q.stationCallsign.uppercased()) + field("NAME", q.name)
        // A contact made over the internet carries no band, and PROP_MODE says why.
        s += field("PROP_MODE", "INTERNET")
        s += field("APP_KYMATADIGITAL_TALKGROUP", q.talkgroup)
        if q.mode.adifSubmode == nil { s += field("APP_KYMATADIGITAL_MODE", q.mode.shortName) }
        if let id = q.dmrID { s += field("APP_KYMATADIGITAL_DMR_ID", String(id)) }
        s += field("COMMENT", q.comment)
        return s + "<EOR>\r\n"
    }

    public static func document(_ records: [QSORecord], version: String, created: Date = .now) -> String {
        "Kymata Digital log export\r\n" + field("ADIF_VER", "3.1.4") + field("PROGRAMID", "KymataDigital")
            + field("PROGRAMVERSION", version) + field("CREATED_TIMESTAMP", stamp(created, "yyyyMMdd HHmmss"))
            + "<EOH>\r\n" + records.map(record).joined()
    }
}
