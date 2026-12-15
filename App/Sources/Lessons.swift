// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

struct Lesson: Identifiable {
    struct Step { let title, body: LocalizedStringResource; var symbol: String }
    struct Quiz { let question: LocalizedStringResource; let options: [LocalizedStringResource]; let answer: Int }
    let id: String, symbol: String, title, summary: LocalizedStringResource, steps: [Step], quiz: Quiz

    static let all: [Lesson] = [
        Lesson(id: "first-cq", symbol: "mic", title: "Your first CQ call", summary: "Listen, call, report, sign off", steps: [
            Step(title: "Listen first", body: "Pick a talkgroup and listen for a minute. If people are talking, wait for a pause. If nobody is, the channel is yours to use.", symbol: "ear"),
            Step(title: "Call CQ", body: "CQ means \"calling any station\". Hold the key, wait for ON AIR, then give your callsign twice: once plainly and once in phonetics. Say which talkgroup you are on and that you are listening.", symbol: "mic"),
            Step(title: "Give a report", body: "When someone answers, say their callsign then yours. On digital voice a clear signal is simply \"five and nine\". Add your name and town, then hand back.", symbol: "arrow.left.arrow.right"),
            Step(title: "End with 73", body: "73 means \"best regards\". Say thank you, 73, and both callsigns, then let go. It is always 73, never 73s.", symbol: "hand.wave"),
        ], quiz: Quiz(question: "What do you do before calling CQ?", options: ["Listen to check the channel is free", "Key up quickly three times", "Send TG 4000"], answer: 0)),
        Lesson(id: "timing", symbol: "timer", title: "Timing and good manners", summary: "Pre-roll, gaps and time-outs", steps: [
            Step(title: "Wait for ON AIR", body: "Digital links take about a second to open along the whole path. Speak too soon and your first word is lost. The key shows LINKING SLOTS... and then ON AIR • SPEAK NOW.", symbol: "hourglass"),
            Step(title: "Leave a gap", body: "When the other station stops, count one second before you key up. The gap lets the network reset and lets a third station join in.", symbol: "pause.circle"),
            Step(title: "Keep it short", body: "The app stops transmitting after 180 seconds. Aim for under a minute, so others get their turn.", symbol: "stopwatch"),
        ], quiz: Quiz(question: "Why leave a second between overs?", options: ["To save battery", "So others can break in and the network can reset", "Because the law requires it"], answer: 1)),
        Lesson(id: "dmr", symbol: "square.split.2x1", title: "DMR", summary: "Talkgroups, time slots, color codes", steps: [
            Step(title: "Two time slots", body: "DMR splits one 12.5 kHz channel into two time slots, TS1 and TS2, that take turns every 30 ms. Two conversations share one repeater. Simple hotspots use a single slot.", symbol: "square.split.2x1"),
            Step(title: "Talkgroups", body: "A talkgroup is a numbered room. TG 91 is worldwide, TG 235 is the UK and TG 202 is Greece. Keying up on a hotspot opens that talkgroup for you, and TG 4000 closes it.", symbol: "person.3"),
            Step(title: "Color codes", body: "A color code from 0 to 15 keeps nearby repeaters apart. Your radio must use the same one as the repeater or hotspot, or it stays silent.", symbol: "paintpalette"),
            Step(title: "Your DMR ID", body: "Every operator has a 7-digit ID, free from RadioID.net once you hold a licence. Networks use it to show your callsign to others.", symbol: "person.text.rectangle"),
        ], quiz: Quiz(question: "Which talkgroup disconnects your hotspot?", options: ["TG 91", "TG 235", "TG 4000"], answer: 2)),
        Lesson(id: "m17", symbol: "lock.open", title: "M17 and Codec2", summary: "The open digital voice mode", steps: [
            Step(title: "Open from end to end", body: "Radio amateurs designed M17 as an open standard. Its voice coder, Codec2, is open too, so this app can talk M17 with no extra hardware.", symbol: "lock.open"),
            Step(title: "Reflectors and modules", body: "A reflector links stations over the internet. Each has modules lettered A to Z, like separate rooms. Both stations need the same reflector and the same module.", symbol: "point.3.connected.trianglepath.dotted"),
            Step(title: "Try it safely", body: "Use Echo test in the transceiver to hear how you sound. It stays on this device, so you can practise before you are licensed.", symbol: "arrow.trianglehead.counterclockwise"),
        ], quiz: Quiz(question: "What makes M17 voice free to use?", options: ["It has no voice coder", "Its voice coder, Codec2, is open", "It only sends text"], answer: 1)),
        Lesson(id: "dstar", symbol: "star", title: "D-STAR", summary: "Callsign routing and reflectors", steps: [
            Step(title: "Callsigns in every over", body: "D-STAR came from the Japan Amateur Radio League. Each transmission carries your callsign in its header, so the other radio shows who is talking.", symbol: "star"),
            Step(title: "Four fields", body: "MYCALL is you. URCALL is who you want, usually CQCQCQ. RPT1 and RPT2 are the repeater and its gateway.", symbol: "list.number"),
            Step(title: "Voice hardware", body: "D-STAR voice uses the AMBE coder, which runs on a licensed chip such as the one in a ThumbDV. The app sends sound to your own chip over your network.", symbol: "cpu"),
        ], quiz: Quiz(question: "What goes in URCALL for a general call?", options: ["CQCQCQ", "Your own callsign", "TG 91"], answer: 0)),
        Lesson(id: "ysf", symbol: "dot.radiowaves.left.and.right", title: "YSF", summary: "C4FM, rooms and DG-ID", steps: [
            Step(title: "C4FM voice", body: "YSF is Yaesu System Fusion, which uses C4FM modulation. Radios can switch between digital and FM by themselves, which makes it easy to start with.", symbol: "dot.radiowaves.left.and.right"),
            Step(title: "Rooms and reflectors", body: "Wires-X rooms and YSF reflectors link repeaters and hotspots. A DG-ID from 00 to 99 picks a group, and 00 hears them all.", symbol: "rectangle.3.group"),
            Step(title: "With this app", body: "Switch your hotspot to YSF from the transceiver, talk on your radio, and follow the activity there.", symbol: "iphone.radiowaves.left.and.right"),
        ], quiz: Quiz(question: "Which DG-ID hears every group?", options: ["99", "00", "73"], answer: 1)),
        Lesson(id: "nxdn", symbol: "rectangle.compress.vertical", title: "NXDN", summary: "Narrow channels and RAN", steps: [
            Step(title: "Very narrow", body: "Icom and Kenwood created NXDN. It fits a voice channel into 6.25 kHz, half the width of a DMR channel, with one conversation per channel.", symbol: "rectangle.compress.vertical"),
            Step(title: "RAN and talkgroups", body: "The Radio Access Number, 0 to 63, works like a color code: match it to the repeater. Talkgroups choose who hears you, as on DMR.", symbol: "number"),
            Step(title: "With this app", body: "Switch your hotspot to NXDN from the transceiver, talk on your radio, and follow the activity there.", symbol: "iphone.radiowaves.left.and.right"),
        ], quiz: Quiz(question: "What is the RAN for?", options: ["Matching your radio to the repeater", "Setting the volume", "Logging contacts"], answer: 0)),
    ]
}
