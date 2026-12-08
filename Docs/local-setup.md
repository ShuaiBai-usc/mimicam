# Local setup, build and run

For coding agents. Follow it top to bottom on a new machine, or whenever a build or run step fails. Every step has a check; run the check first and do the fix only if the check fails. Steps that need the human (an Apple ID, a password, a tap on an iPhone) say so: ask them, then continue.

`Docs/agent-workflow.md` refers here for building and running.

## 1. Mac and Xcode

**Check**

```bash
sw_vers -productVersion
xcode-select -p
xcodebuild -version
```

Need: a Mac with Apple silicon or Intel, **Xcode 16 or later** (the project uses synchronized folders), and `xcode-select -p` pointing inside `Xcode.app`, not at `/Library/Developer/CommandLineTools`.

**Fix**

- No Xcode, or older than 16: ask your human to install Xcode from the Mac App Store (needs their Apple ID, about 10 GB and 30+ minutes). You cannot do this for them. Wait, then re-run the check.
- `xcode-select -p` shows `CommandLineTools`: ask your human to run `sudo xcode-select -s /Applications/Xcode.app` (needs their password).
- First run after installing or updating Xcode:

  ```bash
  xcodebuild -runFirstLaunch
  ```

  If it says the license is not accepted, ask your human to run `sudo xcodebuild -license accept`.

## 2. iOS simulator

**Check**

```bash
xcrun simctl list runtimes | grep -i ios
xcrun simctl list devices available | grep -i iphone
```

Need: at least one iOS runtime (17 or later) and at least one iPhone simulator.

**Fix**

- No iOS runtime: `xcodebuild -downloadPlatform iOS` (several GB, can take a while). Re-run the check.
- Runtime but no iPhone: `xcrun simctl create "iPhone 16" "iPhone 16"`. If Xcode does not know that device type, list types with `xcrun simctl list devicetypes | grep iPhone` and create any non-Max iPhone.

**Pick one simulator for the whole session.** Prefer iPhone 16 (393 × 852 pt, same as the Figma frames). Otherwise take a standard-size iPhone (no Pro Max, Plus, Air, mini, e or Duo; for example iPhone 17 at 402 × 874 pt), and only then anything else. Every command below uses `$SIM`; set it again in each new shell.

```bash
SIM=$(xcrun simctl list devices available -j | python3 -c '
import json, re, sys
d = json.load(sys.stdin)["devices"]
phones = [x for r, v in d.items() if "iOS" in r for x in v if x["name"].startswith("iPhone")]
def rank(x):
    n = x["name"]
    if n == "iPhone 16": return (0, 0)
    m = re.fullmatch(r"iPhone (\d+)( Pro)?", n)
    if m: return (1 if not m.group(2) else 2, int(m.group(1)))
    return (3, 0)
phones.sort(key=rank)
print(phones[0]["udid"] if phones else "")')
echo "SIM=$SIM"
xcrun simctl list devices | grep "$SIM"
```

Name this simulator (model and iOS version) in your PR.

If it is already booted, reusing it is fine. If your human says another project or agent is using it, make your own and use that instead: `SIM=$(xcrun simctl create "mimicam" "iPhone 17")` (any device type from `xcrun simctl list devicetypes`).

## 3. Repo and secrets

From the repo root:

```bash
test -f Config/Secrets.xcconfig || cp Config/Secrets.example.xcconfig Config/Secrets.xcconfig
sed -i '' 's/^GEMINI_API_KEY = paste-your-key-here$/GEMINI_API_KEY =/' Config/Secrets.xcconfig
git check-ignore -q Config/Secrets.xcconfig && echo "ignored, safe"
```

- The `sed` line empties the example's placeholder key. Left in, the app would send `paste-your-key-here` to Gemini as if it were a real key when DemoMode is off.
- The build works without a Gemini key. DemoMode (on by default in Debug) does not need one.
- For a live Gemini check, ask your human for their key and have them paste it into `Config/Secrets.xcconfig` as `GEMINI_API_KEY = ...` themselves. Never print it, log it, commit it or paste it into a PR.
- `git check-ignore` must print "ignored, safe". If not, stop and ask.

## 4. Build

```bash
mkdir -p build
pgrep -lx xcodebuild || echo "no other build running"
xcodebuild -project Mimicam.xcodeproj -scheme Mimicam \
  -destination "platform=iOS Simulator,id=$SIM" \
  -derivedDataPath build/dd build > build/build.log 2>&1
tail -n 3 build/build.log
grep -E "\.swift:[0-9]+:[0-9]+: (warning|error):" build/build.log | sort -u
```

- Success: the log ends in `** BUILD SUCCEEDED **`.
- If `pgrep` lists an `xcodebuild`, another build is running: wait for it to finish instead of starting a second one.
- Always save the log to a file and read it with `tail` or `grep`. The full output is very long.
- Simulator builds need no signing and no Apple developer account.

## 5. Run in the simulator

```bash
xcrun simctl boot "$SIM" 2>/dev/null; xcrun simctl bootstatus "$SIM" -b > /dev/null
xcrun simctl install "$SIM" build/dd/Build/Products/Debug-iphonesimulator/Mimicam.app
xcrun simctl launch "$SIM" edu.usc.idsn579.mimicam
```

To show the simulator window to your human (Xcode 27 renamed Simulator to Device Hub):

```bash
open -a Simulator 2>/dev/null || open /Applications/Xcode.app/Contents/Applications/DeviceHub.app
```

Useful variants:

