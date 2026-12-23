import Document
import Editing
import Transcription

/// Every explanation in the How to card. docs/CAPABILITIES.md carries the same text, checked by a test.
struct HelpSection {
    struct Entry {
        let name: String
        var keys: [String] = []
        let text: String
        /// An entry or section this one leads to. The card shows it as a row you can click.
        var go: String?
    }

    let title: String
    /// Which part of the app it is about.
    let group: String
    var note: String?
    let entries: [Entry]
}

enum HelpCatalog {
    static let sections: [HelpSection] = [
        .init(title: "What you can do", group: "What you can do", note: "Everything the app does, by area. Click a row to read how.", entries: [
            .init(name: "Recording and fixing as you go", text: "Record, cut a flub with X, scrub back along the recording bar, record over it with E, then carry on. Nothing is deleted.", go: "Scrap"),
            .init(name: "Screen sharing", text: "Show a window or app while you talk, over you or under you. Switch any time, even while recording.", go: "Share your screen, step by step"),
            .init(name: "Import a video you filmed separately", text: "Bring in a video from another camera and line it up with the mic recorded here.", go: "Line up a video you filmed separately"),
            .init(name: "Editing: insert, record over, masking", text: "Cut parts, add something you forgot, replace a part with a better try, and hide faces or names.", go: "Record over"),
            .init(name: "Notes", text: "Write on the picture for whoever edits the video next. A note is never in the exported picture.", go: "Add a note, step by step"),
            .init(name: "Tags", text: "Mark what each note should become, such as a photo, a logo or b-roll, and where it goes.", go: "Tag a note"),
            .init(name: "Cleaning up (Items)", text: "Items lists every cut and everything left to check. Clean up finds repeats, long pauses and fillers for you.", go: "Items"),
            .init(name: "Editing with the transcript", text: "Make a transcript, then cut your video by deleting words.", go: "Make transcript"),
            .init(name: "Color and palettes", text: "Pick a palette, or make one from a photo. Fix light and color in one click.", go: "Color"),
            .init(name: "Sound for your voice", text: "Pick a sound for your voice, or make one from a recording you like.", go: "Sound"),
            .init(name: "Two cameras", text: "Film with a second camera, then switch between them on the timeline.", go: "Second camera while recording"),
            .init(name: "Export and Claude, AI", text: "Save a final video or a raw package. Copy your video to Claude, or let it clean up your cuts.", go: "Export"),
            .init(name: "Take the tour", text: "A short walk around the window. It points at each part and says what it does.", go: "Show the tour"),
        ]),
        .init(title: "Start here", group: "Start here", note: "Recording and editing should be simple. This gets you the best raw footage, without the fidgeting.", entries: [
            .init(name: "1. Record", keys: ["R"], text: "Pick your camera and mic at the top. Press R to start, Space to pause and Cmd . to stop."),
            .init(name: "2. Messed up? Mark it", keys: ["X"], text: "Press X, then say it again. The sentence you just said is marked to cut. Or press E to go back and fix it right away, then E again to keep recording."),
            .init(name: "3. Fix it", text: "Open the Cutting room and click a take. Cut a part, record over it, or add something you forgot. Your recording is never changed, so you can always undo."),
            .init(name: "4. Get help with the cuts", text: "In the take, click Make transcript. Then click Items and Clean up. It cuts repeats, long pauses and ums for you, and Cmd Z brings them back."),
            .init(name: "5. Send it off", text: "Click Export. Final video is ready to post. Raw package is for an editor."),
            .init(name: "Show the tour", text: "Under Help, choose Show Tour. It points at each part of the window and says what it does. There is one for recording and one for editing a take. Show Notes Tour is only about notes."),
            .init(name: "What's new guide", text: "Under Help, choose What's New in OpenCam. A few pages with pictures: what changed, the new shape of the app, and how to plan and finish a video with notes. It opens by itself once after an update, and Settings, General has it too."),
            .init(name: "Not sure what something does?", keys: ["?"], text: "Rest the mouse on it to find out. Then press ? to read more about it here."),
        ]),
        .init(title: "The window", group: "Start here", entries: [
            .init(name: "Record and Cutting room", text: "Rooms are on the left. Record is where you film. The Cutting room has every take, and it's where you edit them. Home, Ideas, Skills and Styles show up there too, once there is something in them. Stop a take before you change rooms."),
            .init(name: "Fold the side panel", keys: ["Ctrl Cmd S"], text: "Click the panel button beside the name OpenCam. Only the icons stay, so your video and footage get more room. Put the mouse on an icon to see its name at once. Click the button again to bring the names back. OpenCam remembers it. In a small window it is always icons."),
            .init(name: "Last take", text: "The card at the bottom left opens the take you recorded last."),
            .init(name: "Wallpaper", text: "In Settings, Look. Dusk, Dune, Night, or a picture of yours behind the window. It is never in a recording or a video, and your camera's picture is never tinted by it."),
        ]),
        .init(title: "Record", group: "Recording", entries: [
            .init(name: "Record", keys: ["R"], text: "Starts a new take. You don't have to wait for the last one to be copied or sent."),
            .init(name: "Pause, Resume", keys: ["Space"],
                  text: "Nothing is recorded while paused. Resume continues the same video with no gap. While a new take is paused, Space plays it back instead, and Continue recording records again."),
            .init(name: "Continue recording after a pause", keys: ["Return"],
                  text: "While a new take is paused, records again at the end of the take, as one video. The recording bar goes back to what you are recording."),
            .init(name: "Play back while paused", keys: ["Space"],
                  text: "While a new take is paused, click the recording bar where to start, then press Space or click Play. The take plays where the camera picture was, mirrored, zoomed and framed the same, with sound. With nothing clicked, or after it played to the end, it plays from the start of your last sentence. The last second or two before the pause is still being saved, so a click there plays from just before it. Press Space again to stop. Playing never records."),
            .init(name: "Stop", keys: ["Cmd ."], text: "Ends the take and saves it."),
            .init(name: "If something goes wrong", text: "Your take is saved while you record. If the app or your Mac stops, open OpenCam again: the take is in the Cutting room, up to where it stopped. If the camera freezes, your sound is still saved, with the last picture held. If the mic goes quiet, a message says so. If your Mac goes to sleep or the disk is nearly full, the take is stopped and saved."),
            .init(name: "Restart", keys: ["Cmd R"], text: "Throws away what you're recording and starts again right away, from the top of your script. The old try goes to the Trash."),
            .init(name: "Cancel recording", keys: ["Cmd Delete"], text: "Stops and doesn't keep it. Your script goes back to the top. The recording goes to the Trash, and you can click Put it back."),
            .init(name: "Mute", keys: ["M"],
                  text: "The video keeps recording, with silence. It stays muted until you press M again."),
        ]),
        .init(title: "Camera and sound", group: "Recording", entries: [
            .init(name: "Camera, mic and format", text: "The menus at the top pick your camera and mic. The picture is never scaled. You can't change them during a take."),
            .init(name: "Camera on and off", text: "To save battery, the camera and mic are only on when you need them. Click the black picture to see yourself, or just press R. They go off after a take, when you edit, when the window is hidden, and after 2 minutes without a click or key."),
            .init(name: "Camera settings", text: "Click Picture, beside the mic menu, to pick the size, frames a second and type. Auto uses the best your camera offers, and tries a smaller one if nothing arrives. If your camera sends its picture the other way up, with black bars, the size is turned around for you before you record. A green dot means the picture is arriving. An Osmo sends only 720p, 1080p or 4K over USB, wide or tall. For 2.7K or 3K, click Use its card to record to its own card."),
            .init(name: "Zoom the picture", text: "In Picture, the Zoom slider zooms in on the middle of your camera's picture, from 1x (all of it) up to 4x. The buttons jump to 1x, 1.5x, 2x or 3x, and the one you are on is filled in. With an iPhone that has two lenses there is also 0.5x, its wider lens. Choose it here, as the phone's own screen has no lens choice. The lens can't change during a take. Each time the camera starts, or comes back after a pause on the phone, the app tells the iPhone its lens again, so the picture switches once for a moment. If it still doesn't match the filled-in button, click that button. When you are zoomed in, two more sliders move left and right and up and down. Zoom is kept for each camera. Your recording always keeps the whole picture: only the finished video is zoomed, so you can change it later in the editor. A big zoom looks softer, because it is a smaller part of the picture. Zoom works with any camera."),
            .init(name: "Camera look", text: "In Picture, when your camera can do it. Wider view turns on Center Stage, which uses an iPhone's wide lens and keeps you in the picture. It is also in Control Center. Video Effects opens the Mac's panel for Studio Light, portrait and reactions. Your Mac does not let an app change a camera's zoom or focus, so zoom is done on the picture."),
            .init(name: "Another app took the camera", text: "If another app opens your camera while you record, macOS may make the picture smaller. OpenCam keeps recording at the first size and puts the smaller picture in the middle with black bars, so nothing is stretched. It says so at the top, tries to set your size again, and adds a note to the take's timeline where it happened. Notes never show in an export."),
            .init(name: "Frame", text: "Makes the video horizontal, vertical, or the camera's own shape. Pick it before recording, or change it later in the editor. In the editor, Frame: expanded widens your frame with a bigger scene made by AI.", go: "Frame expansion"),
            .init(name: "Mirror", text: "In the Picture panel. Flips what this camera shows left to right, for new takes. The recording isn't changed, so Flip Picture takes it back."),
            .init(name: "Levels", text: "The Audio bar under the picture is how loud you are. If it says CLIP, you're too loud: turn the mic down or move back. Drops are frames the Mac couldn't keep up with. There should be none."),
            .init(name: "No picture", text: "Click Reconnect. If that doesn't help, turn the camera off, unplug it, wait 10 seconds, plug it in and turn it on. On an Osmo, tap Webcam on its screen. Copy Camera Details, in the Help menu, copies what the camera was asked for and what it sends."),
        ]),
        .init(title: "Notes while you record", group: "Recording", note: "Write on the picture the moment you think of it. Recording goes on. The notes are in the take when you open it.", entries: [
            .init(name: "Add a note while recording", text: "While you record, or while the take is paused, double-click the picture where the note should go. Type it and press Enter. Option or Shift Enter starts a new line, and Esc drops it. The note starts at the moment you double-clicked, however long you type. Drag its edge, or the grip at its top, to move it. Under it you can pick a tag and where it goes. The recording keys wait while you type. Notes are only on your screen, never in the video."),
            .init(name: "End a note while recording", text: "A note you wrote stays on the picture as a small label. Click End now on it, and the note stops at that moment. Recording goes on. If you don't, the note lasts until the take ends, and you can end it later in the editor."),
        ]),
        .init(title: "Marking mistakes", group: "Recording", note: "Mark what went wrong while you record. Nothing is deleted, and you can put it back later.", entries: [
            .init(name: "Scrap", keys: ["X"],
                  text: "Press it right after you flub a sentence to mark that sentence to cut. Press it again, any time before you say something new, to go back another sentence, as far as the start. It goes past parts that are already cut, so every press cuts something new. The bar zooms out to show where it starts. The red dashes on the recording bar show what it cuts. If it can't find where the sentence starts, it cuts 10 seconds."),
            .init(name: "Cut in", keys: ["I"],
                  text: "Marks where a bad part starts. Press Cut out where it ends."),
            .init(name: "Cut out", keys: ["O"], text: "Marks where the bad part ends. Press Cut in first."),
            .init(name: "Back line", keys: ["B"],
                  text: "Redo a line of your script. The script goes back one line, and your last try at that line is marked to cut. To go back further, click an earlier line."),
            .init(name: "Star", keys: ["K"], text: "Marks a moment you liked."),
            .init(name: "Undo", keys: ["Cmd Z"], text: "Takes back your last mark or layout change. Shift Cmd Z does it again."),
            .init(name: "Cut an older part", keys: ["Delete"], text: "Click a sentence on the recording bar, or drag over any part of it. Clicking an older part pauses the take. Its words show below. Click Cut this, or press Delete. Cmd Z puts it back. Scrap still cuts the last thing you said."),
            .init(name: "The recording bar",
                  text: "Your video as you record it. Each blue block is a sentence, with your words in it. Red is cut, gray is muted, a yellow line is where you paused. The thin bar below is the whole take. Words need macOS 26. Without them you see your sound."),
            .init(name: "Show cuts", keys: ["H"], text: "Hide the cut parts to see only what stays. They are still there. Playing back while they are hidden skips them."),
            .init(name: "Split while paused", keys: ["S"],
                  text: "While a new take is paused, click the recording bar, then press S or click Split. The take is split there, and the editor shows it. With nothing clicked, it splits where you paused. On a split, the button says Remove split and takes it away. Cmd Z puts it back."),
            .init(name: "Bring a cut back", keys: ["Delete"],
                  text: "While a new take is paused, click a red cut on the recording bar, then click Don't cut or press Delete. That part stays in the video after all. Cmd Z cuts it again. Delete brings back only a cut you clicked, so pressing it twice never undoes the cut it just made."),
            .init(name: "See the whole take", keys: ["Cmd 0", "Cmd +", "Cmd -"], text: "While recording or paused, scroll on the recording bar to look back, or drag the thin bar below it. Pinch or use the slider to zoom. Whole take shows everything so far. Back to live follows what you're recording again."),
            .init(name: "Adjust a mark", keys: ["Option Left", "Option Right"],
                  text: "A new mark has a white outline for 6 seconds. These keys move its start, and adding Shift moves its end. You can also drag marks on the timeline during a take."),
            .init(name: "Change what a button does",
                  text: "Right-click Scrap, Cut in, Cut out or Back line to set how far it goes."),
        ]),
        .init(title: "Script", group: "Recording", note: "Read from a script while you record. You can fix the words as you go.", entries: [
            .init(name: "New Script", keys: ["Cmd N"], text: "An empty script, ready to type or paste into. It saves itself when you click away."),
            .init(name: "Generate Script", keys: ["Cmd Shift N"], text: "Say what it's about, or paste a link anywhere in it. Pick a type, a style and a length, and click Generate. If your content library has audiences, an Audience menu picks who it is for, and None leaves it out. The sheet closes and the script panel shows the writing. It writes three versions at the same time, a Story, a Cost and a Claim, and shows them under Pick one. Click Use This on one and it opens ready to read. Discard drops all three, and they stay in your training data. For long scripts the three are only openings: Use This writes the rest after the one you pick, keeping it word for word. Cancel in the panel stops it. It uses your Claude plan."),
            .init(name: "Rate a script", text: "Click Good or Bad above a script that was written for you, and say why. It is kept in your training data, and the next one takes it into account."),
            .init(name: "Train on this", text: "Under a script that was written for you, click Train on this when it is how you want it, after you have edited it. Type why in the Why box first if you like. It keeps the script as it is now, what you changed from the version you picked, and your reason, in your training data on this Mac. Click it again later to keep a newer version. The next scripts are written with your trained ones as examples. Settings, AI, Learning, under Training data has Export... to copy everything for you to use. Nothing is sent anywhere."),
            .init(name: "Copy a style", text: "In Generate Script, pick Style, From a link or video. Paste a reel's link or drop its video in, or paste its words. The script copies how that reel is written, never its words. Save This Style keeps it in the Style menu. Add to Style adds the reel to a saved style. It asks first, and the old version goes to the Trash."),
            .init(name: "Content library folder", text: "In Settings, AI, Scripts. Your playbook, script types and styles are read from this folder each time. Leave it empty to use the built-in types. Every script the app writes is also kept in your training data, with what went in and how you rated it. Your ratings are kept there too, never in this folder. Settings, AI, Learning, under Training data has Show in Finder for it."),
            .init(name: "Edit Script", keys: ["Cmd E"], text: "Double-click a line and type. You can do it while recording too. Click away or press Cmd Return to save, or Esc to go back to how it was. Follow Voice waits until you're done."),
            .init(name: "Open Script", keys: ["Cmd O"],
                  text: "Opens a text or Markdown file. Recent ones are in the Script menu."),
            .init(name: "Name a script", text: "Click its name, above the script. Files you keep in other folders can't be renamed here."),
            .init(name: "Script: side, box, off", keys: ["T"],
                  text: "Shows the script beside the picture, in a box over it, or not at all."),
            .init(name: "Move the script box", text: "Drag the box anywhere on the picture. Drag a corner or an edge to make it wider, taller or smaller. Double-click its top bar to put it back. The box is never in your video."),
            .init(name: "Move a line", keys: ["Up", "Down"], text: "Moves without marking a cut. You can also click a line."),
            .init(name: "Text size", keys: ["+", "-"], text: "Makes the script larger or smaller. The two letter buttons above the script do the same."),
            .init(name: "Follow Voice", keys: ["V"], text: "Follow Voice moves the script for you as you read it aloud. It listens on this Mac only, in English, also while you are paused or muted. It ignores the take playing back, so watching it never moves the script. It only moves forward, and it never changes the recording."),
        ]),
        .init(title: "Screen sharing", group: "Recording", note: "Record your screen while you talk. There are two ways to show it, and you can switch at any time, even while recording.", entries: [
            .init(name: "Share your screen, step by step", text: "1. Click Add screen above the picture.\n2. Pick a window or app.\n3. Press 2 to show it over you, 3 to show you over it, or 1 for just you.\n4. Press R to record. You can switch any time while recording.\n5. Stop. You and your screen are saved as two videos.\nTo change when it shows, open the take and use the Screen row of the timeline."),
            .init(name: "Add screen", text: "Click it above the picture and pick a screen, window or app. A window or app is best: a whole screen can show OpenCam too. The box takes the window's shape. The size it's recorded at is at the right."),
            .init(name: "Screen over me", keys: ["2"], text: "You fill the picture, and your screen floats over you in a rounded rectangle."),
            .init(name: "Me over screen", keys: ["3"], text: "Your screen fills the picture, and you move down to the bottom."),
            .init(name: "Just me", keys: ["1"], text: "Hides the screen. Press 2 or 3 to bring it back."),
            .init(name: "Fill", text: "With you over the screen: your screen covers the whole picture, and its edges may be cut off. Off shows all of it."),
            .init(name: "Move it", text: "Drag the floating rectangle to move it, or a corner to resize it. Moves you make while recording are in the video."),
            .init(name: "Remove screen", text: "The X on your screen, or right-click it for more. You can add, change or remove a screen while recording, and the video goes on."),
            .init(name: "From another app", keys: ["Control Option 1", "2", "3"],
                  text: "Switches while you're in the app you're showing. Control Option Space pauses."),
            .init(name: "Change it later", text: "Open the take. On the Screen row of the timeline, drag the ends of a bar to change when your screen shows, or right-click for the layout."),
            .init(name: "What gets saved", text: "Two separate videos, you and your screen. Export puts them together."),
        ]),
        .init(title: "Studio", group: "Recording", note: "Record two people. Everything in the Record room works here too.", entries: [
            .init(name: "Studio", text: "A room of its own for recording two people. Click Studio on the left. It records like the Record room, with the same camera and mic, and the picture can show both of you. Space pauses and resumes, and it stays one video."),
            .init(name: "People panel", text: "Who is in the studio, beside the picture. It shows your camera and mic, each guest, how each of you is recorded, and how much of your guest's recording is here. Script, at its top, has your script. To hide it for a bigger picture, click the button in its corner. People, above the picture, brings it back."),
            .init(name: "Layouts on one key", keys: ["1", "2", "3", "4", "5", "6", "7", "8"], text: "Click a small picture above the big one, or press its number, also while recording. 1 is just you, 2 the screen over you, 3 you over the screen, 4 Side by Side, 5 Stacked, 6 your guest big, 7 Screen Beside and 8 Screen Stage. Only the ones that fit who is in the room are shown. While you share a screen, Control Option and the number work in any app. Each change is saved with the take, so you can change it later."),
            .init(name: "Screen menu", text: "Everything about the screen you share, also while recording. Change it, show all of it with Fit or cover its place with Fill, and pick which side it is on. Stop Sharing takes it away. It is above the picture while a screen is shared."),
            .init(name: "What you can change while recording", text: "At any time: the layout, the screen and how it is shown, who is in the picture, mute, markers, Star and Scrap, and inviting a guest. Held until you stop: the camera, its size and frame rate, the mic and Frame, so your recording stays one video of one size."),
            .init(name: "The bottom row in the Studio", text: "Stop, Pause, Mute, Marker, Star, Scrap and Undo. More has the rest: Cut In, Cut Out and Back Line, where your script shows, and starting over. Their keys work as always."),
            .init(name: "Side by side", text: "With a second camera or a screen, click Layout above the picture, or right-click the picture. Side by Side and Stacked share it between two. Speaker makes one big, with the rest small in the corner. Screen Beside makes the screen big, with people in a column next to it. Screen Stage puts people on top and the screen below. You can change it while recording, and your face is kept in the picture."),
            .init(name: "Show only one", text: "Right-click a picture and choose Full Screen to show only that one, or Hide to take it away. Show brings it back. Everything is still recorded."),
            .init(name: "Marker", keys: ["D"], text: "Marks this moment while you record, to find it again when you edit. It cuts nothing. Cmd Z takes it back."),
            .init(name: "Invite with a link", text: "Your guest joins from a link, in Chrome, Safari or Edge, with nothing to install. In the Studio, click Invite with a link in the People panel. The link is copied: send it to them. You can do it while you record too: they are recorded from the moment they join. You see each other in the picture. Each of you is recorded on your own computer at full quality, so your picture and voice and theirs are separate files, and theirs comes to this Mac while you talk. After Stop it goes into the take by itself, lined up with yours. End call waits for the rest of theirs. Set up calls once, in Settings, Calls."),
            .init(name: "Record a call", text: "Start your Zoom, Meet or FaceTime call first, with the same camera if you like. In the Studio, click Share a call's window in the People panel, and pick the call's window. The two of you share the picture, and the call's sound is recorded as your guest's own voice, apart from yours. Wear headphones, or your mic hears them too. To turn that sound off, or on for another app, right-click the call's picture and click Record Its Sound. Tell your guest you are recording."),
            .init(name: "Your guest's voice", text: "In a podcast take, click Guest under the picture. Rename them, change how loud they are, remove noise, pick a sound, turn them off, or silence them in the part you selected. None of it changes your own voice. A cut takes both of you."),
            .init(name: "Add a guest", text: "Did your guest record themselves? Open the podcast take, click Guest and choose Add Guest, then pick their video. It's copied into the project and lined up by sound. If it can't tell, drag their waveform until the two fit, or click Line up the clap. If they were on a call, their own video and voice take the call's place. Remove Guest takes it away, and Undo brings it back."),
            .init(name: "Layout row", text: "Open a podcast take. Click the Layout row of the timeline to pick another layout for that stretch. Drag the ends of a bar to change when it starts and stops. Each change can be undone."),
        ]),
        .init(title: "Cut", group: "Editing", note: "Open a take to edit it. Edits save themselves, and your recording is never changed.", entries: [
            .init(name: "Cut in and Cut out", keys: ["I", "O"],
                  text: "Cuts from one point to another. Drag the red edges to adjust a cut. To keep that part after all, click Don't cut in the Items panel."),
            .init(name: "Split", keys: ["S"], text: "Splits the take where you are, so you can select one side."),
            .init(name: "Delete or Don't cut", keys: ["Delete"], text: "Deletes the part you clicked. If you clicked a red cut, that part stays in the video after all."),
            .init(name: "Undo an edit", keys: ["Cmd Z"], text: "Takes back your last change, even one you recorded over, and even after you quit. Shift Cmd Z does it again. You get 10 steps, or more in Settings."),
            .init(name: "Play, Pause", keys: ["Space"], text: "Plays the take with the cuts taken out."),
            .init(name: "Show original", keys: ["C"], text: "Plays everything you recorded, cuts included."),
            .init(name: "Move around", keys: ["Left", "Right"], text: "One frame at a time. Add Shift for a second. Or drag the numbers above the timeline, or the white line."),
            .init(name: "Zoom", keys: ["Cmd +", "Cmd -", "Cmd 0"], text: "Zoom in for small cuts, or out to see more. You can also pinch, hold Cmd and scroll, or use the slider beside the timeline. Cmd 0 shows the whole take. Drag the handle above the timeline to change its height."),
            .init(name: "Overview", text: "The strip above the timeline is the whole take. The white frame is the part you see. Drag it to go anywhere."),
            .init(name: "Silence", keys: ["M"],
                  text: "Silences the voice and keeps the picture, for the part you clicked or from Cut in to here."),
            .init(name: "Remove noise", text: "The switch beside the timeline. Takes out rumble and room noise and evens out your voice. Sound, beside Color, needs it on. Turn it off to compare."),
            .init(name: "Picture and Voice", text: "The switches beside the timeline turn each one off, here and in the export. The slider is how loud your voice is."),
            .init(name: "Switch cameras", keys: ["1", "2"], text: "With a second camera added, an Angle lane shows which one plays. Click a part of the timeline and press 1 or 2 to choose its camera. With nothing selected, 1 or 2 switches from the playhead until the next switch. Your voice always stays the mic OpenCam recorded."),
            .init(name: "Back to recording", keys: ["R"], text: "Goes back to the camera. Press it again to start a new take."),
        ]),
        .init(title: "Versions", group: "Editing", note: "Keep the film as it is now, then try something else. You can go back and forth. Your recording is never copied or changed.", entries: [
            .init(name: "Save a version", keys: ["Cmd S"], text: "Click Save version at the top of an open take, and give it a name if you like. It keeps everything you did: cuts, cuts in the transcript, notes, layers, color, sound, the frame and added parts."),
            .init(name: "Go to another version", text: "Click 3 versions at the top, then the one you want. If you changed something since you last saved, that is saved first, as Autosave before switching. Each version has its own undo steps. The take keeps its name."),
            .init(name: "Rename or delete a version", text: "In the same menu, under Rename and Delete. A deleted version goes to the Trash. The film you have open and your other versions stay."),
            .init(name: "Where you see versions", text: "A take with versions says how many, like 3 versions, on its picture in All footage and in the Cutting room. The v2 in the other corner is something else: the newest video you exported."),
        ]),
        .init(title: "Add and move parts", group: "Editing", note: "Forgot something, or want to say it better? To move a part, split the take with S first.", entries: [
            .init(name: "Record over", keys: ["N"],
                  text: "Replaces the take from where you are, for as long as you record. It asks first. You stay in the editor, hear the last 2 seconds, and see the new part grow on the timeline. "
                      + "Press Cmd . when done, or Esc to cancel. The original is kept, so you can undo."),
            .init(name: "Insert", keys: ["A"], text: "Splits the take where you are and adds a new part there, right on the timeline. It asks first, and nothing is removed."),
            .init(name: "Continue recording", keys: ["E"], text: "Carries on from the end of this take, as one video, after a short countdown. Or click the + at the end of the timeline."),
            .init(name: "Move a part", text: "Hold Cmd or Shift and drag it on the timeline. The yellow line shows where it lands. A plain drag moves the playhead. Or right-click it and choose Move to Start or Move to End."),
            .init(name: "Duplicate a part", keys: ["Cmd D"], text: "Click a part and press Cmd D, or right-click it. The copy goes right after it."),
            .init(name: "Shorten a part", text: "Drag its left or right edge. Drag it back out to get the rest again."),
            .init(name: "Delete a part", keys: ["Delete"], text: "Click a part and press Delete. It's gone from the video. For a part you recorded over, click it: the Items panel can go back to the original, or delete the original and keep the new one."),
            .init(name: "Show or hide cuts", keys: ["H"], text: "Hides the red cuts, so the timeline shows only what's in the video. Press H again to show them."),
            .init(name: "Clean up unused parts", text: "Moves recordings you deleted or undid to the Trash, to free up space. The button shows up once undo can't bring them back."),
        ]),
        .init(title: "Transcript", group: "Editing", note: "Cut your video by deleting words. Open a take: the words are beside the picture, under Transcript. It's made on this Mac, in English, and needs macOS 15 and an Apple chip.", entries: [
            .init(name: "Make transcript", text: "Turns what you said into text. The first time, it downloads Bark, a free speech model that keeps your ums and repeats. It's 420 MB. Parts you add or record over are included."),
            .init(name: "Cut words", keys: ["Delete", "X"], text: "Drag over the words first. Cut words are crossed out."),
            .init(name: "Put words back", text: "Click a crossed-out word, or select several and press Delete."),
            .init(name: "Go to a word", text: "Click it. The word being said is green."),
            .init(name: "Search", text: "Type in the box and press Return for the next match. Esc goes back."),
            .init(name: "Transcript text size", text: "The two letter buttons beside Search make the words smaller or larger. Your size is kept."),
            .init(name: "Make it again", text: "Listens to this take again and replaces the transcript. Your cuts stay. Use it for takes you made a transcript of before version 1.18."),
            .init(name: "Words to get right", text: "In Settings, AI, Transcripts. For names the speech model mishears, like Claude written as cloth. Type the right word, and in Also heard as what it writes instead, with commas between. Everything in Also heard as is replaced wherever it is heard, so leave out words you really use. The ones that came with the app are only replaced when the take's script has the right word. It changes the words you see and export, never the times or your cuts, and takes you already made are fixed too."),
        ]),
        .init(title: "Items", group: "Editing", note: "Everything you did to a take is listed at the right: finds, cuts, masking, stars and more.", entries: [
            .init(name: "Pick a type", text: "Repeats, Pauses, Fillers and Slips list what was found to cut, with a number for how many are still left. Under each is Already cut. Masking and stars are next to them. Click one to see its list. My cuts, the ones you made, is a button by the picture, next to Show cuts."),
            .init(name: "Pick several", keys: ["Cmd click", "Shift click"], text: "Click one to go there. Hold Cmd or Shift and click more, then press Delete."),
            .init(name: "Cut it or not", text: "A part with a dashed edge was found and is not cut yet. Click Cut to take it out of the video, or Don't cut to keep it. It is not found again, also after Check again or Clean up. Show declined, in the gear, brings it back. Click a row to hear it play from a second before."),
            .init(name: "Cut long pauses", text: "Under Pauses. The gear sets how long a silence has to be. They are found by themselves in the video as it is now, so a silence where two parts meet counts too. With a transcript, a faint noise where nobody speaks, like a tick or a chair, counts as silence. Click Cut on one, or Cut all. The number counts only the ones left."),
            .init(name: "Shorten or remove", text: "Shorten leaves a little of each pause, so it sounds natural. Remove takes out almost all of it."),
            .init(name: "Cut repeats", text: "Under Repeats. Sentences you said more than once are found by themselves, also when you stopped halfway and started over. All the tries at one line are one row, like Said 3 times, kept the last. Click a try to hear it, and Keep this one if you like it better. Click Cut on the row, or Cut all, and the other tries are cut. The number counts rows left. With Claude, ChatGPT or Ollama picked, a model reads your words for them too, and it may say an earlier try was better, but it never decides. The gear sets how close together and how alike the rule has to be."),
            .init(name: "Keep this one", text: "In a row of tries at one line. Click a try to hear it, then Keep this one. That try stays and the others are cut. It works before you cut and after, in Already cut, and Undo brings the old choice back. If the AI thinks an earlier try was better, a short note says so, but the last whole try stays until you choose."),
            .init(name: "Cut all", text: "Cuts every find in this list that is not cut yet, as one undo step."),
            .init(name: "Already cut", text: "Under each list. Shows what is cut of that kind. Undo puts one back in the video, and Undo all puts every one back, as one step. A cut that was found goes back to the list of finds."),
            .init(name: "Undo a cut", text: "Takes a cut out of the video again. If it was found, it goes back to the list of finds. A cut you made yourself is just removed."),
            .init(name: "Check again", text: "The round arrow next to the gear. Looks again at the video as it is now, for this list only. Repeats and slips use the AI you picked, so the text of your transcript goes to it when that is Claude or ChatGPT. Pauses are counted again."),
            .init(name: "Where a part meets the recording", text: "After you insert, record over or keep recording, the few seconds on each side of where the new part meets the recording are checked, by the words alone. Words the new part says again are listed under Repeats, and the copy in the original recording is the one to cut, because the new part is the newest. A sentence left unfinished at the join is listed under Slips. Nothing is cut and nothing is sent anywhere. They are listed again when a part is added, changed or removed. Check again on Repeats or Slips looks again. Clean up cuts them too, and Don't cut keeps them out."),
            .init(name: "My cuts", text: "By the picture, next to Show cuts. It lists the cuts you made yourself, by hand or by deleting words in the transcript. Undo takes one out, and Undo all takes every one out. Click a cut on the timeline to see it in Items too."),
            .init(name: "Show declined", text: "In the gear of each list. Finds you said Don't cut to are not found again. This puts them back in the list."),
        ]),
        .init(title: "Layers", group: "Editing", note: "Everything that is laid over your take: zooms, captions, B-roll, pictures, graphics, transitions and sounds. Claude adds them, and you change each one by hand. Your recording stays as it is.", entries: [
            .init(name: "Layers", text: "Each layer is a chip in the words and a bar under the timeline, one row for each kind. Click one to select it everywhere and change it in the panel beside it. Rows you don't use don't show."),
            .init(name: "Move or trim a layer", text: "Under the timeline, drag its bar to move it, or drag an end to trim it. B-roll keeps showing the same moment when you trim its start. One Undo takes back the whole drag."),
            .init(name: "Place a layer on the picture", text: "Pause where it shows. Drag it to move it, or drag a corner to make it larger or smaller. With a zoom selected, drag the picture to choose what it's on. One that covers the whole picture is selected in the words or under the timeline."),
            .init(name: "Captions", text: "Captions come one word at a time, as you say them, and never as a sentence. Rows puts up to five words on top of each other, one in each row. In the Overlays tab, pick Show, Size, Style and Place, then click Add Captions: it puts them on everything you say. Numbers, words like never and money, and the main word of a phrase are larger by themselves. Change All gives every caption another look."),
            .init(name: "Where captions go", text: "Pick a Place in the Overlays tab. Smart finds your face in the video and puts the words just under your chin, or beside you if there is no room there. Bottom, Middle and Top are the same place for every caption. Left of me and Right of me are beside your head, as you see it in the picture. To choose a spot yourself, drag one caption on the picture, right-click it and click Put All Captions Here. One Undo takes it back."),
            .init(name: "Change a caption", text: "Select it, fix its words, and pick how it shows, its size and its style. Put stars around a word, like *this*, to make that the large one. The stars never show. Use for All gives the others the same look. If Claude made a clip for it, the app then writes the words itself. Ask Claude to make it again if you want that back."),
            .init(name: "Change a graphic", text: "You can move, resize, trim or delete it. What's inside was made by Claude: to change that, ask Claude, which makes this one clip again."),
            .init(name: "Footage beside the editor", text: "Click Footage at the top. All footage is your Library, and Assets is what you added to this project. The panel stays open in the next take too, until you click Footage again. Drag something from it onto the picture or the timeline. Rest the mouse on the ? at its top for the short version. The tags are one row: scroll it sideways for more."),
            .init(name: "Resize the editor's parts", text: "Drag the white handle between two parts to make one wider and the other narrower: the words and the other tabs on the left, the video, and the Footage panel. The one above the timeline changes its height. Double-click a handle for the usual size. Every take keeps the sizes you picked."),
            .init(name: "Drop between two parts", text: "Press S to split the take where you want a clip. Then drag the clip from Footage or Finder onto the split. A yellow line and Goes in between show that it will go in there, and everything after it plays later. The start and the end of the take work the same way. Anywhere else on the timeline, a dashed outline and Lies on top show that it will cover the take instead. What goes in between plays with its own sound. A picture stays for 10 seconds: drag its edge for up to a minute. A GIF plays through once. Undo takes it out."),
            .init(name: "Drop a picture or a video", text: "Drag a file from Finder onto the picture. A picture shows where you dropped it, from the playhead, for 10 seconds. A video shows for as long as it is, with its sound off. Then drag it to move it, or a corner to resize it. Drop it on the timeline to start it there, where the take is split to put it in between, or on the Footage panel to only keep it. Each file is copied once into the project's assets, and Undo takes it off the video. PNG, JPG, HEIC, GIF, MOV, MP4 and M4V. A GIF shows as a still picture."),
            .init(name: "Cover with B-roll", text: "Click Footage at the top. Your library opens beside the words. Drag a clip onto a sentence, or click Cover: it lies over the sentence at the playhead, or the words you selected. Your voice goes on underneath. Select B-roll and click Swap Clip to put another one in its place. Nothing is copied: the video points at the clip in your library."),
            .init(name: "Make a clip with AI", text: "In the Footage panel, click the sparkles beside the search, and say what it should show. You see what it's likely to cost before you click. Claude makes it in Jobs, with your KIE key, and lays it over the same words. It's marked Made by AI, and stays in your Library to use again. Make Another makes a new one in its place. It needs Let Claude work in the background."),
            .init(name: "Take back what Claude added", text: "In Items, or in the panel beside the words, layers are listed by who added them. Take back all removes everything that job added in one step. Your cuts and what you added stay, and Undo brings it all back."),
            .init(name: "A layer's file is missing", text: "It shows as Missing on the picture, with a warning under the timeline. Select it to read why, such as which drive to connect, then click Look again. Export stops until it's there or you delete it, and never puts a small copy in your video."),
        ]),
        .init(title: "Masking", group: "Editing", note: "Hide a face, a name or anything else in the picture. It's hidden in the videos you export. Your recording still shows it, so don't share that one.", entries: [
            .init(name: "Hide something, step by step", text: "1. Open the take and go to where the thing shows.\n2. Press B and drag over it. For an oval or your own shape, click Masking at the bottom.\n3. Drag the mask to move it. Drag its dots to change its shape.\n4. Drag the ends of its purple bar to set when it shows.\n5. If the thing moves, go to another moment and drag the mask to it.\nIt is hidden in the videos you export. Your recording is never changed."),
            .init(name: "Masking", keys: ["B"], text: "Press B and drag over what to hide. For an oval or your own shape, use the Masking button at the bottom."),
            .init(name: "Draw it", text: "Draw around the thing, or click its corners and double-click to finish."),
            .init(name: "Move and resize", text: "Drag the mask on the picture. Drag its dots to change its shape. The picture changes as you drag."),
            .init(name: "When it shows", text: "It starts where you are and lasts 5 seconds. Drag the ends of its purple bar to change that."),
            .init(name: "How it looks", text: "Click the mask, or choose Masking Settings under Masking. At the right you can set how strong it is, how soft its edge is, or squares instead."),
            .init(name: "It moves", text: "Turn it on, go to another moment, and drag the mask to where the thing is now. The mask glides between the two."),
            .init(name: "Duplicate a mask", text: "Right-click the mask, on the picture or on its purple bar, and choose Duplicate."),
            .init(name: "Change several masks", text: "Under Masking, hold Cmd and click the ones you want. How strong they are, the soft edge and squares change for all of them."),
            .init(name: "Remove masking", keys: ["Delete"], text: "Removes the mask you clicked. Or right-click it and choose Delete."),
        ]),
        .init(title: "Notes", group: "Editing", note: "Write on the picture for whoever edits the video later. A note is never in the exported picture, but every export comes with a list of them.", entries: [
            .init(name: "Add a note, step by step", text: "1. Open the take and go to where the note should show.\n2. Press W, or double-click the picture.\n3. Type what should go there, then press Enter.\n4. Drag it to move it. Drag a dot to make it smaller or larger, and scroll in it if the words don't fit.\n5. Under it, click a tag like Photo, and where it goes, like Full screen.\n6. Play or move to where it should stop, and click End here under it.\nA note is never in the exported picture."),
            .init(name: "Note", keys: ["W"], text: "Double-click the picture, press W, or click Note. Type what should go there, like \u{201C}photo of my dog\u{201D}, then press Enter. The box grows with your words, up to about half the picture, and then they scroll. Option or Shift Enter starts a new line. Esc drops it. It shows from where you are. Drag it to move it, also while you type: by its edge, or the small grip at its top. Drag its dots to make it any size, as small as you like, and scroll in it to read the rest. Double-click a note to change its words."),
            .init(name: "End a note", keys: ["Delete"], text: "A note lasts until the take ends, or until you end it. Play or move to where it should stop, click the note, and click End here in the strip under it. Or click the X on a note, or select it and press Delete. It stops at the playhead and stays on its bar under the timeline. Right after it starts, the X removes it instead. Right-click a note and choose End Here to stop it at the playhead without ever removing it."),
            .init(name: "Tag a note", text: "Tell whoever edits what to put there. Click a tag under the note while you type or after, or right-click it and pick one. Photo, Screenshot, Logo, Graphic, Headline, Text, B-roll, Sound, Zoom or Transition, or tags you made in Notes Settings. Hover a tag to see what it means. None is just a note: it still comes with the export, and whoever edits decides."),
            .init(name: "Transition", text: "Opens your film with an effect over the whole picture, whatever its shape. Write a note where it should start, pick the Transition tag, then a style: Bar door, Fade, Blur or Push in. End the note where the film should be fully open. Click Use now, or let Make Overlays do it with the rest. OpenCam draws it, so it is as long as your note, to the frame. After that it is a layer: drag its ends, change its style or delete it."),
            .init(name: "Where a note goes", text: "Tell whoever edits where the picture should be on the screen. Click Full screen, Beside me or On me in the strip under the note, or right-click it and open Where It Goes. You decide, which is the start, leaves it to them. It is separate from the tag, so a Photo can be full screen or small on you. Hover one to see what it means."),
            .init(name: "Link a note", text: "A link is the web address of the article or photo to show. Click Link in the strip under the note, or right-click it and choose Add Link. Paste the address and press Enter. Esc leaves it as it was. Empty takes it off. Right-click and Remove Link does too. A small link mark shows on a note that has one."),
            .init(name: "Shortest note", text: "In Notes Settings, 2 seconds to start. A note shorter than this shows for this long in exports, so there is time to read it, but never past the end of the video. Your note is not changed, and its bar on the Notes row shows a dashed end for how far it reaches. 0 turns it off."),
            .init(name: "Duplicate a note", text: "Right-click a note, on the picture or on its bar, and choose Duplicate. The copy starts at the playhead, a little to the side, with the same words, tag, size and length. Cmd Z takes it back."),
            .init(name: "Delete a note", text: "Right-click it, on the picture or on its bar, and choose Delete Note."),
            .init(name: "Clear screen", text: "Shows when two or more notes are on. It ends all of them at the playhead, in one step."),
            .init(name: "Notes for the whole video", text: "Right-click Note and choose Notes for the Whole Video. Write how the whole video should be edited, such as the style, captions and music. It is the first thing whoever edits next reads, and it is never in the picture. A video you have not written in shows your template. Click Template to read or change it, for all your new videos. The first change you make to a video becomes its own copy, and changing the template never changes a video that has its own. Start over from template goes back, and Cmd Z takes that back."),
            .init(name: "Notes settings", text: "Right-click Note and choose Notes Settings. Rename each tag and say what it means, add tags, delete them, change their order, or reset to the standard ones. Notes keep their tag when you rename it, and a deleted tag keeps its last name on the notes that have it. The shortest note is here, and so is your template for notes about the whole video."),
        ]),
        .init(title: "Color", group: "Editing", note: "Change how the picture looks. Only the picture changes, in the editor and in every export. Your recording never does, and Cmd Z takes any change back.", entries: [
            .init(name: "Color", text: "Opens Color at the right. Pick a palette and you are done. Everything else is under Advanced."),
            .init(name: "Palettes", text: "Each tile is your own picture with that palette on, and its five colors under it. Click one to use it. Click None to take it off."),
            .init(name: "Your palettes", text: "Palettes you saved, imported or made from a photo. They are kept on this Mac for every take."),
            .init(name: "Palette from a photo", text: "Drop a photo here, paste one with right-click and Paste a Photo, or click to choose one. Your picture gets that photo's colors, and they are kept as a palette. The photo stays on this Mac."),
            .init(name: "Strength", text: "How much of the palette shows. Double-click to put it back to full."),
            .init(name: "Fix light and color", text: "Looks at the picture on screen and sets exposure, contrast and color so it looks right. You can change it after."),
            .init(name: "Match camera 2", text: "With two cameras, gives camera 2 the look camera 1 has where the playhead is, so cutting between them doesn't jump."),
            .init(name: "Color for a camera", text: "With two cameras, each has its own color. It follows the camera at the playhead, and you can click the other one."),
            .init(name: "See it without color", keys: ["\\"], text: "Hold the backslash key to see the picture without color. Let go and it comes back. Nothing is changed or saved."),
            .init(name: "Advanced color", text: "Sliders for light and color, LUT files, and color for only a part of the take. Closed until you open it, and it stays as you leave it."),
            .init(name: "Color sliders", text: "Exposure, Contrast, Highlights, Shadows, Warmth, Tint and Saturation, from minus 100 to 100. Highlights below 0 dims a bright lamp or window. The picture changes as you drag, also while it plays. Double-click one to put it back to 0. One drag is one undo."),
            .init(name: "Whole take or this part", text: "Select a part on the timeline, then pick This part to give only it its own color. Pick Whole take to go back to the take's color."),
            .init(name: "Own color", text: "This part has a color of its own, in place of the take's. It follows the part if you move or copy it. Use the take's color takes it off."),
            .init(name: "Import LUT", text: "Brings in a .cube file, for example from a colorist. It is kept as one of your palettes and used right away."),
            .init(name: "Export LUT", text: "Saves the color as a .cube file, to use in another editor."),
            .init(name: "Save palette", text: "Gives the color you made a name, and puts it with your palettes for every take."),
            .init(name: "Reset color", text: "Takes the palette and the sliders off, for what the panel is for now."),
        ]),
        .init(title: "Sound", group: "Editing", note: "Change how your voice sounds. Only the sound changes, in the editor and in every export. Your recording never does, and Cmd Z takes any change back.", entries: [
            .init(name: "Sound", text: "Opens Sound at the right. Pick a sound and your voice changes, in the editor and in every export. Your recording never changes."),
            .init(name: "Sounds", text: "None, Bright and even, Lean and Warm come with the app, and each tile shows the shape of its sound. Click one to use it. Click None to take it off. Choosing a sound turns Remove noise on, and turning Remove noise off turns the sound off too."),
            .init(name: "Your presets", text: "Sounds you made, as presets. They are kept on this Mac for every take. Right-click one to rename it or delete it. Delete puts it in the Trash, takes that use it keep their sound, and an Undo link stays until you close the tab. Rename the preset the open take uses and the take follows."),
            .init(name: "From a recording", text: "Drop a recording of a voice you like here, or click to choose one. It needs 30 seconds of clear talking, from one voice. Only the first 20 minutes are read. Your voice gets that voice's sound, and it is kept as one of your presets. The recording is not kept."),
            .init(name: "Sound strength", text: "How much of the sound shows. Double-click to put it back to full."),
            .init(name: "Hear it without the sound", keys: ["\\"], text: "Hold the backslash key to hear your voice without the sound, while Sound is open. Let go and it comes back. Nothing is changed or saved."),
            .init(name: "Advanced sound", text: "Rumble, Body, Box, Clarity, Presence and Air, each from minus 6 to 6 dB. Evenness and Loudness. Save as preset, Reset, and Use for new takes. Closed until you open it, and it stays as you leave it."),
            .init(name: "Loudness", text: "How loud your voice ends up. Minus 14 is what most sites play at. The loudest moments always stay under minus 1 dB. Double-click to put it back."),
            .init(name: "Save as preset", text: "Gives the sound you made a name, and puts it with your presets for every take."),
            .init(name: "Use for new takes", text: "Every new recording and every import starts with this sound, as its own copy. Takes you already have are not changed, and a take with no voice gets none. Stop using for new takes ends it. Deleting that preset ends it too, and renaming it does not."),
            .init(name: "Reset sound", text: "Takes the changes you made off, back to the sound as you picked it."),
            .init(name: "Hear changes at once", text: "Move a slider, click a sound, Reset or undo while the take plays and you hear the change right away, even on the first pick from None. The next 10 seconds from the playhead are made exactly within a moment, and more as it plays. Updating, with a small spinner, shows while the whole voice is made, which takes over at the next pause or jump. Exports wait for it."),
        ]),
        .init(title: "Frame expansion", group: "Editing", note: "Widen your take with a bigger scene made by AI. Only the area around your frame is made new, and your recording is never changed.", entries: [
            .init(name: "Frame expansion", text: "Pick Frame: expanded in the Frame menu to open Expansion at the right. Pick a moment where you sit still with your arms in, and click Expand the Frame. One still frame of your camera, with your blurs on it, and the words for it go to KIE, and in about a minute your take is widened into a bigger scene. It costs about 25 cents, up to 50 if a picture has to be made again. Every expansion shows your standard room: the same desk, laptop, mug, poster, plant and bookcase, with your own walls carried on around you. Your mic carries on under your picture on its slim stand with one thin cable, and never gets an arm. Other version puts the second one KIE made on your take, for free. Try again makes it again the same way. Options has the words for it and Small, Medium or Large. Everything KIE is told is in Settings, AI, Frame expansion: change it to send your own words, and Reset to default brings the app's back. The same page picks the image model: GPT Image 2.6, which keeps your standard room best, or Nano Banana 3. On a take framed vertical, the video stays vertical: the scene is made above and below your camera, which is cut in at its sides (Small shows all of it, Medium the middle 4:3, Large the middle square). A horizontal expansion is made again for a vertical take, and the other way round. Your expansions are kept under Settings: click one to put it on your take. If it was made with the camera framed differently, it is made again for this take, with the same desk, for about 25 cents. The tooltip says which. The color is on the expansion too. Remove expansion, or another Frame, takes it off. Right-click one to rename it or move it to the Trash. If one is not good, click Give feedback, beside Remove expansion, and write what is off: it is kept in your training data on this Mac with its pictures for the next round of fixes, and nothing is sent. It needs a KIE key, in Settings, AI, Connections.", go: "AI settings"),
        ]),
        .init(title: "Cut with AI", group: "AI", note: "It reads your transcript and cuts what you don't need. Cmd Z brings it all back, and your recording is never changed. Make a transcript first.", entries: [
            .init(name: "Clean up", text: "At the top of Items. One click cuts what was found and what is missing: repeats, slips, fillers and long pauses, in that order. The gear next to it has a switch for each. Then look through Already cut and click Undo on anything you want back."),
            .init(name: "Tell it what to cut", text: "The gear next to Clean up. Write it in your own words, like \u{201C}cut everything about my dog\u{201D} or \u{201C}keep only the part about sleep\u{201D}, then click Cut this, or the big Clean up. It cuts only that, and the switches are not used. Leave it empty for a normal clean up."),
            .init(name: "Clean up kinds", text: "In the gear next to Clean up. Repeats, Slips, Fillers and Pauses each have a switch, and the arrow shows the settings that kind already has under its own gear. They are the same settings. All on is a normal clean up. A kind that is off is named under the Clean up button, like Pauses off. It never cuts over what you cut by hand or said Don't cut to, and one Cmd Z takes all of it back. AI settings at the bottom opens who reads your transcript."),
            .init(name: "Cut fillers", text: "Under Fillers. Ums, stammers, restarts and words like \"you know\" are found, but only where they mean nothing. It also listens for ums the transcript left out. Click Cut on one, or Cut all."),
            .init(name: "How tight", text: "The gear under Fillers. Light finds only what anyone would. Normal adds filler words. Tight adds small ones, like a So that opens a sentence. Click Check again after you change it."),
            .init(name: "Keep breaths", text: "On, the pause after a filler stays, which sounds natural. Off, it's cut too."),
        ]),
        .init(title: "Set up AI", group: "AI", note: "All of this is optional. Use the AI you already have, or a free one on your Mac.", entries: [
            .init(name: "AI settings", text: "Click Settings at the bottom left, then AI. The list on the left has Connections, About you, By itself, a page for each feature, and Learning. Every gear next to an AI feature opens its own page."),
            .init(name: "Show the run log", text: "In Settings, AI, Clean up, and under the result of a clean up. Shows a file on this Mac that lists what each run cut, which model read your words, and how long it took. It never leaves this Mac."),
            .init(name: "Connect an AI", text: "In Settings, AI, Connections, the only place to connect one. Claude and ChatGPT are best. They use the plan you already pay for, through Claude Code or Codex on your Mac, with no key, or Claude with your own API key, which Anthropic charges. They get the words of your transcript and script, but not your video or sound. Ollama is free and nothing leaves this Mac, but it misses more. The KIE key, for frame expansion, goes here too. Each one says whether it is connected. Default AI is what every feature uses unless its own page picks another. With nothing connected, Apple's AI is used for what it can do."),
            .init(name: "Pick the AI for a feature", text: "At the top of each feature's page in Settings, AI: Clean up, Fillers and repeats, and Scripts. Uses lists Default and each connected AI that can do the job, and Model picks which of its models this feature uses. If the one you picked isn't connected, the page says what is used instead. An Ollama you picked that isn't open is never swapped for one that sends your words. Under Clean up, the question mark opens Clean up's page."),
            .init(name: "Find repeats by themselves", text: "In Settings, AI, Clean up. On, repeats and slips are looked for as soon as a take has a transcript, and listed in Items. Nothing is cut. With Claude or ChatGPT, the text of your transcript and script is then sent by itself to the AI you picked, never your video or sound. It starts only after you pick that AI, as the default or on a page, or use Clean up with it once. Pauses and fillers are always found on this Mac."),
            .init(name: "Tell the AI about you", text: "In Settings, AI, About you. Write your habits, what to never cut and words the transcript gets wrong. It is sent with every AI action to the AI you picked, along with your transcript. Apple's AI doesn't use it."),
            .init(name: "Edit the AI's instructions", text: "On the page of the feature they belong to, in Settings, AI: Clean up and Cut what I ask on Clean up, Repeats and Fillers on Fillers and repeats. Click Edit to read and change them. Your change is used the next time it runs, and an edited mark shows. Reset to default puts the app's own back. Only the instructions change. How the AI answers stays fixed, so an edit can't break it. The Clean up log says which were used, not what they say."),
            .init(name: "AI that runs by itself", text: "In Settings, AI, By itself. A list of every AI step that runs without a click, each with its switch: writing down what is said in your footage, describing it, and finding repeats in your takes. Everything else starts only when you ask."),
            .init(name: "AI for your footage", text: "In Settings, AI, Footage. Whisper writes down what is said in every new clip, on this Mac. Then Claude writes its title, its description and its sections, from the words and four still pictures, never the video. Read and change what Claude is told, pick which Claude, or turn either step off. It is followed also while OpenCam is closed. A change is for new clips. Right-click a clip and choose Describe Again with Claude to use it on one you have. Reset to default brings back the first instructions. It needs Footage."),
            .init(name: "Learn from my edits", text: "In Settings, AI, Learning, on until you turn it off. Your decisions are kept on this Mac: what the AI cut that you kept or put back, what you cut yourself, which try you chose, and words you add to Words to get right. Once an action has 20 of them, a few are sent to the AI you picked, with the words they are about, along with your transcript. Only words, never video or sound. Off, nothing is saved or sent. Show opens the file, in your training data, and Clear moves it to the Trash after you confirm."),
            .init(name: "Learn from my scripts", text: "In Settings, AI, Learning, on until you turn it off. Your Good and Bad ratings, with why, and the scripts you trained on go to the writer with each new script. Off, neither is sent, and every run is still kept in your training data on this Mac."),
            .init(name: "Training data", text: "In Settings, AI, Learning, under Training data. One folder on this Mac holds everything the AI features learn from you, a folder for each: the scripts it wrote with how you rated them, what you decided about Clean up, and what you said is off with a room. A README in it says what every file is. Show in Finder opens it. Export... copies the whole folder to a place you pick, with the script runs as one .jsonl file. Clear... moves it all to the Trash after you confirm, and the app carries on with none of it. It is never sent anywhere by the app."),
            .init(name: "Pick who listens", text: "For transcripts. Bark is best for cutting ums. Apple's is built into macOS 26, and leaves most of them out. With both, nothing you say leaves this Mac."),
            .init(name: "Connect Claude", text: "In Settings, AI, Overlays, click Connect beside Claude Code or the Claude app. Then start a new Claude Code session, or quit the Claude app and open it again. Disconnect takes it out."),
            .init(name: "Ask Claude", text: "Make a transcript of your take first. Then ask Claude something like \u{201C}read my newest take in OpenCam and cut the fillers\u{201D}. The transcript goes to Claude. Your video and sound don't."),
            .init(name: "Check what Claude suggests", text: "It shows up by itself in Items, with a dashed edge and a reason. Nothing is cut until you click Cut. If OpenCam is closed, the suggestions wait until you open it."),
            .init(name: "Let agents edit directly", text: "In Settings, AI, Overlays. On, Claude can cut, and add layers such as captions and zooms, by itself when you ask. All of it is in Items, and Undo takes it back. Off, it can only suggest."),
            .init(name: "Let agents start recordings", text: "In Settings, AI, Overlays. It's off until you turn it on. On, you can ask Claude to record while OpenCam is open. The window comes to the front and counts 3, 2, 1, and Esc cancels. Claude can also pause and stop."),
            .init(name: "Ask Claude to import", text: "Ask Claude to import a video and say where the file is. It's copied into a project, and the original stays. Claude can also attach a camera file to a take. You check it before anything changes, unless agents may edit directly and every part matched."),
            .init(name: "Cuts by Claude", text: "What Claude cut by itself says Claude, and why. Click Don't cut to keep one, or Undo Claude's cuts to keep all of them."),
            .init(name: "Overlays", text: "The last stage of editing, once your cuts, color and sound are done: Claude makes what your notes ask for, such as captions, logos, graphics, b-roll and sound effects, and nothing else. Open the Overlays tab at the right of the editor (it shows once you write a note, or right-click Note), then Make Overlays. First you see what Claude will get: every note with its time, tag, link and place, and your notes for the whole video. A note it can't use is marked. Exact Message shows the words that are sent. Click Start, and Claude works in the background. Follow it in Jobs. Each overlay lands on the take as a layer you can move, change or take back, and the note it was made for goes away. A note Claude couldn't do stays, and the job says why. Claude can't finish before it has looked at your video with the overlays on it. The job's page then plays your take with them, with Open in Cutting room beside it. Undo, or Take back all, brings the notes back. It never makes a finished video. If Let Claude work in the background is off, Start turns it on. It needs Claude Code on this Mac."),
            .init(name: "Copy finished video for Claude", text: "Under Export. For when you want to work with Claude yourself, outside OpenCam. It saves your finished video in a new folder in the exports folder, with your notes, what is said and a picture at each note, and copies a message to paste into Claude. It isn't in Jobs. What Claude makes shows as Overlays in the take's Exports. It uses the folder it made before if you haven't changed the take."),
            .init(name: "Sounds from the internet", text: "Write a note where you want the sound, like: Shia LaBeouf saying \"just do it\". Or paste a link to a video or a sound. Then Make Overlays. OpenCam finds the real one, keeps only those words, and lays it on your take as a sound you can move, trim or make quieter. Sounds out of videos need yt-dlp: brew install yt-dlp."),
            .init(name: "Anything from the internet", text: "A job can open any public web page, and download pictures, videos and sounds for your video. Say what you want in a note, or paste a link. It can only download. It can't upload, post, send a form or sign in, so a page behind a login can't be had. OpenCam does the downloading, without your cookies, and the job's steps show where things came from. Check that you may use what it finds."),
            .init(name: "Overlay instructions", text: "In Settings, AI, Overlays. A file of how you want overlays made, for example short captions and nothing over your face. Claude reads it before every round. The app makes it once and never writes over it."),
            .init(name: "Overlay lessons", text: "In Settings, AI, Overlays. Every note you give Claude on an overlays result, one dated line each, newest first. Claude adds them and reads them first, so you never say the same thing twice. It is in your Training data."),
            .init(name: "Copy raw files for Claude", text: "For when you want Claude to edit from the original files. It copies a message that says where the take, the raw files, your cuts and the transcript are. If there's no up to date raw package, it makes one first."),
        ]),
        .init(title: "Ideas, skills and styles", group: "Content", note: "Your ideas, what Claude knows how to do, and looks you liked, read from folders you pick in Settings, Content. Each one shows up once its folder is picked.", entries: [
            .init(name: "The studio folder", text: "One folder for your ideas, skills, styles and the logs of every job. OpenCam makes it: you only pick the place, when you first open the app or in Settings, Content. If you pick a folder that has these stages already, it is used as it is, and only what is missing is added. Nothing in it is ever replaced."),
            .init(name: "How the studio is laid out", text: "It follows ICM, the Interpretable Context Methodology by Jake Van Clief and David McDermott: folders with numbers are the steps, and a short CONTEXT.md in each says what to read, what to do and what to leave there. So Claude, or any AI you open the folder with, knows where it is. In ICM each step hands on files. Here the whole idea moves to the next folder."),
            .init(name: "Logs of every job", text: "When a job ends, the studio's logs folder gets a page with what you asked, each step, the files and the cost. Passwords and keys that can be recognized are taken out. The page is written again if the job goes on.", go: "Jobs"),
            .init(name: "Home", text: "What needs you, what is being worked on, what was filmed in the last month and which ideas wait. Click anything to open it. A part with nothing in it isn't shown."),
            .init(name: "Ask a question on Home", text: "Type a question in the box, like What have I not used yet? or Find every clip where I talk about coffee. Claude looks in your takes, your footage and your ideas, and answers right there. It can only look. Click a clip it found to open it at that moment. Make it a job gives it more time. It needs Claude Code, and works with jobs off."),
            .init(name: "Attach a take, clip or file", text: "Click Attach under the box: your latest take, other recent takes, new clips, or a file. Or drag one onto the box. A job with a take goes in that take's project. It can edit that take, and what it makes goes in the take's exports."),
            .init(name: "Start a job from Home", text: "Type what Claude should make, and press Return. Pick a skill, or let Claude pick. Use it on a skill, Use this style, and Start an edit on an idea start one too. If jobs are off, it says so, with a button to Settings.", go: "Let Claude work in the background"),
            .init(name: "Ideas", text: "Every idea is a file of yours. Write the thought and the script right here, and it saves itself a moment after you stop. If something else changed the file meanwhile, you pick whose words stay. If its folder is on a disk that was unplugged, your words wait here until it's back."),
            .init(name: "Write down an idea", text: "Click New idea and give it a title. It becomes a Markdown file in your folder for new ideas."),
            .init(name: "Script from an idea", text: "Write a script opens Generate Script with the idea in it. The one you use goes into the idea."),
            .init(name: "Record an idea", text: "Record it puts the idea's script beside the camera. The take you record is linked to the idea."),
            .init(name: "Ideas folders", text: "One folder for each stage: new ideas, in progress and published. Moving an idea to another stage moves its file."),
            .init(name: "Skills folder", text: "The folder with your Claude skills, each a folder with a SKILL.md in it. Skills shows what each one does and the lessons in it. Edit opens its file."),
            .init(name: "Styles folder", text: "The folder with styles taken from videos you liked. Each one is a folder with a STYLE.md in it."),
            .init(name: "Ideas through Claude", text: "Claude can read your ideas and add one when it's connected. Changing or moving one needs Let agents edit directly. It can never delete one.", go: "Let agents edit directly"),
        ]),
        .init(title: "Jobs", group: "Editing", note: "Claude makes something from your takes in the background, and you can see everything it does.", entries: [
            .init(name: "Let Claude work in the background", text: "In Settings, AI, Overlays. It's off until you turn it on, and needs Claude Code on this Mac. A job can read the takes you give it, search your footage by title, tags and what was said, and save only in its own folder. It can't change a recording, post, or send for you. What it reads and finds goes to Anthropic."),
            .init(name: "Jobs", text: "On the left. Everything you asked Claude to make, from all projects. What needs you is on top. Clips a job found are on its page, and a click opens one. Search it, or pick a state, a skill or a take. A take's own jobs are in its menu."),
            .init(name: "Answer a question", text: "A job that says Needs you has a question. Answer right in its row: choose a file, pick an answer, or type one. Other jobs go on meanwhile."),
            .init(name: "A job's page", text: "Click a job. Play every version, read what Claude did step by step, and click a step to see what went in and what came out. On the right are the summary, every file and what it cost."),
            .init(name: "Change what a job made", text: "Say what to change at the bottom of its page, and Claude makes a new version. The old one stays. Overlays are changed on your take itself. If Claude can't start, it says why there. Your words are kept as a lesson for that skill, so you don't say them twice."),
            .init(name: "Stop a job", text: "Click the red button. Only that job stops, and what it made is kept. Continue goes on where it was. Quitting OpenCam stops jobs too."),
            .init(name: "What a job costs", text: "Claude's part is measured. With a plan you don't pay it. Paid tools are listed as the skill reported them, and a job asks you before they go over $5."),
        ]),
        .init(title: "Takes", group: "Saving", entries: [
            .init(name: "What a take is", text: "One recording, with its edits. The video file is never changed, so you can always go back."),
            .init(name: "Open a take", text: "Takes are in the Cutting room, on the left. Click one to play and edit it. Each one shows its length and size, and which version of the finished video it is at, like v2. The arrow keys move between them, and Return opens one. The arrow at the top left goes back."),
            .init(name: "Rename a take", text: "Click its name at the top, or double-click its name in the Cutting room. Return saves it."),
            .init(name: "Take menu", text: "Right-click a take, or click its three dots. Show it in Finder, see its exports, save the finished video to a folder, send it to Footage, move it to another project or put it in the Trash. With several takes selected, it does it to all of them."),
            .init(name: "Select several takes", keys: ["Cmd A"], text: "Cmd-click takes to select them, or Shift-click to select everything in between. Cmd A selects all of them, and Esc none. Then delete them together."),
            .init(name: "Trash a take", keys: ["Delete"], text: "Click the trash can on it, or select takes and press Delete. You're asked first. The take, its parts, exports and edits go to the Mac's Trash, and the space is free once you empty it. You can put it back. Copies on another drive stay. So do copies in Footage, unless you pick Delete Everywhere."),
            .init(name: "Delete everywhere", text: "If Footage has copies of what you delete, you can pick Only from OpenCam, or Delete Everywhere. Everywhere also moves Footage's copies to the Trash, on its drive or this Mac. You see what goes, and Put it back brings back both. Nothing on a camera's card is touched."),
            .init(name: "Exports", text: "In a take's menu, when it has some. Everything exported from the take, newest first: videos, raw packages, folders for Claude, and finished edits Claude made, like a reel. Click one to play it. Copy Caption, right under it, copies its caption for posting. Show in Finder opens the folder. They move and go to the Trash with the take."),
            .init(name: "Save To", text: "In a take's menu. Saves the finished video, with your cuts, into one of your go-to folders in one click. Other Folder... picks any folder, and it joins the list, last used first. The recording itself is always saved on its own. This makes the finished video."),
            .init(name: "Takes in Footage", text: "If you have Footage, it lists your takes where they are, so you can search them with your other clips. Nothing is copied. Footage writes down the words on this Mac, then sends them and four pictures to Claude for a summary. Turn List takes in Footage off in Settings to stop that. Copy every take to Footage, also there, keeps a second copy."),
        ]),
        .init(title: "Projects", group: "Saving", entries: [
            .init(name: "What a project is", text: "A folder for takes that belong together. In Finder its name ends in .ftc. It has your recordings in media and your exports in exports."),
            .init(name: "Projects", text: "Your projects are folders across the top of the Cutting room, with how many takes each has. Click one to see its takes, or All Takes for every take. New takes are saved in the project you picked, here or at the top of Record. Right-click a folder to rename it or delete it."),
            .init(name: "Project menu", text: "Click the three dots at the top of the Cutting room. Show it in Finder, save or move all its takes, or move the project to the Trash."),
            .init(name: "Move to a project", text: "Drag a take onto a project folder at the top of the Cutting room. To move several, select them with Cmd-click and drag one of them. Or right-click and choose Move to Project. Its parts, edits and exports go with it. Click Move back to undo it."),
            .init(name: "Unsorted", text: "Where takes go when no project is picked. In Finder, it's the folder called Inbox.ftc."),
            .init(name: "The exports folder", text: "Finished videos and raw packages go here, inside each project. A new export never replaces an older one."),
        ]),
        .init(title: "Library", group: "Saving", note: "Everything you filmed, in one place. Most of it comes from Footage, the free part of OpenCam that copies and describes what is on your camera's card. Settings, AI, Footage has a link to get it. Without Footage, the Library has your own takes and finished videos.", entries: [
            .init(name: "The Library", keys: ["Cmd L"], text: "Every clip you have, with its section, its length and how many videos it is in. Click one to play it. Click All footage on the left, or choose Library in the File menu."),
            .init(name: "Search your footage", text: "Type words from a title, a tag, or anything said in a clip. A clip where the words were said opens at that moment."),
            .init(name: "Filter your footage", text: "Click a section to see only those clips. Filter has more: where a clip is, its camera, status, idea and tag, and only clips with talking."),
            .init(name: "Play a clip", keys: ["Space"], text: "Click a clip to play it. Click a line of what was said to jump there, and right-click one to correct it. The left and right arrows go to the next clip. If its drive isn't plugged in, the small preview on this Mac plays."),
            .init(name: "Edit a clip", text: "On a clip's page, type in the Title and Description boxes. Return saves, and so does clicking somewhere else. Or right-click a clip and choose Edit Title and Description. Status, idea, sections and tags are there too. To change several clips, Cmd-click them and click Change."),
            .init(name: "Describe a clip again", text: "Right-click a clip and choose Describe Again with Claude, or click the round arrow beside Description. Claude writes the title, the description and the sections again, with your instructions from Settings, AI, Footage. What you typed yourself stays. It gets the clip's words and four still pictures, never the video."),
            .init(name: "Move or delete a clip", text: "Right-click a clip and choose Move to, or Delete. You're asked first. A moved clip is copied and checked before the old copy goes to the Trash. A deleted one goes to the Trash from everywhere. Their drives must be plugged in. Takes are deleted in your list of takes."),
            .init(name: "B-roll room", text: "Your clips in the B-roll section, and the ones Claude made for you with AI, marked Made by AI. Give a clip that section on its page."),
            .init(name: "Not used yet", text: "Shows only clips that are in none of your videos. When you lay a clip over a take, that take is added to its Used in, and taken off when the last one goes."),
            .init(name: "Finished videos", text: "Every video exported from your takes, newest first. Play it, copy its caption, or show it in Finder."),
            .init(name: "Photos", text: "Photos from your cameras, by day. Click one to see it large. Select some to save the originals to Downloads, or to delete them."),
            .init(name: "Drives and cards", text: "At the bottom left: your library drive, and if it is plugged in. Click it for every drive and card, and how much is free."),
            .init(name: "Archives", text: "An archive is never mixed in with your footage. It has its own line above the clips: click it to see what is in it, and All footage to go back. A drive that isn't plugged in says Not connected and can't be opened, and nothing on it shows, also not in search or in the counts. Plug it in and it can be opened. One that is in a video already says Not connected under In this video."),
            .init(name: "Plug in a camera's card", text: "OpenCam opens on the Library and says how many new clips there are and what is being copied. While you record, nothing changes: it waits until your take is done. This needs Footage, with its automatic import on."),
            .init(name: "Choose what to keep from a card", keys: ["K", "D"], text: "If Footage is set to ask, the card's takes show when you plug it in. Keep or delete each one, or press K or D. Nothing happens until you click the button at the bottom, and you're asked before anything is deleted."),
        ]),
        .init(title: "Import", group: "Saving", note: "Filmed something with another camera? Bring it in. It's copied, and the original stays where it is.", entries: [
            .init(name: "Import a video", text: "Plug in the camera's card, open the Cutting room, click Import, choose Import Video and pick the files. Or drag them into the window with no take open. Each one becomes a take you can edit like any other."),
            .init(name: "Line up a video you filmed separately", text: "Your mic was recorded here while another camera filmed you.\n1. Record here as usual. The mic is saved in the take.\n2. Right-click that take and choose Replace Picture with Camera File.\n3. Pick the video from the other camera. It is lined up by sound.\n4. Check that the two pictures match, then click Use This Picture.\nYour mic, cuts and notes stay. Undo brings the old picture back."),
            .init(name: "Import from Footage", text: "If you have Footage, click Import and choose Import from Footage. Pick clips and click Import. If a drive isn't plugged in, it says which one."),
            .init(name: "Camera records to its own card", text: "In the camera menu at the top, choose Camera records to its own card. Press record on your camera, then press R here. Film and mark mistakes as usual, then stop both. To see yourself here, click Picture and choose a reference picture."),
            .init(name: "Reference picture", text: "What the Mac's camera sees while your real camera films. It lets you see yourself, edit before the camera's file is attached, and have something if the camera fails. It's saved small, at 720p or less. Choose Off in the Picture panel to save only sound."),
            .init(name: "Attach the camera file", text: "Takes filmed that way say Waiting for camera file. Put the card in your Mac, or import the clip. When OpenCam offers to attach it, click Attach, check that the two pictures match, and click Use This Picture."),
            .init(name: "Replace the picture", text: "Recorded here while another camera filmed you too? Right-click the take, choose Replace Picture with Camera File and pick its video. It's lined up by sound, part by part if you paused. Your cuts stay, and Undo brings the old picture back."),
            .init(name: "Second camera while recording", text: "Click Picture and choose a Second camera, a different camera from the first. It films at the same time with no sound, and is added to the take as camera 2. A small live picture of it shows in the corner while you record, and is not recorded. If it fails, your take goes on and what it filmed is kept. It isn't used when your camera records to its own card. Press 1 or 2 in the editor to switch."),
            .init(name: "Second camera", text: "Filmed with two cameras? Right-click the take or the Picture row and choose Add Second Camera, then pick the other camera's video. It's lined up by sound and nothing changes yet. Remove Second Camera in the same menu takes it away, and Undo brings it back."),
            .init(name: "Flip the picture", text: "Is your picture the wrong way around? Right-click the take and choose Flip Picture. In the editor, it's in the Picture menu. Screen shares aren't flipped, and Undo takes it back. A raw package keeps the picture as it was recorded."),
            .init(name: "Fix a stretched picture", text: "Did another app switch your camera to a different shape in the middle of a take, so faces look too tall from one moment on? Move the playhead there, right-click the picture and choose Fix Stretched Picture. Pick the shape the camera had, Wide (16:9) or 4:3. It sticks to the moment the camera switched if that was close. It fixes that recording from there to its end, and the picture fills the frame. Remove the Fix and Undo take it back. The recording isn't changed."),
        ]),
        .init(title: "Export", group: "Saving", entries: [
            .init(name: "Export", text: "Final video saves your edit. Raw package saves the camera files as you recorded them, for editing software: not cropped to your frame, and with no color. To post a video, choose Video for posting. Both go in the project's exports folder, and their names end with the title you gave the take. For older takes, they're next to the recording."),
            .init(name: "Raw package", text: "One folder with every video and mic recording, the transcript, and your cuts in files that Final Cut Pro, DaVinci Resolve and Premiere Pro open. Those files fill your frame, vertical or horizontal, like the app does. The videos themselves are whole and have no color, so opened on their own they look different from your edit. Zooms and blurs aren't in it. If the take has a frame expansion, it is in a room folder."),
            .init(name: "Most of it left out", text: "If more than half of what you recorded wouldn't be in an export, you're asked first and shown what's missing."),
        ]),
        .init(title: "Settings", group: "More", note: "Click Settings at the bottom left, or press Cmd comma. For AI, see Set up AI. For note tags, the template and the shortest note, see the Notes tab or Notes settings under Notes.", entries: [
            .init(name: "Where takes go", text: "The folder your recordings are saved in. Takes you already have stay where they are."),
            .init(name: "After each take", text: "Copy every take to a second drive, run your own command, or do nothing."),
            .init(name: "Video codec", text: "How the video is saved. HEVC is right for nearly everyone: at 4K a minute is about 190 MB, and it looks the same for talking to camera. HEVC, most detail is about 450 MB a minute. ProRes is 2 GB a minute or more."),
            .init(name: "Ask before Record over and Insert", text: "On, they ask before they start. Off, they start right after the countdown. The Don't ask again box in the question does the same."),
            .init(name: "Undo steps", text: "How many changes you can take back in each take. They're kept after you quit."),
            .init(name: "Restart now", text: "Shows up when a newer OpenCam is ready on your Mac. Click it to switch. Or just quit, and you have it next time."),
            .init(name: "Scripts", text: "The folder new scripts go in, and whether recording pauses while you edit one."),
        ]),
        .init(title: "What's new", group: "More", note: "The last few versions. The full list is in the changelog on GitHub.", entries: [
            .init(name: "Version 1.98", text: "The Studio, a room for recording two people. Invite a guest with a link, and each of you is recorded on your own computer, apart. Or record your Zoom, Meet or FaceTime call with your guest's voice on its own track, or add the video they made. Both of you share the picture, and D marks a moment to come back to.", go: "Studio"),
            .init(name: "Version 1.97", text: "A What's new guide, in the Help menu: a page with a picture for each change, from project folders and the Footage panel to notes, Make Overlays and captions, and how to plan an edit with notes. It opens by itself once.", go: "What's new guide"),
            .init(name: "Version 1.96", text: "Captions stay off your face. Pick Smart, and they go just under your chin or beside you, wherever your head is. Or pick Bottom, Middle, Top, Left of me or Right of me. Drag one where you want it, right-click it, and Put All Captions Here moves the rest.", go: "Where captions go"),
            .init(name: "Version 1.95", text: "Jobs can use the whole internet. Claude can open any public page and download pictures, videos and sounds for your video. It can only download, never upload, post or sign in.", go: "Anything from the internet"),
            .init(name: "Version 1.94", text: "Make a note as small as you like and put it at the side. Words that don't fit scroll. And you can drag a note right after you place it, while you type.", go: "Note"),
            .init(name: "Version 1.92", text: "Ask for a sound in a note, like Shia LaBeouf saying just do it, and Claude puts the real one on your video. Jobs no longer stop when Claude's sign-in has to be renewed.", go: "Sounds from the internet"),
            .init(name: "Version 1.91", text: "Captions, one word at a time. Or up to five rows, one word each. Small, medium or large, in four styles with their own fonts, and the words that matter are larger. Add Captions, in the Overlays tab, puts them on your whole video.", go: "Captions"),
            .init(name: "Version 1.90", text: "Drop a clip where your take is split and it goes in between, and the rest plays later. Anywhere else it lies on top. While you drag, the timeline shows which one it will be.", go: "Drop between two parts"),
            .init(name: "Version 1.89", text: "Ask for a GIF in a note, and Claude puts the real one on your video, moving. Say what to change on a job takes your clicks again, and changes the overlays on your take. Jobs and Home show a frame with the overlays on it.", go: "Change what a job made"),
            .init(name: "Version 1.88", text: "Versions of a film. Click Save version, try something else, and go back whenever you want. Nothing is lost when you switch, and All footage says how many versions a take has.", go: "Save a version"),
            .init(name: "Version 1.87", text: "The handles between the parts of the editor are easy to see now: between the words and the video, beside the Footage panel, and above the timeline. They light up under the mouse. Drag one to resize, double-click it for the usual size.", go: "Resize the editor's parts"),
            .init(name: "Version 1.86", text: "Projects are folders at the top of the Cutting room. All Takes shows everything you filmed, and you drag takes onto a folder to move them.", go: "Projects"),
            .init(name: "Version 1.85", text: "Transitions: tag a note Transition, pick Bar door, Fade, Blur or Push in, and it opens the whole film. Claude shows the real post when you ask for a tweet, and has to look at your video with its overlays before it can say it is done.", go: "Transition"),
            .init(name: "Version 1.84", text: "Your archive has its own line above your footage, and opens with a click. If its drive isn't plugged in it says Not connected, and nothing on it shows.", go: "Archives"),
            .init(name: "Version 1.83", text: "More room for your clips in the Footage panel, with the tags in one row and the help behind a ?. Drag the handles between the words, the video and the footage to resize them.", go: "Resize the editor's parts"),
            .init(name: "Version 1.82", text: "When Claude has made an overlay, its note goes away, so you see the overlay. Before, the note stayed right on top of it.", go: "Overlays"),
            .init(name: "Version 1.80", text: "Make Overlays makes only what your notes ask for, right on your take. Before it starts, you see every note Claude will get.", go: "Overlays"),
            .init(name: "Version 1.79", text: "Footage beside the editor. Drop a picture or a video on the picture or the timeline, and it shows there. Everything you drop is kept in the project's assets, in the Footage panel. The side panel on the left folds to icons.", go: "Drop a picture or a video"),
            .init(name: "Version 1.78", text: "Make Overlays asks if Claude should work here, in the background, when that is off. When a job starts, a line at the top opens it in Jobs.", go: "Overlays"),
            .init(name: "Version 1.77", text: "Double-click the picture while you record to write a note right there. Recording goes on, and the note is in the take when you open it. Click End now when it should stop. In the editor, End here is on the note's card too.", go: "Add a note while recording"),
            .init(name: "Version 1.75", text: "The box on Home does more. Attach a take, a clip or a file, and Claude works on it. Ask a question and the answer is right there, with the clips it found as pictures.", go: "Ask a question on Home"),
            .init(name: "Version 1.74", text: "One studio folder: OpenCam makes the folders for your ideas, skills and styles, and you pick where. Each has a short guide for Claude, and every job leaves a page with its steps and cost in logs.", go: "The studio folder"),
            .init(name: "Version 1.73", text: "Footage, which copies your camera's card and fills the Library, now comes with OpenCam's code, free for everyone. If you don't have it, Settings, AI, Footage has a link to get it."),
            .init(name: "Version 1.72", text: "Free the Cam is now OpenCam, with a new icon. Your takes and settings are where they were. If Claude was connected, start a new Claude session."),
            .init(name: "Version 1.71", text: "Home, Ideas, Skills and Styles, on the left once you pick their folders in Settings, Content. Write an idea down, see what is being made, and ask Claude to start an edit."),
            .init(name: "Version 1.70", text: "B-roll while you edit: open your library beside the words, and drag a clip onto a sentence to cover it. Nothing fits? Have one made, with the cost shown first. Make Overlays can now work in the background, and lays each piece on your take."),
            .init(name: "Version 1.69", text: "Layers: what Claude puts over your take stays in pieces. Click a caption, zoom, picture, graphic or sound to move, trim, change or delete it, or take back everything Claude added."),
            .init(name: "Version 1.68", text: "You are in charge of the AI that describes your footage. Settings, AI, Footage has what Claude is told, for you to change, and which Claude does it: Sonnet, unless you pick another. Settings, AI, By itself lists every AI step that runs without a click, with its switch. On a clip's page, the title and the description are boxes to type in, and Claude can write them again."),
            .init(name: "Version 1.67", text: "Jobs: Claude can make things from your takes in the background. Follow every step, answer its questions, see what it cost and ask for changes. Turn on Let Claude work in the background in Settings, AI, Overlays."),
            .init(name: "Version 1.66", text: "The Library, on the left: everything you filmed, B-roll, finished videos and photos. Search for anything you said and it plays from there. Plugging in a camera's card opens it."),
            .init(name: "Version 1.65", text: "A new look. Record and the Cutting room are on the left, every take is a card in the Cutting room, and the words are beside the picture while you edit. Pick a wallpaper in Settings, Look."),
            .init(name: "Version 1.62", text: "Frame expansion works on vertical takes. Pick Frame: vertical, then Expand the Frame: the video stays vertical, with the scene made above and below your camera. It costs about 25 cents, like any expansion."),
            .init(name: "Version 1.60", text: "Whatever happens while you record, your take is saved up to that moment. If the app or your Mac stops, open OpenCam again and the take is in the list. If the camera freezes, your voice is still in the video."),
            .init(name: "Version 1.53", text: "Overlays: the last stage of editing has its own name and its own tab. Write notes, then Make Overlays with Claude. Claude reads your instructions and lessons first, and what it makes shows in the take's Exports."),
            .init(name: "Version 1.51", text: "The AI settings have a list on the left. Connections is the one place to connect Claude, ChatGPT, Ollama and KIE, and shows what is connected. Clean up, Fillers and repeats, and Scripts each pick their own AI and model, with their instructions on the same page. Learning has a switch for edits and one for scripts. Every gear opens its own page."),
            .init(name: "Version 1.50", text: "Training data. Everything the AI learns from you, the scripts and your ratings, your Clean up decisions and your room feedback, is now in one folder on this Mac, a folder for each feature. Settings, AI, Training data shows it, exports a copy, or clears it. What you had before is moved in by itself."),
            .init(name: "Version 1.48", text: "Save To keeps your go-to folders for finished videos. Exports is one menu: click to play, Copy Caption right under it."),
            .init(name: "Version 1.47", text: "Scrap keeps going back a sentence each time you press it. While a new take is paused, you can play it back, split it, bring a cut back and hide the cuts, then continue recording."),
            .init(name: "Version 1.46", text: "Exports, in a take's menu: everything exported from it, newest first, also a reel Claude made from it. Play it, copy its caption, or show it in Finder."),
            .init(name: "Version 1.45", text: "Generate Script writes three versions to pick from, a Story, a Cost and a Claim. Use This turns the one you pick into your script. Train on this, beside Good and Bad, keeps a script you edited so the next ones are written like it. Settings, AI, Scripts has Export Training Data... for all of it."),
            .init(name: "Version 1.44", text: "Frame expansion: widen your take with a bigger scene made by AI. Pick Frame: expanded and click Expand the Frame. Every expansion is kept as a setting for any take, and made again to fit a take framed differently. Your own picture is always the real one. Every expansion shows the same standard room, with the same desk, laptop and mug. It needs a KIE key, in Settings, AI, and an expansion costs about 25 cents, up to 50 if a picture has to be made again."),
            .init(name: "Version 1.43", text: "Generate Script can write for an audience. Add a file for each one to your content library, and pick it in the new Audience menu."),
            .init(name: "Version 1.42", text: "Generate Script writes a script for you from a link or your notes, in the type, style and length you pick. Rate it Good or Bad and the next one learns. It can copy the style of a reel you like."),
            .init(name: "Version 1.41", text: "Zoom, in Picture. Zoom in on the middle of any camera, up to 4x, and move left, right, up and down. The recording keeps the whole picture. With an iPhone you can also turn on Center Stage for a wider view, and Video Effects opens the Mac's panel for Studio Light and portrait."),
            .init(name: "Version 1.39", text: "Moody blue is a cool, quiet look now. The whole room goes cool, colors are soft and blacks stay deep, while skin stays warm."),
            .init(name: "Version 1.38", text: "Sound, beside Color, makes your voice sound the way you pick. Start from Bright and even, Lean or Warm, or make your own from a recording you like. One can be used for every new take."),
            .init(name: "Version 1.37", text: "Color looks professional. Each palette is a film-like look instead of a tint, skin stays natural, and bright parts roll off softly."),
            .init(name: "Version 1.36", text: "Every retake is one group, and you pick which try to keep. The gear beside Clean up picks what it runs. Added parts are checked for words said twice. In the AI settings, you can tell the AI about you, and it can learn from your edits."),
            .init(name: "Version 1.35", text: "A cleaner Items panel. Repeats, pauses and fillers are found by themselves, and the numbers show only what is left. Your own cuts are in My cuts, next to Show cuts. Show Tour, in the Help menu, shows you around."),
            .init(name: "Version 1.34", text: "Notes can say where they go, such as Full screen or Beside me, and can have a link. Claude also gets a picture for each note. Words to get right, in the AI settings, fixes names the transcript gets wrong."),
            .init(name: "Version 1.33", text: "Copy Finished Video for Claude, under Export, hands over the video with your cuts in it. Right-click Note to write notes for the whole video, and to change your tags and template. Exports end with the title you gave the video."),
            .init(name: "Version 1.32", text: "Finds much more of what you said twice, also in other words or in the middle of a sentence. You can pick the AI model, and a log shows which one read and what it cut."),
        ]),
    ]

