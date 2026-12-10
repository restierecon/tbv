---
name: apple-hig
description: Build or review UI for Apple platforms (iOS, iPadOS, macOS, watchOS, tvOS, visionOS) so it behaves the way people on that device expect, following Apple's Human Interface Guidelines with the least code. Covers system components first, safe areas and size classes, Dynamic Type, semantic colors and Dark Mode, Liquid Glass, SF Symbols, touch target sizes, navigation and modals, VoiceOver and other accessibility settings, motion, permissions and each platform's conventions. Use whenever a change adds or touches a SwiftUI, UIKit or AppKit view, or a React Native, Flutter or Catalyst screen that ships to an Apple device, or when someone asks for an HIG review, Dynamic Type, Dark Mode, VoiceOver, SF Symbols or Liquid Glass work.
---

# Apple Human Interface Guidelines

Standard system components already follow the HIG: they get Dynamic Type, Dark Mode,
Increase Contrast, VoiceOver, right-to-left layout, Liquid Glass and new devices for
free. Most HIG problems are custom code that replaced one of them. So use the system
first, customise as little as possible, then check the result.

These rules summarise the [HIG](https://developer.apple.com/design/human-interface-guidelines)
as of December 2026. Each section links its source pages. Apple updates the HIG every
year: when a rule here and the linked page disagree, the page wins.

Websites are not covered here, even on an iPhone: use the frontend-ui-engineering skill.

## 1. Know the target
Write down the platforms the change ships on. Take them from the UI contract or the
grilled spec. Never assume them: an iPhone app is not automatically an iPad, Mac or
Vision Pro app. Each rule below names its platform when it doesn't apply to all.

## 2. Use the system component
| Need | Use (SwiftUI) | Not |
|---|---|---|
| Move between the app's main areas | `TabView` | a row of custom buttons |
| Drill into a hierarchy | `NavigationStack`, `NavigationSplitView` | a custom back button |
| Actions on the current view | `.toolbar` | a floating custom bar |
| A short, focused task | `.sheet` | a full-screen custom overlay |
| A choice after the person asked for an action | `.confirmationDialog` | an alert |
| A problem the person must act on, or confirming data loss | `.alert` | a toast that disappears |
| Settings and data entry | `Form`, `Toggle`, `Picker`, `TextField` | custom switches |
| Lists | `List` with `.swipeActions` and `.contextMenu` | a `ScrollView` of rows |
| Search | `.searchable` | a custom text field in the header |
| Interface icons | SF Symbols via `Label` or `Image(systemName:)` | PNG icons |
| Colors and text sizes | semantic colors and text styles (sections 4 and 5) | hex values and point sizes |

UIKit and AppKit have the same components (`UITabBarController`, `NSToolbar` and so on).
A custom control that replaces one of these needs a reason in the UI contract.
React Native and Flutter: see section 12.

## 3. Layout and safe areas
[Layout](https://developer.apple.com/design/human-interface-guidelines/layout) ·
[Designing for iPhone Duo](https://developer.apple.com/design/human-interface-guidelines/designing-for-iphone-duo)
- Keep controls and text inside the safe area. Only backgrounds may extend under bars,
  the Dynamic Island or the home indicator (`.ignoresSafeArea` on the background, never
  on the content).
- Choose the layout by size class (compact or regular), never by device model, screen
  size or orientation. Handle every combination, and keep the same features at every
  size.
- No fixed widths or heights on anything that holds text. The same screen may run on an
  iPhone, both displays of iPhone Duo, an iPad window or a resized Mac window.
- iPhone Duo puts tab bars and toolbars on the side. Use the system bars and size
  classes and the app adapts. Don't hard-code bar positions or redesign per pose.
- Put the most important content first, group related items, and make controls look
  different from content.
- macOS: no critical controls or information at the bottom of a window, and nothing
  behind the camera housing.

## 4. Typography and Dynamic Type
[Typography](https://developer.apple.com/design/human-interface-guidelines/typography)
- Use text styles (`.largeTitle`, `.headline`, `.body`, `.caption`), never
  `.font(.system(size:))`. A custom font scales with its style:
  `.font(.custom("Brand", size: 17, relativeTo: .body))`, or `UIFontMetrics` in UIKit.
- The layout must work at the largest accessibility text size: rows that sit side by
  side stack vertically (`ViewThatFits`, or `dynamicTypeSize.isAccessibilitySize`), body
  text wraps instead of truncating, and nothing is clipped.
- Icons that carry meaning grow with the text. SF Symbols do this when they take the
  text's font.
- Default and minimum sizes for custom styles:

| Platform | Default | Minimum |
|---|---|---|
| iOS, iPadOS | 17 pt | 11 pt |
| macOS | 13 pt | 10 pt |
| tvOS | 29 pt | 23 pt |
| visionOS | 17 pt | 12 pt |
| watchOS | 16 pt | 12 pt |

- Avoid light and thin weights, use few typefaces, and never bundle the San Francisco
  or New York fonts: the system already has them.

## 5. Color, Dark Mode and materials
[Color](https://developer.apple.com/design/human-interface-guidelines/color) ·
[Dark Mode](https://developer.apple.com/design/human-interface-guidelines/dark-mode) ·
[Materials](https://developer.apple.com/design/human-interface-guidelines/materials)
- Use semantic colors (`.primary`, `.secondary`, `Color(.systemBackground)`,
  `.tint`) or asset catalog colors with light, dark and high-contrast variants. Never a
  hard-coded hex or RGB value for text or backgrounds.
- Contrast at least 4.5:1 for text up to 17 pt, and 3:1 for 18 pt and larger or bold
  text, in both light and dark appearances.
- Never let color alone carry meaning: add a symbol, a shape or text.
- One color means one thing across the app. Don't give a system color (red, green) a
  different meaning.
- Follow the system appearance. No in-app light/dark setting and no forced
  `.preferredColorScheme`, unless the contract says the app is dark only (a media or
  camera app).
- Liquid Glass belongs to the controls and navigation layer that floats above content
  (tab bars, toolbars, sidebars). Never use it in the content layer. Standard bars
  already have it: don't give them custom backgrounds. Add `.glassEffect` to a custom
  control only when the contract asks for it, and tint glass only for the one primary
  action.

## 6. SF Symbols and icons
[SF Symbols](https://developer.apple.com/design/human-interface-guidelines/sf-symbols) ·
[Icons](https://developer.apple.com/design/human-interface-guidelines/icons)
- Use SF Symbols for interface icons. Check the symbol exists on the oldest OS version
  the app supports.
- Size a symbol with the text's font, not a frame, so its weight and size match the
  text next to it. Use `.imageScale` for emphasis.
- Let the system pick outline or fill (tab bars use fill). Use one rendering mode per
  context.
- Every icon-only button has an accessibility label: `Label("Delete", systemImage: "trash")`
  gives one for free.
- Use symbol animations only when they say something (a download finished, a state
  changed), never as decoration.
- Custom symbols start from the SF Symbols template, have a text label, and never copy
  Apple products.

## 7. Touch targets and buttons
[Accessibility](https://developer.apple.com/design/human-interface-guidelines/accessibility#Mobility) ·
[Buttons](https://developer.apple.com/design/human-interface-guidelines/buttons)

| Platform | Default target | Minimum |
|---|---|---|
| iOS, iPadOS, watchOS | 44 × 44 pt | 28 × 28 pt |
| macOS | 28 × 28 pt | 20 × 20 pt |
| tvOS | 66 × 66 pt | 56 × 56 pt |
| visionOS | 60 × 60 pt | 28 × 28 pt |

- Leave about 12 pt around a control with a visible border and about 24 pt around one
  without.
- Give the most likely action the prominent style. Show the preferred choice by style,
  not by size.
- A destructive action is never the primary button, and always comes with Cancel.
- A custom button has a pressed state. An action that takes time shows progress in the
  button.
- Use `Button`, not `.onTapGesture`, for anything a person taps: only `Button` gets
  focus, keyboard, VoiceOver and pointer support.
- macOS: a button that opens another window or view ends its title with "…".

## 8. Navigation, modals and alerts
[Tab bars](https://developer.apple.com/design/human-interface-guidelines/tab-bars) ·
[Toolbars](https://developer.apple.com/design/human-interface-guidelines/toolbars) ·
[Sidebars](https://developer.apple.com/design/human-interface-guidelines/sidebars) ·
[Modality](https://developer.apple.com/design/human-interface-guidelines/modality) ·
[Alerts](https://developer.apple.com/design/human-interface-guidelines/alerts) ·
[Gestures](https://developer.apple.com/design/human-interface-guidelines/gestures)
- Tab bars navigate and never run actions. They stay visible, every tab has a symbol
  and a label, and tabs are never hidden or disabled (show an empty state instead).
  Badges only for something that needs attention.
- Toolbars: few items, extra actions in a More menu, the standard Back and Close
  buttons, a title that names the content (not the app), and the prominent style for
  Done or Submit.
- Sidebars show at most two levels. Split views belong in regular width and keep the
  current selection highlighted.
- Present modally only for a short, self-contained task. Always give an obvious way to
  close it, confirm before closing loses data, and never stack one modal on another.
- Alerts are not for information, not for actions people can undo, and never at
  launch. The title says what happened. Buttons say what they do ("Delete Draft", not
  "OK"). A destructive button uses the destructive role, next to Cancel.
- Every gesture has a visible control that does the same thing. Use the simplest
  gesture for frequent actions, and never take over system gestures (screen edges,
  the visionOS palm gesture).

## 9. Accessibility
[Accessibility](https://developer.apple.com/design/human-interface-guidelines/accessibility) ·
[VoiceOver](https://developer.apple.com/design/human-interface-guidelines/voiceover)
- Every interactive element and every meaningful image has a short label. Decorative
  images are hidden from VoiceOver (`Image(decorative:)`, `.accessibilityHidden(true)`).
- Mark headings (`.accessibilityAddTraits(.isHeader)`), group elements that belong
  together (`.accessibilityElement(children: .combine)`), and keep reading order the
  same as visual order.
- Announce changes that happen out of sight, like a save finishing in the background.
- Respect Reduce Motion (swap slides and zooms for fades), Reduce Transparency,
  Increase Contrast and Differentiate Without Color. Read them from the environment
  (`accessibilityReduceMotion` and the others).
- Everything works with Full Keyboard Access and Voice Control: no custom shortcut
  overrides a system one, and a control's label matches its visible text.
- Nothing important disappears on a timer. Video and audio have captions and
  controls, and sounds that carry meaning come with haptics.

## 10. Motion and feedback
[Motion](https://developer.apple.com/design/human-interface-guidelines/motion) ·
[Feedback](https://developer.apple.com/design/human-interface-guidelines/feedback)
- Animate only to explain a change. Keep it short, follow the person's finger, and
  don't animate things people do many times a minute.
- visionOS: no motion at the edge of the field of view, fade (don't fly) to move
  objects, and never anchor content to the person's head.

## 11. Launch, onboarding, permissions and writing
[Launching](https://developer.apple.com/design/human-interface-guidelines/launching) ·
[Onboarding](https://developer.apple.com/design/human-interface-guidelines/onboarding) ·
[Privacy](https://developer.apple.com/design/human-interface-guidelines/privacy) ·
[Writing](https://developer.apple.com/design/human-interface-guidelines/writing)
- The launch screen looks like the first screen, without text or a logo splash. Restore
  where the person left off.
- Onboarding is short and optional. Teach by doing.
- Ask for a permission at the moment a feature needs it, not at launch. The purpose
  string says what the app does with it ("to tag photos with where you took them").
  Never put a custom screen before the system prompt that could mislead.
- Error messages say what happened and what to do next. Empty screens offer a next
  step. To send someone to a setting, link to it instead of describing the path.
- Pick one capitalization style and use it everywhere.

## 12. Platform conventions
- **iPadOS:** the tab bar sits at the top and can turn into a sidebar
  (`.tabViewStyle(.sidebarAdaptable)`). Support pointer, keyboard shortcuts and the menu
  bar, and make every menu command reachable in the app's UI too.
  [Designing for iPadOS](https://developer.apple.com/design/human-interface-guidelines/designing-for-ipados)
- **macOS:** keep the standard menus in their standard order with their standard
  shortcuts, make every toolbar item a menu command too, let windows resize, and use a
  `Settings` scene for preferences.
  [The menu bar](https://developer.apple.com/design/human-interface-guidelines/the-menu-bar) ·
  [Designing for macOS](https://developer.apple.com/design/human-interface-guidelines/designing-for-macos)
- **watchOS:** one glanceable screen per task, a shallow hierarchy, the Digital Crown
  for scrolling, full-width buttons for primary actions, no more than two or three
  controls side by side, and as few loading spinners as possible. The app works
  without the iPhone.
  [Designing for watchOS](https://developer.apple.com/design/human-interface-guidelines/designing-for-watchos)
- **tvOS:** everything works through focus. Focus never shows by color alone, primary
  content stays 60 pt from the top and bottom and 80 pt from the sides.
  [Designing for tvOS](https://developer.apple.com/design/human-interface-guidelines/designing-for-tvos)
- **visionOS:** windows for UI and immersion only for the key moments. Keep content in
  the field of view, favour wide over tall layouts, use glass backgrounds and
  circular or capsule buttons with room around them, and 2D text.
  [Designing for visionOS](https://developer.apple.com/design/human-interface-guidelines/designing-for-visionos)
- **Right-to-left languages:** use leading and trailing, never left and right. Flip
  navigation and progress, never photos, logos, clocks or the digits inside a number.
  [Right to left](https://developer.apple.com/design/human-interface-guidelines/right-to-left)
- **React Native and Flutter:** the same rules apply through their own APIs. Keep font
  scaling on (`allowFontScaling`, `MediaQuery.textScaler`), use safe-area insets
  (`react-native-safe-area-context`, `SafeArea`), system colors (`PlatformColor`,
  `CupertinoColors`), and labels (`accessibilityLabel`, `Semantics`).

## 13. Example
A row and a delete action that follow sections 4 to 9 with no custom styling.

```swift
import SwiftUI

struct DraftRow: View {
    let draft: Draft
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading))
            : AnyLayout(HStackLayout())
        layout {
            Text(draft.title)
                .font(.body)
            Spacer()
            Text(draft.updated, style: .relative)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

struct DraftsView: View {
    @State private var drafts: [Draft] = []
    @State private var pendingDelete: Draft?

    var body: some View {
        NavigationStack {
            List(drafts) { draft in
                DraftRow(draft: draft)
                    .swipeActions {
                        Button("Delete", systemImage: "trash", role: .destructive) {
                            pendingDelete = draft
                        }
                    }
            }
            .navigationTitle("Drafts")
            .toolbar {
                Button("New Draft", systemImage: "square.and.pencil", action: newDraft)
            }
            .confirmationDialog(
                "Delete this draft?",
                isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
                titleVisibility: .visible
            ) {
                Button("Delete Draft", role: .destructive) { delete(pendingDelete) }
                Button("Cancel", role: .cancel) {}
            }
        }
    }

    private func newDraft() {
        drafts.insert(Draft(), at: 0)
    }

    private func delete(_ draft: Draft?) {
        drafts.removeAll { $0.id == draft?.id }
    }
}
```

## 14. Check it
Search the diff for the usual problems. Each hit needs fixing or a reason in the
contract:

```bash
rg -n '\.font\(\.system\(size:|systemFont\(ofSize:|Color\(red:|Color\(hex|#colorLiteral|UIColor\(red:' --glob '*.swift'
rg -n 'preferredColorScheme|onTapGesture|lineLimit\(1\)|ignoresSafeArea|\.frame\(width: *[0-9]' --glob '*.swift'
```

Then run the app the way people with different settings use it. This works from any
editor's terminal on a Mac with Xcode:

```bash
xcrun simctl ui booted appearance dark
xcrun simctl ui booted content_size accessibility-extra-extra-extra-large
```

Add one UI test per screen that runs Apple's built-in accessibility audit. It catches
missing labels, small targets, low contrast and clipped text:

```swift
func testDraftsPassesAccessibilityAudit() throws {
    let app = XCUIApplication()
    app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
    app.launch()
    try app.performAccessibilityAudit()
}
```

Launch once with `-AppleLanguages (ar)` to check right-to-left layout. Run the tests
with `xcodebuild test`. When no Mac is available, review against sections 3 to 12 from
the code and say so in the report.

## In a TBV project
The UI contract names the target platforms, the size classes and the largest text size
each screen must handle (ui-prototype skill). Build exactly that. Code follows TBV's
rules: the least code that does the job, no comments, no new dependency for something
SwiftUI or UIKit already does. Gaps in screens outside the slice go under FLAG
CANDIDATES, not into the diff.

## Never
- A fixed font size, a hard-coded color, or a layout chosen by device model.
- Content or controls outside the safe area.
- An icon-only control without an accessibility label, or a tap target under the
  platform minimum.
- Color as the only signal, or contrast under 4.5:1 for body text in either appearance.
- `.onTapGesture` where a `Button` belongs.
- An alert at launch, an "OK" button on a destructive alert, or a destructive action
  as the primary button.
- A tab bar that runs actions, or a tab that hides or disables itself.
- Liquid Glass in the content layer, or custom backgrounds on system bars.
- A permission prompt at launch, or a custom screen before it that could mislead.
- An in-app light/dark switch, or motion that ignores Reduce Motion.
