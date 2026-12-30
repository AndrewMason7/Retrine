# Native Queue History Harness

Mac Catalyst host harness verifying the production Native Queue History Logos hooks, sources, and real image/metadata dependencies:

- `tweak/Sources/Native/Player/QueueHistory.x` (preprocessed via `logos.pl -c generator=internal`)
- `tweak/Sources/Native/Player/SGNativeQueueHistory.m`
- `tweak/Sources/Native/Player/SGNativeQueueHistoryViews.m`
- `tweak/Sources/Native/Player/SGNativeQueueHistoryMedia.m`
- `tweak/Sources/Shared/Player/SGQueueHistory.m`
- `tweak/Sources/Shared/ImageFraming/SGImageFraming.m`
- `tweak/Sources/Shared/SpotifyMetadata/SGShowCover.m`
- `tweak/Sources/Shared/AdBlock/Protobuf.m`
- `tweak/Sources/Core/SGLog.m`

It defines a minimal `_TtC14Queue_ViewImpl19QueueViewController` (inheriting from a base controller that implements optional scroll/reorder delegate selectors) matching Spotify 9.2.10's layout (`contentContainerView` -> `queueHeaderStackView` (`[queueHeaderView, currentTrackContainerView]`) + `tableView` pinned `top == queueHeaderStackView.bottom` + `sessionModifiersView`) so `QueueHistory.x`'s `%ctor` installs real Logos hooks and optional delegate callbacks at launch.

Coverage includes:

- Real Logos hooks on `_TtC14Queue_ViewImpl19QueueViewController`, `UITableView` (`setContentOffset:`, `setContentOffset:animated:`, `setHidden:`, `layoutSubviews`), `UIStackView` (`hitTest:withEvent:`), reorder delegate callbacks, and superclass-preserving `sg_installDelegateHook`
- Activation/deactivation gates, zero nested `UITableView`, `tableTopConstraint` fail-closed & non-clobbering inactive restoration, and `_baseBottomInset` preservation when Spotify resets `contentInset.bottom`
- `CGPointZero` offset remapping vs animated status-bar `scrollsToTop`, sheet expansion (`460pt` -> `844pt`), 1-/2-track slow drag snap, Upcoming downward flick clamp, and 10-track gentle upward flick
- Reorder drag autoscroll clamping (`>= restOffset`) and Edit mode detection via `tableDidLayoutSubviews`
- Zero permanent GPU mask on Now Playing at rest, fully cut-masked row cleanup (`layer.mask == nil`, `alpha == 0`, `accessibilityElementsHidden == YES`), and deactivate cleanup (`_pinnedHeaderView` removed, `decelerationRate == Normal`, original interaction restored)
- RTL Clear button alignment, VoiceOver visibility/labels/actions (Explicit, 19+, empty title formatting), and Increase Contrast colors
- Fetch loop prevention (feature OFF = 0 fetches, empty History = single fetch), `_lastFetchedUpcoming` delimiter filtering, context-switch clearing, OOB/negative selection bounds checks, and `SGDJQueueDidSelectTrackNotification` handling
- Multi-session `holdEmpty`, `clearHistory` from pulled-down offset (including mid-glide refresh survival), per-session media cancel isolation, reappear placeholder cover reload, `SGAccountDidChange` reset, `playerStateDidReport:` observer dispatch
- Strict URI allowlists rejecting malformed/traversal/query URIs and untrusted cover hosts (e.g. `https://127.0.0.1`), plus real `SGImageFraming` rendering and `SGShowCover` protobuf parsing

Run from the repository root:

```sh
THEOS=/path/to/theos sh harness/native-queue-history/check.sh
```
