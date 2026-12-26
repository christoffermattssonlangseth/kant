<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/wordmark-dark.svg">
    <img src="docs/wordmark.svg" alt="Kant" width="420">
  </picture>
</p>

<p align="center"><em>Kant</em> (Swedish for <em>rim</em>): a metric pizza-dough planner for iPhone.</p>

<p align="center">
  <img src="docs/screenshot.png" alt="Kant on iPhone" width="300">
</p>

## What it does

- **Dough calculator**: choose pizza size (25–50 cm), count, thickness and gluten-free, and get exact gram weights with baker's percentages.
- **Kitchen settings**: oven type and its max temperature (sets the bake time), yeast type, hydration and tub size live behind the gear, out of the way.
- **Fits your tubs**: tells you whether each dough ball fits your proofing tubs (0.5–1.5 L) and offers the largest pizza size that does.
- **Batch mode**: freezes the recipe when you start mixing, with checklists for ingredients and steps and a bottom bar showing what's next.
- **Plan from pizza time**: pick when you want to eat and Kant works backwards to when to mix, chill and take the dough out, with notifications you confirm first.
- **Step timers**: countdowns on every timed step that keep running when the app is closed.
- **Fridge label**: a shareable, printable label with mix date, ball weight and "bake by".
- **Bake journal**: rate each bake, tag it ("Perfect crust", "Too sticky"…), add a note and a photo, and make any of them again with one tap.

The look is *Porcelain & Ink*: cobalt on warm porcelain, jade for fermentation, serif headings, with full dark mode.

## Recipe defaults

Regular dough at 62 % hydration, 2.5 % salt, 2 % sugar and 3.3 % olive oil (home oven, pizza setting at 300 °C), cold fermented 2–4 days. A pizza oven drops the sugar and most of the oil. Ball weight is 0.37 g/cm² of pizza for regular dough (thin 0.30, thick 0.46). Container sizes allow about twice the dough's volume.

## Building

Requires Xcode 16+ and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
xcodegen generate
open Kant.xcodeproj
```

Run the tests with:

```sh
xcodebuild -project Kant.xcodeproj -scheme Kant -destination 'platform=iOS Simulator,name=iPhone 17' test
```