- **Fresh start** (onboarding again, no saved data): `xcrun simctl uninstall "$SIM" edu.usc.idsn579.mimicam`, then install and launch.
- **DemoMode off** (live Gemini): `xcrun simctl launch "$SIM" edu.usc.idsn579.mimicam -demoMode NO`.
- **Screenshot**: `xcrun simctl io "$SIM" screenshot <file>.png`. It is in pixels (3×); shrink with `sips -Z 1000 <file>.png`.
- **App logs**: `xcrun simctl spawn "$SIM" log stream --level debug --predicate 'subsystem BEGINSWITH "edu.usc"'` (stop with Ctrl-C), or `xcrun simctl launch --console-pty "$SIM" edu.usc.idsn579.mimicam` for `print` output.

## 6. Tap through the app

You need a way to tap the simulator. If you have none, ask your human to tap through and tell you when each screen is up.

Optional tool, AXe (`brew install cameroncooke/axe/axe`): reads the accessibility tree and taps by label.

```bash
axe describe-ui --udid "$SIM"                       # what is on screen, with labels and frames
axe tap --label "Get started" --udid "$SIM"         # tap by accessibility label
axe type 'https://www.tiktok.com/@demo/video/1' --udid "$SIM"
```

If `axe --help` does not list `describe-ui` and `tap`, another program called `axe` is earlier on your `PATH`; call `/opt/homebrew/bin/axe` directly.

### The demo path in the simulator

Start from a fresh install (step 5, "Fresh start") with DemoMode on, or onboarding is skipped and earlier data shows. Screens that are still placeholders show only the task ID and the Figma frame name, and usually have no way forward.

1. Welcome → **Get started** → four onboarding steps (**Next** × 3) → **Mimic my first shot**
2. Home → the **+** in the tab bar → Mimic a shot sheet
3. Tap the **Paste a video link** text field and type any TikTok-style link, for example `https://www.tiktok.com/@demo/video/1`. **Break it down** appears once there is text; tap it. DemoMode ignores the link and always loads "Candle unboxing", 5 shots. (Upload a video opens the Photos picker; the simulator's library has no suitable video.)
4. Reading the video → Project · shots → tap **Shot 3** (the shot the demo uses; Shot 1 is selected by default) → **Plan shot 3**
5. Analyzing → wait for Ready → **Continue**
6. Scan your space. **On `main` this is still the P4-01 placeholder with no way forward, until PR #11 merges**; the path ends here. After #11: tap **Use saved space** (the simulator has no camera or LiDAR, so Start scan cannot work) → Your space → **Continue**
7. Gear check (P3, placeholder), and everything after it

When your task adds a screen, reach it this way from Home. If a step above no longer matches, the app has moved on: follow the screens, and mention it in your report so this list gets updated.

## 7. Run on an iPhone

Camera, AR, room scan, recording, location and Photos checks only count on a real iPhone. RoomPlan needs a LiDAR iPhone (12 Pro or later Pro models); others use the plane-detection fallback.

Needs the human for each of these:

1. iPhone on iOS 17 or later, connected by cable (or on the same Wi-Fi after the first cable pairing), unlocked, **Trust This Computer** accepted.
2. **Developer Mode** on: iPhone Settings → Privacy & Security → Developer Mode → on, then restart the phone.
3. An Apple ID added in Xcode → Settings → Accounts (a free account works for running on their own phone).
4. In Xcode, target **Mimicam** → Signing & Capabilities → Team: their team. If the bundle id is taken, put `MIMICAM_BUNDLE_ID = com.<theirname>.mimicam` and `DEVELOPMENT_TEAM = <their team id>` in `Config/Secrets.xcconfig` (never in `Base.xcconfig` or the project file).
5. First launch on the phone: Settings → General → VPN & Device Management → trust the developer app.

Then run from Xcode with the iPhone selected (Cmd-R), or from the command line:

```bash
xcrun devicectl list devices
xcodebuild -project Mimicam.xcodeproj -scheme Mimicam \
  -destination "platform=iOS,id=<device identifier>" \
  -derivedDataPath build/dd-device -allowProvisioningUpdates build > build/device.log 2>&1
tail -n 3 build/device.log
xcrun devicectl device install app --device <device identifier> build/dd-device/Build/Products/Debug-iphoneos/Mimicam.app
xcrun devicectl device process launch --device <device identifier> edu.usc.idsn579.mimicam
```

Use the bundle id from `Secrets.xcconfig` if you changed it. In the PR, name the iPhone model and iOS version for every device check.

## 8. When something fails

| Symptom | Fix |
|---|---|
| `Unable to find a destination matching` | `$SIM` is empty or wrong. Redo step 2 |
| `xcode-select: error` or `requires Xcode` | Step 1: point `xcode-select` at Xcode.app |
| `Multiple commands produce` / duplicate file name | Two files with the same name somewhere in `Mimicam/` (AGENTS.md code rules). Rename yours |
| `Cannot find 'X' in scope` for a type you did not write | It is on another branch, not `main`. Stop and ask (`Docs/agent-workflow.md`) |
| Build hangs or a second build fails oddly | `pgrep -lx xcodebuild`; wait for the other build. Do not kill builds you did not start |
| Old code still runs after a change | Reinstall: uninstall, install, launch (step 5) |
| `Unable to boot device` | `xcrun simctl shutdown "$SIM"`, then boot again. Still failing: tell your human |
| Signing errors on a simulator build | You used `platform=iOS` instead of `platform=iOS Simulator` |
| Signing errors on a device build | Step 7 items 3–4; the human picks the team in Xcode |
| App starts with blank thumbnails | `Resources/Mocks/demo_candle.mp4` is missing (P5-01). Not your bug |

Anything else: save the log, quote the first `error:` line to your human, and ask before trying fixes outside your own files.
