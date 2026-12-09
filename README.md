# hello-vst3-zig

A minimal VST3 gain plugin written in Zig using [vst3-zig](https://github.com/szkkng/vst3-zig).

Requires Zig 0.18.0-dev.

Build & install:

```bash
# Set -p to your VST3 plugin directory.
zig build --release=fast -p ~/Library/Audio/Plug-Ins/VST3
```
