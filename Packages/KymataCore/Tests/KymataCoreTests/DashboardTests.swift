// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import Testing
@testable import KymataCore

/// Markup as Pi-Star_DV_Dash's mmdvmhost/lh.php and repeaterinfo.php write it.
enum DashboardSample {
    static let lastHeard = """
    <b>Gateway Activity</b>
      <table>
        <tr>
          <th><a class="tooltip" href="#">Time (GMT)<span><b>Time in GMT time zone</b></span></a></th>
          <th><a class="tooltip" href="#">Mode<span><b>Transmitted Mode</b></span></a></th>
          <th style="min-width:14ch"><a class="tooltip" href="#">Callsign<span><b>Callsign</b></span></a></th>
          <th><a class="tooltip" href="#">Target<span><b>Target, D-Star Reflector, DMR Talk Group etc</b></span></a></th>
          <th><a class="tooltip" href="#">Src<span><b>Received from source</b></span></a></th>
          <th><a class="tooltip" href="#">Dur(s)<span><b>Duration in Seconds</b></span></a></th>
          <th><a class="tooltip" href="#">Loss<span><b>Packet Loss</b></span></a></th>
          <th><a class="tooltip" href="#">BER<span><b>Bit Error Rate</b></span></a></th>
        </tr>
    <tr><td align="left">00:36:41 Dec 16th</td><td align="left">DMR TS2</td><td align="left"><div style="float:left;"><a href="https://database.radioid.net/database/view?callsign=KJ5ORE" target="_blank">KJ5ORE</a></div> <div style="text-align:right;">&#40;<a href="https://aprs.fi/#!call=KJ5ORE*" target="_blank">GPS</a>&#41;</div></td><td align="left">TG&nbsp;91</td><td>Net</td><td colspan ="3" style="background:#f33;">TX 7+ sec</td></tr>
    <tr><td align="left">00:35:59 Dec 16th</td><td align="left">DMR TS2</td><td align="left"><div style="float:left;"><a href="https://database.radioid.net/database/view?callsign=CA3ILI" target="_blank">CA3ILI</a></div> <div style="text-align:right;">&#40;<a href="https://aprs.fi/#!call=CA3ILI*" target="_blank">GPS</a>&#41;</div></td><td align="left">TG&nbsp;91</td><td>Net</td><td>12.4</td><td>0%</td><td>0.0%</td></tr>
    <tr><td align="left">00:35:10 Dec 16th</td><td align="left">DMR TS2</td><td align="left"><div style="float:left;"><a href="https://www.qrz.com/db/M0DEMO" target="_blank">M0DEMO</a></div> <div style="text-align:right;">&#40;<a href="https://aprs.fi/#!call=M0DEMO*" target="_blank">GPS</a>&#41;</div></td><td align="left">TG&nbsp;91</td><td style="background:#1d1;">RF</td><td>4.1</td><td style="background:#1d1;">1%</td><td style="background:#1d1;">0.3%</td></tr>
    <tr><td align="left">00:34:00 Dec 16th</td><td align="left">DMR TS2</td><td align="left"><a href="https://database.radioid.net/database/view?id=123456" target="_blank">123456</a></td><td align="left">TG&nbsp;9</td><td>Net</td><td colspan ="3" style="background:#1d1;">DMR Data</td></tr>
    <tr><td align="left">00:33:00 Dec 16th</td><td align="left">D-Star</td><td align="left"><div style="float:left;"><a href="https://www.qrz.com/db/SV9ABC" target="_blank">SV9ABC</a>/ID51</div> <div style="text-align:right;">&#40;<a href="https://aprs.fi/#!call=SV9ABC*" target="_blank">GPS</a>&#41;</div></td><td align="left">CQCQCQ  </td><td>Net</td><td>3.0</td><td>0%</td><td>0.0%</td></tr>

      </table>
    """

