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
        Lesson(id: "hotspot", symbol: "antenna.radiowaves.left.and.right", title: "Connect your hotspot", summary: "See what your hotspot hears", steps: [
            Step(title: "What you need", body: "A Pi-Star, WPSD or openSPOT hotspot that already works with your radio, and this phone on the same Wi-Fi as the hotspot. Nothing changes on the hotspot.", symbol: "wifi"),
            Step(title: "Find it", body: "Open Logbook and tap My hotspot, then Find my hotspot. If iPhone asks to find devices on your local network, tap Allow. Your hotspot appears in a few seconds: tap Connect next to it.", symbol: "magnifyingglass"),
            Step(title: "Or type its address", body: "If it isn't found, tap Type the address instead. Most hotspots show their address on their own screen, such as 192.168.7.233. To check it, type it into Safari on this phone: the hotspot's page should open.", symbol: "keyboard"),
            Step(title: "openSPOT password", body: "An openSPOT asks for a login. Type the password you use for its web page. It is kept in this phone's keychain.", symbol: "key"),
            Step(title: "Read the panel", body: "You see what the hotspot is doing, such as Listening DMR, its frequency and color code, and each call it passes on, with the talkgroup. Talking marks a call still on air. Each call says whether it came from your radio or from the network.", symbol: "list.bullet.rectangle"),
            Step(title: "Sound stays on your radio", body: "The app shows the activity but does not play it. Listen and talk on your radio. To change talkgroup, select it on your radio and key up once.", symbol: "speaker.wave.2"),
            Step(title: "If it won't connect", body: "Check the phone is on the hotspot's Wi-Fi and not on mobile data, and that the address opens in Safari. If Safari works but the app doesn't, open the Settings app, then Privacy & Security, then Local Network, and turn on Kymata Digital.", symbol: "wifi.exclamationmark"),
        ], quiz: Quiz(question: "What must be true for the app to see your hotspot?", options: ["The phone is on the same Wi-Fi as the hotspot", "The hotspot has Remote Control turned on", "The radio is switched off"], answer: 0)),
        Lesson(id: "dmr-voice", symbol: "cpu", title: "Listen and talk on DMR", summary: "Hoseline, or your own AMBE chip", steps: [
            Step(title: "Just listening", body: "On the transceiver, pick DMR (BM) and a talkgroup, then tap Listen. BrandMeister's Hoseline player opens on that talkgroup. Tap Player, then play. No extra hardware is needed.", symbol: "headphones"),
            Step(title: "Why talking needs a chip", body: "DMR voice uses the AMBE coder, which is patented. The app cannot carry it, so it sends your voice to an AMBE chip you own, on your own network.", symbol: "cpu"),
            Step(title: "What you need", body: "A ThumbDV, DVstick 30 or DV3000, plugged into a computer on your Wi-Fi, such as a Raspberry Pi. That computer runs AMBEserver, usually on UDP port 2460. A hotspot board such as a DV-Mega has no AMBE chip.", symbol: "shippingbox"),
            Step(title: "Let the app set it up", body: "Tap Set up talking with AMBE hardware under the talkgroups. Tap Find my AMBE device, then Use. Tap Choose automatically for the BrandMeister server. The hotspot ID gets 01 after your DMR ID.", symbol: "wand.and.stars"),
            Step(title: "Your hotspot password", body: "Sign in at brandmeister.network, open SelfCare and set a hotspot security password. Type the same password in the app. This is the only thing you type.", symbol: "key"),
            Step(title: "Connect and talk", body: "Go back to the transceiver, tap Connect, then hold to talk. You hear the talkgroup on this phone through your chip.", symbol: "mic"),
            Step(title: "If it won't connect", body: "If no device is found, check AMBEserver is running and type its address. If BrandMeister refuses the login, check the password and that the 2 digits differ from your Pi-Star's. The app warns if the chip does not answer.", symbol: "wrench.and.screwdriver"),
        ], quiz: Quiz(question: "What do you need to talk on DMR from the app?", options: ["Your own AMBE chip on your network", "Nothing extra", "A second phone"], answer: 0)),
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
