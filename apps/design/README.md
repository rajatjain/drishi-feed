# Drishi Feed components

`tokens.json` owns the shared light and dark palettes, accent colors, typography sizes, spacing, and corner radius. Run `node apps/design/generate.mjs` after an edit. The generated CSS and Swift files are checked in so the Mac client can build without Node.js.

| Component | Chrome | macOS |
| --- | --- | --- |
| Surface and appearance | `popup.css` and `tokens.css` | `BasketAppearance` and `BasketStyle` in `Design.swift` |
| Primary and secondary buttons | `button` and `button.primary` | `BasketButton` |
| Connection status | `connection` in the popup | `BasketStatus` |
| Fields and pickers | Shared `input` and `select` styles | Native SwiftUI controls under `BasketAppearance` |
| Library rows and feed actions | | `LibraryComponents.swift` |
| Reader controls | | `Reader.swift` |

Cobalt Basket pairs pale article cards with a deep-blue basket on the original sky-blue FeedBasket tile. The Mac sidebar and Chrome popup use the Drishi Feed wordmark. The extension toolbar uses a muted version when offline.

The Mac Appearance settings keep Theme, Palette, and Interface style independent. Classic is the default; Liquid Glass requires macOS 26+. `BasketChrome` in `InterfaceStyle.swift` owns navigation vibrancy and native glass for shared pane headers and floating PDF/image controls. Keep reading content and document rows opaque. Reduce Transparency and Increase Contrast use the existing solid surfaces while preserving the saved style preference. Reuse this modifier when adding navigation or floating controls rather than creating separate glass effects.
