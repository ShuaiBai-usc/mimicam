# Reference frames

PNG exports of the Figma v4 frames, so every agent has an exact reference even without Figma MCP access.

- Owner: P1 (exported in P1-00, refreshed whenever a frame changes after the Monday 11:00 freeze).
- Each file is named after the node ID that the task cards and `Docs/design-map.md` use, with `-` instead of `:`. For example `52-35.png` is Home.
- iPhone frames are exported from the 393 x 852 screen inside the bezel, at 1x (393 x 852 px = the frame in points, and the size of the iPhone 16 simulator). For pixel detail, read the frame with the Figma MCP.
- Components (`51-34` icons, `51-286` tab bar, `51-295` button, `51-300` chip, `51-318` checklist row, `102-1090` toggle, `177-2989` gear tile) are exported at 1x.
- Sections (`51-2` design system, `125-1030` onboarding, `193-2333` scan, `54-386` mimic & edit, `55-478` my shots & discover) are overviews scaled to 2400 px wide. Use them to find a frame, not to measure it.
- `109-76.png` is the app icon (Icon C · 1024) as it ships in `Assets.xcassets`: square, without the corner radius and shadow from the Figma frame, because iOS applies its own mask.
- Pages `50:2` (v4), `109:2` (app icon) and `137:2` (brand trial) cannot be exported as one image. Open them in Figma.
