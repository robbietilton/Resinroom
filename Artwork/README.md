# App icon

`AppIcon-source.png` is the user's original artwork. Do not add hand-tuned corner radii.

Run `swift Scripts/generate-app-icon.swift` from the repository root (or supply another square artwork PNG as its argument). The script requires Xcode with Icon Composer installed. It calls the bundled `Icon Composer.app/Contents/Executables/ictool` without launching the GUI.

`macOS-icon-mask.icon` uses the same minimal document structure as Xcode's installed macOS Icon Composer template, with an opaque white background. Apple exports the actual macOS silhouette. The generator uses only its alpha to clip the supplied artwork, preserving colors, with 10% artwork bleed to hide the source's preexisting rounded edges. The tile occupies 824×824 pixels, centered on the 1024×1024 legacy ICNS canvas. All seven asset sizes are generated from the clipped master. Assertions check mask containment, opaque interior, transparent margins, and corners.

The compiled PNG assets are committed; ordinary builds/end users don't need Icon Composer to regenerate them. The app still targets macOS 14+. Use Apple's tool again when replacing artwork or intentionally updating the native mask. No AI image regeneration, UI automation, or screen capture is involved.

Apple reference: https://developer.apple.com/documentation/xcode/creating-your-app-icon-using-icon-composer