    /// As the W0CHP dashboard that became WPSD writes it: country and name columns, mode after them.
    static let wpsdLastHeard = """
      <table>
        <tr>
          <th width="250px"><a class="tooltip" href="#">Time (EST)<span><b>Time in EST time zone</b></span></a></th>
          <th width="85px"><a class="tooltip" href="#">Callsign<span><b>Callsign</b></span></a></th>
          <th width="50px"><a class="tooltip" href="#">Country<span><b>Country</b></span></a></th>
          <th class="noMob"><a class="tooltip" href="#">Name<span><b>Name</b></span></a></th>
          <th><a class="tooltip" href="#">Mode<span><b>Transmitted Mode</b></span></a></th>
          <th><a class="tooltip" href="#">Target<span><b>Target, D-Star Reflector, DMR Talk Group etc</b></span></a></th>
          <th><a class="tooltip" href="#">Src<span><b>Received from source</b></span></a></th>
          <th><a class="tooltip" href="#">Dur(s)<span><b>Duration in Seconds</b></span></a></th>
          <th class="noMob"><a class="tooltip" href="#">Loss<span><b>Packet Loss</b></span></a></th>
          <th class="noMob"><a class="tooltip" href="#">BER<span><b>Bit Error Rate</b></span></a></th>
        </tr>
    <tr><td align="left" title='Row #1'>07:36:41 PM Dec 15</td><td align="left"><a href="http://www.qrz.com/db/KJ5ORE" target="_blank">KJ5ORE</a></td><td><a class='tooltip' href="http://www.qrz.com/db/KJ5ORE" target="_blank"><div style='padding: 0 12px;'><img src='/images/flags/us.png' alt='' style='height:18px;' /></div><span>United States</span></a></td><td align='left' class='noMob'>Robert</td><td align="left">DMR TS2</td><td align="left">TG&nbsp;91</td><td>Net</td><td colspan="3" style="background:#d11141;color:#fff;">TX 7+ sec</td></tr>
    <tr><td align="left" title='Row #2'>07:36:00 PM Dec 15</td><td class='noMob' align="left">123456</td><td align="left" colspan='2'>&nbsp</td><td align="left">DMR TS2</td><td align="left">TG&nbsp;9</td><td>Net</td><td class='noMob' colspan ="3" style="background:#00718F;color:#fff;">DMR Data</td></tr>
    <tr><td align="left" title='Row #3'>07:35:10 PM Dec 15</td><td align="left"><a href="http://www.qrz.com/db/M0DEMO" target="_blank">M0DEMO</a></td><td> </td><td align='left' class='noMob'>Evan</td><td align="left">DMR TS2</td><td align="left">TG&nbsp;91</td><td><span style='color:#b00;font-weight:bold;'>RF</span></td><td>4.1</td><td class='noMob'>1%</td><td class='noMob'><span style='color:#0b0;font-weight:bold'>0.3%</span></td></tr>
      </table>
    """

    static let wpsdRadio = """
    <div class="divTable">
      <div class="divTableBody">
        <div class="divTableRow center">
          <div class="divTableHeadCell" style="width:250px;">Radio Status</div>
          <div class="divTableHeadCell">TX Freq.</div>
          <div class="divTableHeadCell">RX Freq.</div>
          <div class="divTableHeadCell">Radio Mode</div>
          <div class="divTableHeadCell">Modem Firmware</div>
        </div>
        <div class="divTableRow center">
          <div class="divTableCell middle cell_content" style="background:#ffc425;color:#000000;font-weight:bold;padding:2px;">Standby: DMR</div>
          <div class="divTableCell cell_content middle" style="background: inherit;">438.800000 MHz</div>
          <div class="divTableCell cell_content middle" style="background: inherit;">438.800000 MHz</div>
          <div class="divTableCell cell_content middle" style="background: inherit;">Simplex</div>
          <div class="divTableCell cell_content middle" style="background: inherit;">MMDVM_HS:1.6.1</div>
        </div>
      </div>
    </div>
    """

    static let status = """
    <table>
    <tr><th colspan="2">Radio Info</th></tr>
    <tr><th>Trx</th><td style="background:#f93;">Listening DMR</td></tr>
    <tr><th>Tx</th><td style="background: #ffffff;">438.800000 MHz</td></tr>
    <tr><th>Rx</th><td style="background: #ffffff;">438.800000 MHz</td></tr>
    <tr><th>FW</th><td style="background: #ffffff;">DVMEGA:3.29</td></tr>
    </table>
    <table>
    <tr><th colspan="2">DMR Repeater</th></tr>
    <tr><th>DMR ID</th><td style="background: #ffffff;">123456</td></tr>
    <tr><th>DMR CC</th><td style="background: #ffffff;">1</td></tr>
    </table>
    """
}

