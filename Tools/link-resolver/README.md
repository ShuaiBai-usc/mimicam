# Link resolver (dev only)

Lets the Mimic a shot sheet import a real video from a pasted TikTok, Instagram or YouTube link.

These sites have no official download API, so the iPhone cannot fetch the video itself. `resolver.py` runs on a Mac, downloads the video with [yt-dlp](https://github.com/yt-dlp/yt-dlp) and hands the MP4 to the app. It is for the class demo and local testing only. Downloading this way goes against TikTok's terms of service, so it must not ship in a release build or run on a public server.

## Run it

```bash
pip3 install -U yt-dlp
python3 Tools/link-resolver/resolver.py
# mimicam link resolver on http://0.0.0.0:8787
```

Check it: `curl http://localhost:8787/health`.

Try a link without the app:

```bash
curl -X POST http://localhost:8787/resolve -d '{"url":"https://www.tiktok.com/@user/video/123"}'
```

## Point the app at it

The app reads `LINK_RESOLVER_URL` from the xcconfig files (Info.plist key `LinkResolverURL`).

- **Simulator:** nothing to do. The default in `Config/Base.xcconfig` is `http://localhost:8787`.
- **iPhone:** the phone and the Mac must be on the same Wi-Fi. Add this to `Config/Secrets.xcconfig` with your Mac's name (System Settings › General › Sharing, the name ending in `.local`) or its Wi-Fi IP:

  ```
  LINK_RESOLVER_URL = http:/$()/Your-MacBook.local:8787
  ```

  The `$()` stops xcconfig from reading `//` as a comment. The first time, iOS asks to allow local network access: tap Allow. A campus network that isolates devices from each other (many do) blocks this; use a phone hotspot or a home Wi-Fi.

Then turn **DemoMode off** in Profile. With DemoMode on, any link still opens the bundled demo video so the demo works offline.

## When it fails

- `blocked`: TikTok refused or changed its site. Run `pip3 install -U yt-dlp` first; TikTok also rate-limits IPs that download a lot. The app tells the user to save the video in TikTok and upload it instead.
- App says it can't reach the server: the resolver isn't running, the URL is wrong, local network access was denied (Settings › Privacy › Local Network › mimicam), or the Wi-Fi isolates devices.

Downloads are kept in `$TMPDIR/mimicam-links` (change with `--dir`).
