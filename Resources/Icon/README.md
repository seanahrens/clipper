# App icon

The paperclip sailboat. `main.svg` is the full-detail artwork; `s128`, `s64` and `s32` are
simplified versions drawn for small sizes. To rebuild `Resources/AppIcon.icns`:

```bash
cd Resources/Icon && swiftc render.swift -o /tmp/render && /tmp/render "$PWD" \
  && iconutil -c icns AppIcon.iconset -o ../AppIcon.icns && rm -rf AppIcon.iconset preview-1024.png
```
