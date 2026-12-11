# App icon

The paperclip sailboat. Three versions of the same artwork, each tuned for its size:
`large.svg` (512 px and up, full detail), `medium.svg` (128–256 px, the Dock) and
`small.svg` (under 128 px, bold and simple). To rebuild `Resources/AppIcon.icns`:

```bash
cd Resources/Icon && swiftc render.swift -o /tmp/render && /tmp/render "$PWD" \
  && iconutil -c icns AppIcon.iconset -o ../AppIcon.icns && rm -rf AppIcon.iconset preview.png
```
