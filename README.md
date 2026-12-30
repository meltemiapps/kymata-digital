# Kymata Digital

<a href="https://apps.apple.com/app/id6846518423"><img src="https://tools.applemarketingtools.com/api/badges/download-on-the-app-store/black/en-us" alt="Download on the App Store" height="40"></a> <a href="https://play.google.com/store/apps/details?id=uk.co.meltemiapps.kymatadigital"><img src="https://play.google.com/intl/en_us/badges/static/images/badges/en_badge_web_generic.png" alt="Get it on Google Play" height="60"></a>

Website: [meltemiapps.co.uk/kymata-digital](https://meltemiapps.co.uk/kymata-digital/)

Digital voice for licensed radio amateurs, on iPhone and iPad. Listening and the lessons work for everyone. Transmitting needs a callsign and an amateur radio licence.

| Mode | What the app does |
| --- | --- |
| M17 | Full voice over the internet through M17 reflectors, with the open Codec2 voice coder. No extra hardware. |
| DMR | Full voice on BrandMeister through your own AMBE chip (ThumbDV, DVMEGA) shared with AMBEserver. Talkgroup and hotspot management with a BrandMeister API key. |
| D-STAR | Full voice through DExtra reflectors with your own AMBE chip. |
| YSF, NXDN | Mode switching and live activity on your Pi-Star or WPSD hotspot. Voice stays on your radio. |

Also: **My hotspot**, which finds your Pi-Star, WPSD or openSPOT hotspot on your Wi-Fi and shows what it hears, with nothing to change on the hotspot; a live last-heard list for any talkgroup ([see it follow TG 91](docs/demo-tg91.mp4)), a logbook with ADIF 3.1.4 export, and an Academy with lessons, a phonetic converter, CQ scripts and a practice contact.

The app contains no AMBE software or firmware. It collects nothing: see [PRIVACY.md](PRIVACY.md). Available in English, Greek, Spanish, Italian and Japanese.

## Build

Needs Xcode 26 or later and [XcodeGen](https://github.com/yonaskolb/XcodeGen). Put your own Apple developer team in `Config/Local.xcconfig` (`DEVELOPMENT_TEAM = ABCDE12345`). Git ignores that file, and the scripts generate the Xcode project from `project.yml`.

```sh
scripts/build.sh                  # build for the simulator
scripts/test.sh "iPhone 17 Pro"   # unit and UI tests
scripts/ship-testflight.sh        # archive and upload
```

Everything the build writes goes in `build/`.

| Path | What |
| --- | --- |
| `App/` | SwiftUI app: transceiver, Academy, logbook, settings, audio |
| `Packages/KymataCore/` | Protocols, links, BrandMeister client, ADIF and the talk key logic, with tests |
| `Packages/KymataCore/Sources/CCodec2/` | Codec2 1.2.0, unmodified |
| `tools/` | Asset and translation generators |

The DMR burst tests compare with output from MMDVMHost, and the M17 tests with vectors from the M17 specification. Voice through AMBE hardware and hotspot control have not been tested against real devices yet. Reports are welcome.

## Licence

Copyright (C) 2026 Meltemi Apps. Kymata Digital is free software under the GNU General Public License, version 3 or later, with no warranty. See [LICENSE](LICENSE), and [COPYING.APPSTORE.md](COPYING.APPSTORE.md) for an additional permission to distribute through app stores. Codec2 is by David Rowe and contributors, under the GNU LGPL 2.1.

The "Kymata Digital" name and the icon are Meltemi Apps brand assets and are not covered by the GPL.

This project is independent. DMR, D-STAR, YSF, NXDN, AMBE, BrandMeister, MMDVM, Pi-Star, ThumbDV and DVMEGA are names or trademarks of their owners, used only to describe what the app works with.
