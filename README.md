# tar1090 Nearby Flights

A [Pixlet](https://github.com/tronbyt/pixlet) app for a 64x32 [Tronbyt](https://github.com/tronbyt/server) display. It shows the aircraft closest to **your own** ADS-B receiver, read from [tar1090](https://github.com/wiedehopf/tar1090).

- **Top:** origin and destination airport codes with a progress arrow between them. Your home airport, if set, is drawn bold and the other end light.
- **Middle:** callsign, and a line showing the plane's altitude history, colored on tar1090's altitude scale.
- **Bottom:** scrolling airline, aircraft type, altitude and ground speed.
- **Nothing in range:** a clock.

![Preview with sample data](overheadflights.webp)

## How it differs from other flight apps

Most flight apps ask a public aggregator what is near a location. This one reads **your own receiver**, shows only the nearest aircraft, and adds where it is going and how far along it is, plus a line of its recent altitude. You choose where routes come from, including your own FAA flight-plan lookup.

It is drawn for 64x32 displays.

## Requirements

- A [Tronbyt server](https://github.com/tronbyt/server) with a 64x32 device.
- A receiver running tar1090 (with readsb or a compatible decoder) that the Tronbyt **server** can reach over HTTP. It needs the receiver's location configured, because the app uses each aircraft's distance (`r_dst`).
- Internet access from the server for [adsbdb.com](https://www.adsbdb.com) (airline and aircraft type) and whichever route source you choose.

## Installation

1. Download [`overhead_flights.star`](overhead_flights.star). Keep the file name.
2. In the Tronbyt web UI, add an app to your device and upload the file as a custom app. (The server's administrator can disable uploads.)
3. Open the app's settings, set **tar1090 address**, and pick a **Route source**. Until an address is set, the app shows sample data.
4. Set the app's refresh interval to 1 minute, so the display follows the sky.

The server names an uploaded app after its folder, so it is listed as `overhead_flights`. The upload **is** the running app: deleting it stops it.

To update, upload the new version, or copy it over the installed file in the server's data directory, at `users/<you>/apps/overhead_flights/overhead_flights.star`. The next render uses it.

## Configuration

| Setting | Default | Meaning |
|---|---|---|
| tar1090 address | empty | Base URL without `/data/aircraft.json`, for example `http://raspberrypi.local/tar1090`. Empty shows sample data. |
| Range (nautical miles) | 50 | Ignore aircraft farther than this from the receiver. |
| Altitude line: longest history (minutes) | 30 | The line shows the plane's current track, up to this long. |
| Route source | adsb.im | Where origin and destination come from (below). |
| FlightAware AeroAPI key | empty | For the FlightAware source. |
| AeroAPI daily lookup cap | empty | Optional limit on lookups per day. |
| TFMS lookup address | `http://tfms-host:8099` | For the TFMS source. Change this. |
| adsb.im contact (email) | empty | Required by the adsb.im source. |
| Home airport (IATA code) | empty | For example `JFK`. Empty draws every code bold. |
| Time zone | `America/New_York` | For the clock and the daily cap. |

### Route sources

Flights without a known route show `---`.

| Source | Cost | Notes |
|---|---|---|
| **adsb.im** | Free | The route service tar1090 itself can use. Routes are stored per callsign, so they can be out of date. Your contact email is sent in the `User-Agent` of every request, as the service requires; without it nothing is requested. |
| **[FlightAware AeroAPI](https://www.flightaware.com/commercial/aeroapi/)** | Paid per lookup | The flight actually in the air. Only the displayed (nearest) plane is looked up, and each answer is reused for 6 hours. |
| **TFMS lookup** | Free | Filed flight plans from the FAA's SWIM feed, through your own [tfms-r14](https://github.com/aaronbieber/tfms-r14) service. US airspace; needs a SWIM subscription. |

With adsb.im and TFMS, the app looks past up to 8 of the nearest planes to find one with a known route.

**About the AeroAPI cap:** leaving it empty means no limit. `0`, or anything that is not a whole number, allows no lookups. Routes already looked up still show after the cap is reached. The count is kept in the server's cache, so restarting the server resets it. It is a guard, not a billing limit: set a spending limit in your FlightAware account too. A busy sky can otherwise add up: every new callsign that becomes the nearest is a lookup.

## Development

```sh
pixlet check .                      # the checks tronbyt/apps applies
python3 preview.py                  # rebuild the README image (needs Pillow)
pixlet render overhead_flights.star tar1090_url=http://your-receiver/tar1090
pixlet serve overhead_flights.star   # preview in a browser, with the settings form
```

If renders fail with timeouts on a slow route or type lookup, raise the server's `PIXLET_HTTP_TIMEOUT`.

## Privacy

The app sends the callsigns (and for adsb.im, positions) of aircraft near your receiver to the services above. That can reveal roughly where you are.

## License

[MIT](LICENSE)
