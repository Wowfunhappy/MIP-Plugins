# PreviewPlus
Two additions to Preview on OS X 10.9:

- **Markdown and SVG files open in Preview** when QuickLook can show them. Preview shows them the way it shows Office and iWork files, through their QuickLook generator. SVG's generator is built in. Markdown needs one installed, such as QLMarkdown. A type is only added when a generator is registered for that type itself, so Markdown isn't shown as plain text. Preview becomes the default app for each type it opens.
- **Hold Shift while resizing a pasted image to stretch it.** Without Shift, images keep their proportions as usual. The stretch stays when you let go, and it is what gets saved.

Modern image formats (WebP, AVIF, JPEG XL, HEIF/HEIC, QOI) are not part of this plugin: [ImageIO Plus](https://github.com/wowfunhappy/image-io-plus) adds them to the system itself.

## Build and install

    ./build.sh

Copy `build/PreviewPlus.bundle` into `/usr/share/mip/Bundles/` and relaunch Preview.