    /// Where an entry or section name leads: the section to show, and the entry to mark.
    static func target(_ name: String) -> (section: String, entry: String?)? {
        if let section = section(of: name) { return (section, name) }
        if sections.contains(where: { $0.title == name }) { return (name, nil) }
        return nil
    }

    /// Entries that match every word, in the name, the text or the keys. In order.
    static func search(_ query: String) -> [(section: String, entry: HelpSection.Entry)] {
        let words = query.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return [] }
        return sections.flatMap { section in
            section.entries.compactMap { entry -> (String, HelpSection.Entry)? in
                let hay = ([entry.name, entry.text] + entry.keys).joined(separator: " ").lowercased()
                return words.allSatisfy { hay.contains($0) } ? (section.title, entry) : nil
            }
        }
    }

    // MARK: The tour. Its words are here so they are written once.

    /// One stop of a tour: which parts of the window it lights up, what it says, and where Learn more leads.
    struct TourStop {
        let id: String
        let tour: TourKind
        let areas: [TourArea]
        let title: String
        let text: String
        /// An entry or section in the How to card.
        let learn: String
        /// The tab to show at the right in the editor, if the stop is about one.
        var panel: String?
    }

    static let tourStops: [TourStop] = [
        .init(id: "pickers", tour: .recording, areas: [.pickers], title: "Camera, mic and picture",
              text: "Pick your camera and mic here. Picture sets the size and the type. The camera only turns on when you click the picture or press R.", learn: "Camera, mic and format"),
        .init(id: "picture", tour: .recording, areas: [.picture], title: "The picture",
              text: "This is what you record. Click it to turn the camera on and see yourself.", learn: "Camera on and off"),
        .init(id: "record", tour: .recording, areas: [.controls, .recordingBar], title: "Record, and fix as you go",
              text: "Press R to record and Space to pause. Messed up? Press X and say it again. The bar shows your take, and you can cut older parts on it.", learn: "Scrap"),
        .init(id: "script", tour: .recording, areas: [.script], title: "Script",
              text: "Write or open a script and read from it while you record. It can sit beside the picture or over it.", learn: "Script: side, box, off"),
        .init(id: "screen", tour: .recording, areas: [.screen], title: "Screen sharing",
              text: "Add a window or app to show while you talk. Keys 1, 2 and 3 switch how it shows, also while recording.", learn: "Share your screen, step by step"),
        .init(id: "takes", tour: .recording, areas: [.takes], title: "The Cutting room",
              text: "Every recording is in here. Click one to edit it. Import brings in a video you filmed somewhere else.", learn: "Open a take"),

        .init(id: "timeline", tour: .editor, areas: [.timeline], title: "The timeline",
              text: "Your take. Cuts are red. Click to move around, hold Cmd or Shift and drag to move a part, and drag an edge to shorten it.", learn: "Move around"),
        .init(id: "tools", tour: .editor, areas: [.editTools], title: "Cut, insert, record over",
              text: "Cut in and Cut out remove a part. Insert adds something you forgot. Record over replaces a part with a better try. Your recording is never changed.", learn: "Record over"),
        .init(id: "masking", tour: .editor, areas: [.masking], title: "Masking",
              text: "Hide a face, a name or anything else. Draw over it and it stays hidden in your exports.", learn: "Hide something, step by step"),
        .init(id: "notes", tour: .editor, areas: [.note], title: "Notes",
              text: "Write on the picture for whoever edits next. A note is never in the exported picture.", learn: "Add a note, step by step"),
        .init(id: "items", tour: .editor, areas: [.panel], title: "Items and Clean up",
              text: "Items lists everything cut. Each kind shows what is left to check, with Already cut below it. Clean up finds repeats, pauses and fillers for you, and its gear picks which. Your own cuts are under My cuts, by the picture.",
              learn: "Items", panel: "cuts"),
        .init(id: "transcript", tour: .editor, areas: [.panel], title: "Transcript",
              text: "Make a transcript, then cut your video by deleting words. It is made on this Mac.", learn: "Make transcript", panel: "transcript"),
        .init(id: "color", tour: .editor, areas: [.panel], title: "Color",
              text: "Pick a palette and you are done. Only the picture changes, in the editor and in every export.", learn: "Color", panel: "color"),
        .init(id: "sound", tour: .editor, areas: [.panel], title: "Sound",
              text: "Pick a sound and you are done. Make your own from a recording of a voice you like.", learn: "Sound", panel: "sound"),
        .init(id: "export", tour: .editor, areas: [.export], title: "Export",
              text: "Final video is ready to post. Raw package is the uncropped camera files, for editing software. You can also copy your video to Claude from here.", learn: "Export"),

        .init(id: "notes-add", tour: .notes, areas: [.note], title: "Add a note",
              text: "Click Note, press W or double-click the picture. Then type what should go there and press Enter.", learn: "Add a note, step by step"),
        .init(id: "notes-move", tour: .notes, areas: [.editorPicture], title: "Move and resize",
              text: "Drag a note on the picture to move it. Drag a corner to make it bigger or smaller.", learn: "Note"),
        .init(id: "notes-end", tour: .notes, areas: [.timeline], title: "End a note",
              text: "A note shows from where you put it. Click its X to stop it at the playhead. It stays on its bar under the timeline.", learn: "End a note"),
        .init(id: "notes-tags", tour: .notes, areas: [.editorPicture], title: "Tags, place and links",
              text: "Under a note, pick a tag like Photo or Logo, where it goes, like Full screen, and add a link to what to show.", learn: "Tag a note"),
        .init(id: "notes-whole", tour: .notes, areas: [.note], title: "The whole video, and settings",
              text: "Right-click Note for notes about the whole video, and for Notes Settings, where you rename tags.", learn: "Notes for the whole video"),
        .init(id: "notes-claude", tour: .notes, areas: [.export], title: "Overlays",
              text: "The Overlays tab, or Make Overlays under Export, shows what Claude will get from your notes. Click Start, and it adds what they ask for.", learn: "Overlays"),
    ]

    /// The group about AI. Its sections have a button to the AI settings.
    static let ai = "AI"

    /// In order.
    static let groups = sections.map(\.group).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }

    /// The tooltip for a control, by entry name.
    static func tip(_ name: String) -> String {
        let found = sections.flatMap(\.entries).first { $0.name == name }
        assert(found != nil, "No help for \(name)")
        let settings = ["Scrap", "Cut in", "Cut out", "Back line"].contains(name) ? " Right-click for settings." : ""
        return (found?.text ?? "") + settings
    }

    /// The title of the section an entry is in.
    static func section(of entry: String) -> String? { sections.first { $0.entries.contains { $0.name == entry } }?.title }

    static let voiceTip = "Listens to the mic on this Mac, finds your place in the script and scrolls to it. "
        + "It never records or cuts anything. When it's on, it listens all the time: before a take, recording, paused or muted."

    static var markdown: String {
        groups.map { group in
            (["### \(group)"] + sections.filter { $0.group == group }.map { section in
                var lines = section.title == group ? [] : ["#### \(section.title)", ""]
                if let note = section.note { lines += [note, ""] }
                lines += section.entries.map { entry in
                    let keys = entry.keys.isEmpty ? "" : " (" + entry.keys.map { "`\($0)`" }.joined(separator: ", ") + ")"
                    return "- **\(entry.name)**\(keys): \(entry.text)"
                }
                return lines.joined(separator: "\n")
            })
            .joined(separator: "\n\n")
        }
        .joined(separator: "\n\n")
    }
}
