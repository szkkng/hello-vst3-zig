# hello-vst3-zig

A minimal VST3 gain plugin written in Zig using Steinberg's [vst3_c_api](https://github.com/steinbergmedia/vst3_c_api).

Requires Zig 0.18.0-dev.1005+75d48dfff.

Build & install:

```bash
# Set -p to your VST3 plugin directory.
zig build --release=fast -p ~/Library/Audio/Plug-Ins/VST3
```
