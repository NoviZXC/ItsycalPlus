#!/bin/zsh
# Make the App Store screenshots (2560 x 1600) with the sample events.
# Needs a debug build of PetitCalStore and the Screen Recording permission.
#
# Usage: screenshots.sh "path/to/Debug-Store/Petit Cal.app"
set -euo pipefail
app="${1:?"Pass the debug build of the App Store version"}/Contents/MacOS/Petit Cal"
cd "${0:A:h}"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
swiftc -O -swift-version 5 -suppress-warnings screenshots.swift -o "$work/capture"

shot() { # name light|dark title subtitle right-margin text-offset screen [arguments]
    local name=$1 mode=$2 title=$3 subtitle=$4 margin=$5 offset=$6 screen=$7 theme=1
    shift 7
    [[ $mode == light ]] || theme=2
    "$app" -SampleData YES -SampleScreen $screen -ThemePreference $theme -ShowOnlyMonth NO \
        -SizePreference 2 -ShowEventDays 7 -MoCalendarNumRows 6 -UseColoredDots YES -kShowEventDots YES \
        -ShowWeeks NO -PinItsycal NO -HighlightedDOWs 0 -AppleShowScrollBars WhenScrolling \
        -AppleLanguages '(en)' -AppleLocale en_US "$@" > /dev/null 2>&1 &
    local pid=$!
    sleep 4
    "$work/capture" $pid "$work/$name.png" $mode "$title" "$subtitle" $margin $offset || { kill $pid; return 1 }
    kill $pid
    sips -s format jpeg -s formatOptions 92 "$work/$name.png" --out $name.jpg > /dev/null
}
shot 1 light "Your month, one click away" "Events and reminders in the menu bar, without opening Calendar." 110 0 panel
shot 2 light "Join meetings on time" "See what's next and join the video call with one click." 110 -190 panel-detail -SampleY 455
shot 3 light "Add events in seconds" "Type a title, pick a time and go back to what you were doing." 110 -60 panel-new
shot 4 light "Make it yours" "Icon, clock, sizes, week numbers and more." 60 0 menuBar
shot 5 dark "At home on your Mac" "A glass panel in light or dark, like the rest of macOS." 110 0 panel
