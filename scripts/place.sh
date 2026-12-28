# To be read by scripts/bundle.sh: place_app <new app> <where it goes> <update folder>.
# With OpenCam closed the new version takes the old one's place at once. With OpenCam open it is put in the folder the open app
# looks in every 10 seconds (Sources/App/UI/Updater.swift), which then shows "Update ready, restart".

# Is the app in that place running?
is_open() { pgrep -f "$(dirname "$1")/(OpenCam|Free the Cam|Recorder).app/Contents/MacOS/Recorder" >/dev/null; }

version_of() { /usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$1/Contents/Info.plist" 2>/dev/null || echo 0; }

# Is the first version higher than the second?
is_newer() { [ "$1" != "$2" ] && [ "$(printf '%s\n%s\n' "$1" "$2" | sort -V | tail -1)" = "$1" ]; }

place_app() {
  local app="$1" dest="$2" update="$3" waiting="$3/OpenCam.app" new here part old
  new=$(version_of "$app")
  if is_open "$dest"; then
    here=$(version_of "$dest")
    if ! is_newer "$new" "$here"; then
      echo "OpenCam $here is open, and $new isn't newer, so it would never be offered. Raise the version in scripts/Info.plist, or quit OpenCam, then run this again." >&2
      return 1
    fi
    if [ -d "$waiting" ] && is_newer "$(version_of "$waiting")" "$new"; then
      echo "OpenCam $(version_of "$waiting") is waiting already, and is newer than $new. Nothing was changed." >&2
      return 1
    fi
    mkdir -p "$update"
    # Copied under another name first, so the open app never sees half of it.
    part=$(mktemp -d "$update/.new-XXXXXX")
    if ! ditto "$app" "$part/OpenCam.app"; then rm -rf "$part"; return 1; fi
    rm -rf "$waiting"
    mv "$part/OpenCam.app" "$waiting"
    rmdir "$part"
    if is_open "$dest"; then
      echo "OpenCam $here is open. $new waits in it: click \"Update ready, restart\", or just quit OpenCam."
      return 0
    fi
    # It quit just now. Either it took the new one with it, or it is put in below.
    if [ ! -d "$waiting" ] && [ "$(version_of "$dest")" = "$new" ]; then echo "Installed $dest"; return 0; fi
  fi
  mkdir -p "$(dirname "$dest")"
  # Clear voice came inside the app until 1.99.30. Its program goes to the add-on's folder before that app is replaced.
  if [ -e "$dest/Contents/MacOS/deep-filter" ]; then
    "$app/Contents/MacOS/Recorder" --carry-over "$dest" || echo "Clear voice could not be kept. OpenCam offers to add it again." >&2
  fi
  rm -rf "$dest"
  ditto "$app" "$dest"
  # The app was Free the Cam until 1.71. Its old copy goes to the Trash, so there is only one.
  old="$(dirname "$dest")/Free the Cam.app"
  if [ -d "$old" ]; then mv "$old" "$HOME/.Trash/Free the Cam $(date +%Y%m%d-%H%M%S).app"; fi
  # One that waited and isn't newer has had its turn.
  if [ -d "$waiting" ] && ! is_newer "$(version_of "$waiting")" "$new"; then rm -rf "$waiting"; fi
  echo "Installed $dest"
}
