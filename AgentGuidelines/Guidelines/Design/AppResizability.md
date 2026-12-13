# App Resizability

Apply this guide to the window configurations the product supports or the owner wants to add. General resizing and Duo-specific readiness can have different scopes. [Optional platform capabilities](../Development.md#optional-platform-capabilities)

A person can fold an iPhone Duo while editing, resize an iPad window while a sheet is open, or move a window to another display. Design for a change in the space available to the current scene while the task is in progress. Apple describes how the linked SDK affects Duo layout, including vertical bars for apps built with the iOS 27.1 SDK or later. [Prepare your app for iPhone Duo](https://developer.apple.com/iphone-duo/prepare/)

## Layout and scene ownership

- Start with a layout that fits the proposed space. Measure the containing view when a decision needs its dimensions. In UIKit, read the current view’s bounds, traits and safe area as they change. Use the actual window scene for display-specific information. A launch-time measurement goes stale during a fold.
- Let content determine when columns collapse, controls wrap or media needs a different fit. A regular-width iPhone can use the same wide layout as an iPad. Reserve idiom and orientation checks for behavior that genuinely depends on that hardware or orientation.
- Read each safe-area edge independently. Keep important content and hit targets reachable as system bars change edges. Give toolbar actions meaningful labels and images so they remain recognizable in vertical placement and overflow. Follow the [SwiftUI system-control placement policy](../Swift/SwiftUI.md#system-control-placement).
- Keep navigation, selection and editing state with their existing owners across layout changes. Bind window-specific presentation and lifecycle work to the scene that initiated it. When verifying more than one scene, resize one while the other retains its own selection.
- For a project-wide readiness review, inspect the built target’s launch screen, scene configuration, effective orientation declarations and full-screen compatibility settings. Decide any compatibility change against the supported OS versions and test the resulting layout. [Apple’s full-screen migration guidance](https://developer.apple.com/documentation/technotes/tn3192-migrating-your-app-from-the-deprecated-uirequiresfullscreen-key)

## Runtime verification

Start a representative task with visible state, such as a selected document or unsaved text. Move between the supported narrow and wide sizes and back in the same running scene. Check the content, focus, selection, editing state and access to primary actions after each transition. Exercise relevant Dynamic Type sizes, long translations and constrained toolbar overflow.

For Duo readiness, exercise folded and unfolded presentations in the Duo simulator or on an authorized device, including a bar that changes placement. A resizable simulator can establish general window behavior. Record the SDK, destination, transitions, observed result and any Duo-specific behavior still unverified. Follow the [device interaction guide](../Xcode/DeviceInteraction.md) for session ownership and evidence.