@Suite struct DashboardTests {
    @Test func readsEveryKindOfRow() {
        let rows = PiStarDashboard.parseLastHeard(DashboardSample.lastHeard)
        #expect(rows.map(\.callsign) == ["KJ5ORE", "CA3ILI", "M0DEMO", "123456", "SV9ABC/ID51"])
        #expect(rows[0].isLive && rows[0].talkgroup == 91 && rows[0].mode == "DMR TS2" && rows[0].source == "Net")
        #expect(rows[1].duration == 12.4 && !rows[1].isLive && rows[1].ber == "0.0%")
        #expect(rows[2].isRF && rows[2].loss == "1%")
        #expect(rows[3].isData && !rows[3].isLive && rows[3].talkgroup == 9)
        #expect(rows[4].target == "CQCQCQ" && rows[4].talkgroup == nil)
    }
    @Test func readsTheRadioPanel() {
        let s = PiStarDashboard.parseStatus(DashboardSample.status)
        #expect(s == HotspotStatus(state: "Listening DMR", tx: "438.800000 MHz", rx: "438.800000 MHz", firmware: "DVMEGA:3.29", dmrID: "123456", colorCode: "1"))
        #expect(PiStarDashboard.parseStatus("<html>Not found</html>") == nil)
    }
    @Test func acceptsTheAddressAsPeopleTypeIt() {
        #expect(PiStarDashboard.lastHeardURL("192.168.1.233")?.absoluteString == "http://192.168.1.233/mmdvmhost/lh.php")
        #expect(PiStarDashboard.statusURL(" http://pi-star.local/ ")?.absoluteString == "http://pi-star.local/mmdvmhost/repeaterinfo.php")
        #expect(PiStarDashboard.lastHeardURL("pi-star:8080")?.absoluteString == "http://pi-star:8080/mmdvmhost/lh.php")
        #expect(PiStarDashboard.lastHeardURL("") == nil)
        #expect(PiStarDashboard.lastHeardURL("a b") == nil)
    }
    @Test func emptyTableMeansQuiet() {
        #expect(PiStarDashboard.parseLastHeard("<table><tr><th>Time</th></tr></table>").isEmpty)
    }

