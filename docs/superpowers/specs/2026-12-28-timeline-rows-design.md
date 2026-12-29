# Timeline rows: a row for every person and every screen (ARI-1282)

Asked by the owner on 2026-12-28: "one screen, two screens, all different items on the screen are their own row", "to select what screen is there". The owner tried a sketch of it the same day and said: switch, and build it.

## What people see

- Under the Layout row there is a row for each item in the take: Me, each guest by name, Camera 2 where it is an item of the layout (Studio takes), and each screen. Order: Me, guests, Camera 2, screens.
- A bar means it is in the video there. Plain empty means it was recorded and doesn't show. Stripes mean there is no recording of it there, like a guest who came later ("Not here yet" where it fits, else "No recording"). Nothing can be shown on stripes.
- **A click only selects.** The bar gets an outline, and so does the item in the picture, and the playhead goes there. Selecting it in the picture outlines its bar at the playhead. It is one selection, the one the picture has today (`pickedCard`), with the time it was picked at.
- **Hide** (the button that is there for a picked item today, the Delete key, or a right-click) hides exactly the bar that is outlined, also when that bar goes over several layouts. The others fill the space. The last item can't be hidden: Hide is off then, and its tooltip says why.
- **Point at an empty stretch** and a dashed outline says what a click does: Switch to Screen 2, Show Screen 2, or Add Sam. The outline is as long as what will change. A click does it, and selects the new bar.
- **Screens switch.** When one screen shows there and only one fits the layout, a click on another screen's row takes its place. Side by side and Staggered show several, so there it is added. A picked screen has **Show both screens** (three or more: Show all screens) where only one shows.
- A plain drag moves the playhead everywhere, as now. A click is a press without a drag.
- An end of a bar can be dragged only where the Layout row can do the same today. Don't invent a second way of cutting layouts.
- The rows fold under an arrow beside Layout. Open the first time, then remembered. With one item (only you), there are no rows and no arrow, and the timeline is exactly as today.
- The row is called **Layout** in every take, never Screen, and a click on it does the same in every take: it opens the layouts for that spot. The right-click stays.
- People have one color and screens another, neither used by a layer kind. The Layout row's own bars turn neutral, so color means who.
- Names: Me, the guest's own name, Camera 2, Screen with one screen, Screen 1 and Screen 2 with more. Tooltips say the monitor's name if the take has it.

## Rules

- Nothing about recording or the saved files changes. The rows are worked out from the layouts that are saved already (`SceneLayout.shows`, `hiding`, `showing`, `turned(to:)`), so older takes have them too, and every change is one undo step.
- Hiding or showing goes through the same functions as today, so cards keep their own place, crop and level when they come back.
- Items stay in time with each other. A bar can't be moved in time.
- Follow my mouse makes many short parts. Neighbours that both show an item are one bar.
- Cuts, splits, inserted parts and moved parts draw as they do on the Layout row.
- The rows are part of the timeline's height: it scrolls if it doesn't fit, and never pushes the picture out of the window.
- VoiceOver: each row has a name, each bar is an element with its times, and Hide and Show are actions.

## Parts

| Part | Where |
|---|---|
| Which stretches show, are hidden, or have no recording. No SwiftUI, tested apart | `Sources/Document/ItemRows.swift` |
| Hide a bar, show or switch at a spot, one undo step | `EditorModel+Cards.swift` |
| Drawing, clicks, the dashed outline, folding | `EditTimeline` in `EditorView.swift`, a file of its own for the rows |

## Not in it

A guest sharing their own screen. Moving an item in time. A sound row for each person: that is Separate Tracks on export.
