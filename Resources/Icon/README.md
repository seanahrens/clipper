# App icon and wordmark

- `AppIcon.svg`: the app icon, pliers whose open handles form an A, on a dark tile. It's already
  on the macOS icon grid (an 824 px tile in a 1024 px canvas).
- `Applier-wordmark-transparent.svg`: the APPLIER wordmark, for light or dark backgrounds (README).
- `Applier-wordmark-on-black.svg`: the same on a dark panel, for social previews and the like.
- `wordmark.svg`: the transparent wordmark trimmed to its edges, shown in the welcome window.
- `pliers.svg`: just the wordmark's horizontal pliers, trimmed, shown at the left of each document's toolbar.

To rebuild `Resources/AppIcon.icns` (adds the macOS drop shadow at every size):

```bash
cd Resources/Icon && swiftc render.swift -o /tmp/render && /tmp/render "$PWD" \
  && iconutil -c icns AppIcon.iconset -o ../AppIcon.icns && rm -rf AppIcon.iconset preview.png
```