    @Test func readsTheWPSDLayout() {
        let rows = PiStarDashboard.parseLastHeard(DashboardSample.wpsdLastHeard)
        #expect(rows.map(\.callsign) == ["KJ5ORE", "123456", "M0DEMO"])
        #expect(rows[0].isLive && rows[0].target == "TG 91" && rows[0].mode == "DMR TS2")
        #expect(rows[1].isData)
        #expect(rows[2].duration == 4.1 && rows[2].isRF && rows[2].ber == "0.3%")
        #expect(PiStarDashboard.parseStatus(DashboardSample.wpsdRadio) == HotspotStatus(state: "Standby: DMR", tx: "438.800000 MHz", rx: "438.800000 MHz", firmware: "MMDVM_HS:1.6.1"))
    }
    @Test func tellsPiStarFromWPSD() {
        let p = PiStarDashboard.identify(home: "<html><head><title>M0DEMO - Digital Voice Dashboard</title></head><h1>Pi-Star Digital Voice Dashboard for M0DEMO</h1>")
        #expect(p.kind == .piStar && p.callsign == "M0DEMO")
        let w = PiStarDashboard.identify(home: "<title>W1AW - Digital Voice Dashboard</title> WPSD by W0CHP")
        #expect(w.kind == .wpsd && w.callsign == "W1AW")
    }
    @Test func openSpotLoginDigestMatchesSharkRFsExample() {
        #expect(OpenSpotAPI.digest(token: "1f9a8b7c", password: "passw0rd") == "2c476e1191ac5d38f72d9b00aca1c1a64aebe991de8c2c4806e413016844e6be")
    }
    @Test func readsOpenSpotCalls() {
        let json = try? JSONSerialization.jsonObject(with: Data(#"{"status":1,"callinfo":[["91","2161005",1096],["91","2161005",1088]]}"#.utf8))
        let calls = OpenSpotAPI.calls(json)
        #expect(calls.count == 2)
        #expect(calls[0].isStart && calls[0].mode == "DMR TS2" && calls[0].target == "TG 91" && !calls[0].isRF)
        #expect(!calls[1].isStart)
        #expect(OpenSpotAPI.mhz(433450000) == "433.450000 MHz")
    }
    @Test func scansOnlyTheLocalNetwork() {
        let ip: UInt32 = 0xC0A8_01C8 // 192.168.1.200
        let list = HotspotFinder.addresses(ip: ip, mask: 0xFFFF_FF00)
        #expect(list.count == 254 && list.first == "192.168.1.1" && list.last == "192.168.1.254")
        // A wider network is cut down to this device's own /24.
        #expect(HotspotFinder.addresses(ip: ip, mask: 0xFFFF_0000).count == 254)
    }
}

@Suite struct HotspotReportTests {
    /// Run by hand against a stand-in: KYMATA_REPORT_HOST=127.0.0.1 swift test --filter HotspotReportTests
    @Test(.enabled(if: ProcessInfo.processInfo.environment["KYMATA_REPORT_HOST"] != nil))
    func recordsEveryPage() async {
        let host = ProcessInfo.processInfo.environment["KYMATA_REPORT_HOST"]!
        let r = await HotspotReport.make(kind: .piStar, host: host, password: "", app: "test")
        print(r.prefix(600))
        #expect(r.contains("===== /mmdvmhost/lh.php\nHTTP 200") && r.contains("Listening DMR") && r.contains("calls"))
    }
}

/// Copied from an idle Pi-Star 4.1.10 hotspot (dashboard 20260220): the Trx cell is blank and
/// one attribute is malformed, exactly as the hotspot sent it.
enum RealPiStar {
    static let repeaterInfo = """
    <table>
      <tr><th colspan="2">Modes Enabled</th></tr>
      <tr><td style="background:#606060; color:#b0b0b0;" aria-disabled="true>">D-Star</td>
    <td style="background:#0b0; color:#030; width:50%;">DMR</td>
    </tr>
      <tr><td style="background:#606060; color:#b0b0b0;" aria-disabled="true>">YSF</td>
    <td style="background:#606060; color:#b0b0b0;" aria-disabled="true>">P25</td>
    </tr>
    </table>
    <br />
    <table>
      <tr><th colspan="2">Network Status</th></tr>
      <tr><td style="background:#606060; color:#b0b0b0;" aria-disabled="true>">D-Star Net</td>
    <td style="background:#0b0; color:#030; width:50%;">DMR Net</td>
    </tr>
    </table>
    <br />
    <table>
    <tr><th colspan="2">Radio Info</th></tr>
    <tr><th>Trx</th><td></td></tr>
    <tr><th>Tx</th><td style="background: #ffffff;">438.800000 MHz</td></tr>
    <tr><th>Rx</th><td style="background: #ffffff;">438.800000 MHz</td></tr>
    <tr><th>FW</th><td style="background: #ffffff;">HS_Hat:v1.5.2</td></tr>
    <tr><th>TCXO</th><td style="background: #ffffff;">14.7456 MHz</td></tr>
    </table>
    <br />
    <table>
    <tr><th colspan="2">DMR Repeater</th></tr>
    <tr><th>DMR ID</th><td style="background: #ffffff;">123456</td></tr>
    <tr><th>DMR CC</th><td style="background: #ffffff;">1</td></tr>
    <tr><th>TS1</th><td style="background:#606060; color:#b0b0b0;">disabled</td></tr>
    <tr><th>TS2</th><td style="background:#0b0;">enabled</td></tr>
    <tr><th colspan="2">DMR Master</th></tr>
    <tr><td  style="background: #ffffff;" colspan="2">BM 2341 United Ki..</td></tr>
    </table>
    """
    /// The real heading row, with one call added in the row layout Pi-Star's lh.php writes.
    static let lastHeard = """
    <b>Gateway Activity</b>
    <table>
      <tr>
        <th><a class="tooltip" href="#">Time (GMT)<span><b>Time in GMT time zone</b></span></a></th>
        <th><a class="tooltip" href="#">Mode<span><b>Transmitted Mode</b></span></a></th>
        <th style="min-width:14ch"><a class="tooltip" href="#">Callsign<span><b>Callsign</b></span></a></th>
        <th><a class="tooltip" href="#">Target<span><b>Target, D-Star Reflector, DMR Talk Group etc</b></span></a></th>
        <th><a class="tooltip" href="#">Src<span><b>Received from source</b></span></a></th>
        <th><a class="tooltip" href="#">Dur(s)<span><b>Duration in Seconds</b></span></a></th>
        <th><a class="tooltip" href="#">Loss<span><b>Packet Loss</b></span></a></th>
        <th><a class="tooltip" href="#">BER<span><b>Bit Error Rate</b></span></a></th>
      </tr>
      <tr><td align="left">07:41:02 Dec 16th</td><td align="left">DMR Slot 2</td><td align="left"><a href="https://www.qrz.com/db/G4ABC" target="_blank">G4ABC</a></td><td align="left">TG&nbsp;91</td><td>Net</td><td>4.2</td><td>0%</td><td>0.0%</td></tr>
    </table>
    """
}

@Suite struct RealPiStarTests {
    @Test func readsAnIdleHotspot() throws {
        let s = try #require(PiStarDashboard.parseStatus(RealPiStar.repeaterInfo))
        #expect(s.isIdle && s.tx == "438.800000 MHz" && s.dmrID == "123456" && s.colorCode == "1" && s.firmware == "HS_Hat:v1.5.2")
        #expect(s.master == "BM 2341 United Ki.." && s.modes == ["DMR"])
    }
    @Test func readsCallsUnderTooltipHeadings() throws {
        let h = PiStarDashboard.parseLastHeard(RealPiStar.lastHeard)
        let c = try #require(h.first)
        #expect(h.count == 1 && c.callsign == "G4ABC" && c.talkgroup == 91 && c.target == "TG 91" && c.duration == 4.2 && !c.isRF)
    }
    @Test func anEmptyTableIsQuiet() {
        #expect(PiStarDashboard.parseLastHeard(RealPiStar.lastHeard.split(separator: "\n").filter { !$0.contains("G4ABC") }.joined(separator: "\n")).isEmpty)
    }
}

@Suite struct AMBESetupTests {
    @Test func asksTheChipItsName() {
        #expect(AMBEPacket.productID == [0x61, 0x00, 0x01, 0x00, 0x30])
        let reply: [UInt8] = [0x61, 0x00, 0x0B, 0x00, 0x30] + Array("AMBE3000R".utf8) + [0]
        #expect(AMBEPacket.productName(reply) == "AMBE3000R")
        #expect(AMBEPacket.productName([0x61, 0x00, 0x01, 0x00, 0x39]) == nil)
    }
    @Test func picksTheHotspotsOwnMasterFirst() throws {
        let list = try JSONDecoder().decode([BrandMeisterMaster].self, from: Data("""
        [{"id":2022,"country":"GR","address":"185.4.134.95"},{"id":2341,"country":"GB","address":"81.150.10.62"},{"id":2342,"country":"GB","address":"10.0.0.2"}]
        """.utf8))
        #expect(BrandMeisterMaster.pick(from: list, hotspotMaster: "BM 2341 United Ki..", region: "GR")?.id == 2341)
        #expect(BrandMeisterMaster.pick(from: list, hotspotMaster: nil, region: "gb")?.id == 2341)
        #expect(BrandMeisterMaster.pick(from: list, hotspotMaster: nil, region: "JP") == nil)
    }
    /// Run by hand against AMBEserver or a stand-in: KYMATA_AMBE_HOST=127.0.0.1 swift test --filter AMBESetupTests
    @Test(.enabled(if: ProcessInfo.processInfo.environment["KYMATA_AMBE_HOST"] != nil))
    func findsAChip() async {
        let r = await AMBEFinder.probe(ProcessInfo.processInfo.environment["KYMATA_AMBE_HOST"]!)
        #expect(r?.product.hasPrefix("AMBE") == true)
    }
}
