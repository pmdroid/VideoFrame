Feature: Show personal videos on Apple TV

  Scenario: Send two clips and play continuously
    Given an empty TV library and a browser on the same subnet
    When I submit two supported clips with the displayed code
    And both show Added and I choose Watch
    Then the clips play inside the frame in order and wrap to the first
    And Select opens controls and Next advances one clip
    And Shuffle avoids immediate repeats

  Scenario: Protect the receiver
    Given uploads are open
    When I submit five incorrect codes
    Then even the correct code is rejected
    And reopening uploads gives a fresh code

  Scenario: Leave during a transfer
    Given one completed clip and another still uploading
    When I leave the app and immediately reopen it with cache intact
    Then only the completed clip plays
    And the old upload address no longer accepts files

  Scenario: Recover from missing cache
    Given tvOS removed all cached clips
    When I launch VideoFrame
    Then the TV shows the upload address and a new code

  Scenario: Change preferences in Apple TV Settings
    Given a cached clip and saved preferences from an older build
    When I open Video Frame in Apple TV Settings
    Then Mat Width, Mat Color and Shuffle have their saved values
    When I change the width to Narrow, the color to Sage and enable Shuffle
    Then returning to playback uses those choices
    And none of the three preferences appear in the player controls

  Scenario: Recognize the app on the Home Screen
    Given Video Frame is installed
    When I return to the Home Screen
    Then the icon shows a framed sunset with a play symbol

  Scenario: Fit the mat to the video
    Given the medium eggshell mat is selected
    When playback advances from a landscape video to a portrait video
    Then the picture fills all four edges of the mat without distortion
    And no black bars or decorative outer frame appear

  Scenario: Keep music playing
    Given another app is playing music
    When I loop a video with an audio track and skip to the next clip
    Then Video Frame produces no audio and the music continues uninterrupted
    And the controls offer no audio toggle

  Scenario: Upgrade in place
    Given cached videos and a saved Wide mat
    When I update the app without uninstalling
    Then the same videos play in the same order with the Wide mat
    And my original cached files are unchanged

  Scenario: Dissolve between silent clips
    Given two differently colored clips and a medium eggshell mat
    When playback advances naturally or I choose Next
    Then both pictures are visible during the transition without a black flash
    And the mat color, shadow and width stay fixed
    And the final clip dissolves back to the first

  Scenario: Repeat a short clip
    Given one clip shorter than a second
    When the clip loops
    Then the fade shortens to leave the clip visible between transitions

  Scenario: Play a Photos album
    Given an authorized Photos library with an album containing videos and stills
    When I choose that album in Video Frame
    Then only the videos loop with silent crossfades and the saved mat
    And the selected album is restored after relaunch
    And new videos join the loop when Photos syncs

  Scenario: Return to uploads
    Given an album is playing
    When I choose TV uploads
    Then my original uploaded videos play again
    And nothing is deleted from Photos

  Scenario: Photos unavailable
    Given I have uploaded videos
    When I decline Photos access or the selected album is unavailable
    Then I see how to recover and can play my uploads
    And no unrelated album is selected

  Scenario: Stream a shared folder
    Given a Mac advertises SMB and shares a folder with video files and subfolders
    When I open Browse Network Folder and choose the Mac
    And I connect and navigate into a folder
    Then I can select that folder and watch its videos without uploading them
    And playback stays silent and fills the mat
    And switching to TV Uploads restores the original clips

  Scenario: Browse a share by address
    Given I enter a server and share name
    When I connect to an empty folder
    Then I can navigate into a subfolder or go back
    And I cannot select the empty folder for playback

  Scenario: A network connection fails
    Given my TV uploads are playing
    When I try to connect to an unavailable Mac
    Then I see a connection error and can try again or cancel
    And my TV uploads remain untouched

  Scenario: Navigate glass controls over a playing video
    Given a clip is playing on tvOS 26 or later
    When I press Select
    Then playback and upload controls appear on a native glass panel
    And the focused action is distinct
    When I open either the Photos or network folder picker
    Then only the picker panel is visible over the video
    And Back returns to controls without changing the source
    And Watch leaves the video and mat unobstructed

  Scenario: Navigate on earlier versions
    Given the TV runs tvOS 17 or 18
    When I open controls or a picker
    Then the same actions are available on a system material background

  Scenario: Scan the TV to open uploads
    Given I open uploads on the TV
    When the receiver is ready
    Then scanning the QR code opens the displayed local URL without the PIN
    And uploading still requires the separate eight digit code
    When I close uploads or the receiver locks
    Then the QR code disappears
    And reopening uploads shows a QR code for the new session

  Scenario: Prepare a distribution archive
    Given a Release archive for Apple TV
    When I inspect the app bundle
    Then the privacy manifest declares app preferences and local storage checks
    And the app contains its settings, icons and upload page
    And no personal videos, screenshots or saved preferences are bundled
