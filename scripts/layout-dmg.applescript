on run argv
	set volumeName to item 1 of argv
	set windowX to (item 2 of argv) as integer
	set windowY to (item 3 of argv) as integer
	set windowWidth to (item 4 of argv) as integer
	set windowHeight to (item 5 of argv) as integer
	set iconSizeValue to (item 6 of argv) as integer
	set appX to (item 7 of argv) as integer
	set appY to (item 8 of argv) as integer
	set applicationsX to (item 9 of argv) as integer
	set applicationsY to (item 10 of argv) as integer

	-- POSIX file은 tell disk 블록 바깥에서 선언
	set bgFile to POSIX file ("/Volumes/" & volumeName & "/.background/background.png")

	tell application "Finder"
		tell disk volumeName
			open
			delay 3

			tell container window
				set current view to icon view
				set toolbar visible to false
				set statusbar visible to false
				set bounds to {windowX, windowY, windowX + windowWidth, windowY + windowHeight}
			end tell
			delay 1

			set viewOptions to icon view options of container window
			tell viewOptions
				set arrangement to not arranged
				set icon size to iconSizeValue
				set text size to 14
				set background picture to bgFile
			end tell
			delay 2

			-- 앱 아이콘 위치
			set appItem to first item whose name extension is "app"
			set position of appItem to {appX, appY}
			set position of item "Applications" to {applicationsX, applicationsY}
			update without registering applications
			delay 3

			-- 두 번째 적용
			set position of appItem to {appX, appY}
			set position of item "Applications" to {applicationsX, applicationsY}
			tell container window
				set bounds to {windowX, windowY, windowX + windowWidth, windowY + windowHeight}
			end tell
			update without registering applications
			delay 5
			close
		end tell
	end tell
end run
