import 'package:fumble/core/config/app_config.dart';

/// User-facing copy for Fumble V1 (no localization).
abstract final class AppConstant {
  AppConstant._();

  static const String appName = 'Fumble';
  static const String brand = 'FUMBLE';

  static const String tabfumble = 'FUMBLE';
  static const String tabMyfumble = 'MY FUMBLE';
  static const String tabConnections = 'CONNECTIONS';

  static const String readyTo = 'Ready to';
  static const String fumbleQuestion = 'Fumble?';
  static const String tapTheQr = 'Tap the button when';
  static const String readyToScan = 'you\'re ready to connect';
  static const String fumbleCta = 'FUMBLE';

  /// Present identity (double-tap Fumble home QR).
  static const String yourFumble = 'YOUR FUMBLE';
  static const String presentYourIdentity = 'Present your identity';
  static const String showThisToPerson =
      "Show this to the person you're connecting with.";
  static const String readTheirFumble = 'Read their Fumble';

  static const String loginTitle = 'Welcome back';
  static const String loginSubtitle =
      'Sign in to access your Fumble profile and connections.';
  static const String signupTitle = 'Create your account';
  static const String signupSubtitle =
      'Join Fumble to exchange contact cards privately in person.';
  static const String emailLabel = 'Email';
  static const String passwordLabel = 'Password';
  static const String confirmPasswordLabel = 'Confirm password';
  static const String nameLabel = 'Name';
  static const String emailHint = 'name@example.com';
  static const String passwordHint = 'Enter your password';
  static const String passwordCreateHint =
      '8+ chars, upper, lower, number & symbol';
  static const String confirmPasswordHint = 'Re-enter your password';
  static const String passwordRuleMinLength = 'At least 8 characters';
  static const String passwordRuleLetterCase =
      'Uppercase and lowercase letters';
  static const String passwordRuleNumber = 'At least one number';
  static const String passwordRuleSymbol = 'At least one special character';
  static const String nameHint = 'Your full name';
  static const String bioHint = 'Filmmaker Creative Director. Love dogs!';
  static const String phoneHint = 'Phone number';
  static const String loginCta = 'Log in';
  static const String signupCta = 'Sign up';
  static const String forgotPassword = 'Forgot password?';
  static const String noAccount = 'Don\'t have an account?';
  static const String hasAccount = 'Already have an account?';
  static const String resetPasswordTitle = 'Reset password';
  static const String resetPasswordSubtitle =
      'Enter your email and we\'ll send you a secure link to reset your password.';
  static const String sendResetLink = 'Send reset link';
  static const String resetEmailSent = 'Check your email for a reset link.';

  static const String scanToFumble = 'SCAN TO FUMBLE';
  static const String yourIdentity = 'YOUR IDENTITY';
  static const String myFumbleTitle = 'My Fumble';
  static String signedInAs(String email) => 'Signed in as $email';
  static const String youAreLabel = 'YOU ARE';
  static const String genderMale = 'MALE';
  static const String genderFemale = 'FEMALE';
  static const String yourVoiceLabel = 'YOUR VOICE';
  static const String voiceTemplateTitle = 'Voice template';
  static const String voiceTemplateBody =
      'Read the prompt below out loud once. We save it as a voice file that powers every dialogue video you generate.';
  static String voiceTemplatePrompt(String firstName) =>
      '“Hey, this is $firstName. I’m recording this so Fumble knows my voice. Tonight I’ll be the one laughing too loud, so text me when you’re close and I’ll come find you.”';
  static const String recordMyVoice = 'Record my voice';
  static const String recordingVoice = 'Recording…';
  static const String stopRecordingVoice = 'Stop recording';
  static const String voiceUploading = 'Uploading your voice…';
  static const String voiceCloning = 'Creating your voice clone…';
  static const String voiceSaved = 'Voice template saved';
  static const String voiceAlreadySaved = 'Voice template ready';
  static const String playVoicePreview = 'Play preview';
  static const String stopVoicePreview = 'Stop preview';
  static const String reRecordVoice = 'Re-record';
  static const String saveVoice = 'Save voice';
  static const String voiceOptions = 'Audio options';
  static const String voiceDownloading = 'Downloading audio…';
  static const String voiceDownloadFailed = 'Couldn’t download this audio.';
  static const String voiceSaveFailed =
      'We couldn\'t save your voice right now. Please try again in a moment.';
  static const String voiceUploadFailed =
      'We couldn\'t upload your recording. Please check your connection and try again.';
  static const String voiceUploadDenied =
      'We couldn\'t upload your voice. Please sign in again and try once more.';
  static const String voiceUploadCanceled =
      'Voice upload was canceled. Tap Save voice to try again.';
  static const String voiceUploadNetwork =
      'We couldn\'t upload your recording due to a network issue. Please try again.';
  static const String voiceCloneUnavailable =
      'We couldn\'t save your voice right now. Please try again in a moment.';
  static const String voiceReviewHint =
      'Saving stores this recording as your voice file for every dialogue video.';
  static String voiceSecondsRecorded(int seconds) =>
      '${seconds}S RECORDED';
  static const String voiceTooShort =
      'Please keep reading for at least 10 seconds, then try again.';
  static const String voiceRecordFailed =
      'We couldn\'t capture that recording. Please try again.';
  static const String voiceCloneFailed =
      'We couldn\'t save your voice right now. Please try again in a moment.';
  static const String voiceCloneTimeout =
      'Saving your voice is taking longer than expected. Please try again.';
  static const String notEnoughAiCoins =
      'Not enough AI coins. Earn or buy more to continue.';
  static String voiceRecordingTimer(int seconds, int minSeconds) =>
      '${seconds}s · need ${minSeconds}s+';
  static const String voiceReadyHint =
      'Your voice is ready for dialogue videos. Play the AI preview or re-record anytime.';
  static const String voiceRecordHint =
      'Speak clearly for 10–45 seconds. Tap stop when you finish the prompt.';
  static const String aiImageComingSoon = 'AI image generation is coming soon.';
  static const String makeMyPictureAiTitle = 'MAKE MY PICTURE AI';
  static const String makeMyPictureAiHint =
      'What should change? e.g. 1920s movie star, or black and gold studio portrait';
  static const String makeItAi = 'MAKE IT AI';
  static const String makingItAi = 'MAKING IT AI...';
  static const String makeMyPictureNeedPhoto =
      'Add a profile photo before making it AI.';
  static const String makeMyPictureApplied = 'AI profile picture updated.';
  static const String memberSince = 'Member since';
  static const String editProfile = 'Edit profile';
  static const String editMyFumble = 'Edit My Fumble';
  static const String bioLabel = 'Bio';
  static const String aboutMeLabel = 'ABOUT ME';
  static const String locationLabel = 'Location';
  static const String phoneLabel = 'Phone';
  static const String phoneNumberLabel = 'Phone number';
  static const String whatsAppNumberLabel = 'WhatsApp number';
  static const String profilePhotoLabel = 'Profile photo';
  static const String chooseFile = 'Choose file';
  static const String noFileChosen = 'No file chosen';
  static const String saveProfile = 'Save profile';
  static const String optionalHint = 'Optional';
  static const String call = 'Call';
  static const String text = 'Text';
  static const String whatsApp = 'WhatsApp';
  static const String addBio = 'Add a short bio';
  static const String addAboutMe = 'Add a few words about yourself';
  static const String addLocation = 'Add your location';
  static const String addPhone = 'Add phone number';
  static const String sharefumble = 'Share Fumble';
  static const String changePhoto = 'Change photo';
  static const String takePhoto = 'Take photo';
  static const String cropPhotoTitle = 'Crop photo';
  static const String cropPhotoDone = 'Done';
  static const String cropPhotoCancel = 'Cancel';
  static const String chooseFromLibrary = 'Choose from library';
  static const String avatars = 'Avatars';
  static const String removePhoto = 'Remove photo';
  static const String photoUpdated = 'Photo updated';
  static const String photoUploadFailed =
      'Couldn\'t process that photo. Please try again.';
  static const String photoTooLarge =
      'Please choose an image smaller than 2 MB.';
  static const String save = 'Save';
  static const String cancel = 'Cancel';
  static const String logout = 'Log out';
  static const String deleteAccount = 'Delete account';
  static const String privacyPolicy = 'Privacy Policy';
  static const String termsOfService = 'Terms of Service';
  static const String termsAndConditions = 'Terms & Conditions';
  static const String legalGroup = 'LEGAL';
  static const String agreeLegalPrefix = 'I agree to the ';
  static const String agreeLegalAnd = ' and ';
  static const String agreeLegalRequired =
      'Please agree to the Privacy Policy and Terms & Conditions to continue.';
  static const String settings = 'Settings';
  static const String shareContactGroup = 'SHARE ON FUMBLE';
  static const String sharePhoneSetting = 'Phone number';
  static const String shareEmailSetting = 'Email';
  static const String shareWhatsAppSetting = 'WhatsApp number';
  static const String accountGroup = 'ACCOUNT';
  static const String completeProfile =
      'Complete your profile to get a Fumble code.';

  static String sharefumbleMessage(String code) =>
      'Fumble with me — code $code';

  static String memberSinceLabel(String date) => '$memberSince $date';

  static String firstNamefumble(String firstName) =>
      '${firstName.toUpperCase()} FUMBLE';

  static String youFumbled(String name) => 'You Fumbled $name';

  static String fumbledYou(String name) => '$name Fumbled you';

  static String youFumbledJustNow(String name) =>
      'You Fumbled $name just now. Want to remember the moment?';

  /// Connection detail remember prompt when the shared note is empty.
  static String rememberMomentEmptyYouInitiated(String name) =>
      'You fumbled $name. Want to remember the moment?';

  static String rememberMomentEmptyTheyInitiated(String name) =>
      '$name fumbled you. Want to remember the moment?';

  /// Connection detail remember prompt when a shared note exists.
  static String sharedMemoryYouInitiated(String name) =>
      'You fumbled $name. Your shared memory.';

  static String sharedMemoryTheyInitiated(String name) =>
      '$name fumbled you. Your shared memory.';

  static const String theMomentLabel = 'THE MOMENT';
  static const String openInMaps = 'Open in Maps';

  /// Placeholder on preview / detail when meeting place is empty.
  static const String enterFumbleLocation = 'Enter Fumble location';
  static const String saveAddress = 'SAVE ADDRESS';
  static const String addressSaved = 'Address saved.';

  /// Shown on connection list cards when no place is saved.
  static const String fumbleLocationNotSet = 'Fumble location not set';
  static const String recordMemory = 'Record Memory';
  static const String listeningMemory = 'Listening…';

  /// Example memory — covers place, inside/outside, first-time, occasion, action.
  /// Keep under [fumbledMemoryMaxWords].
  static const String typeMemoryHint =
      'e.g. First time we met — inside the Skyline Ballroom Hotel by the Christmas tree at the Tech & Cheers party. Shook hands, talked product roadmaps, never made it to the food table.';
  static const String savedPermanentlyWithFumble =
      'Saved permanently with this Fumble.';
  static const String memorySavedSuccess = 'Memory saved.';
  static const String memoryNotSaved =
      'Memory not saved. Add the missing details and try again.';
  static const String recordMemoryTab = 'RECORD MEMORY';
  static const String aiGenerationTab = 'AI IMAGE MEMORY';
  static const String aiVideoMemoryTab = 'AI VIDEO MEMORY';
  static const String sayItLikeThis = 'SAY IT LIKE THIS';
  static const String typeItOrSayItInOneGo = 'TYPE IT OR SAY IT IN ONE GO';
  static const String fumbledMemoryHint =
      'Write it the way you remember it. The check reads the meaning, so you do not need special words.';
  static const String memoryChecklistPlace = 'NAME OF THE PLACE';
  static const String memoryChecklistInsideOutside = 'INSIDE OR OUTSIDE';
  static const String memoryChecklistFirstTime = 'FIRST TIME OR MET BEFORE';
  static const String memoryChecklistOccasion = 'THE OCCASION (OPTIONAL)';
  static const int fumbledMemoryMaxWords = 45;
  static String fumbledMemoryWordCount(int count) =>
      '$count/$fumbledMemoryMaxWords words';
  static const String saveTheMemory = 'SAVE THE MEMORY';
  /// Shown on the Record Memory CTA while the server checks the memory.
  static const String checkingTheMemory = 'CHECKING THE MEMORY…';
  /// Shown on the Record Memory CTA while speech-to-text is active (Base44).
  static const String readingItMemory = 'READING IT…';
  static const String yourMemory = 'YOUR MEMORY';

  /// Base44 post-save checklist line under SAVE THE MEMORY.
  static String memorySavedCoverageStatus({
    required bool place,
    required bool insideOutside,
    required bool firstTime,
    bool occasion = false,
  }) {
    final parts = <String>[
      if (place) 'the place',
      if (insideOutside) 'inside/outside',
      if (firstTime) 'first time',
      if (occasion) 'the occasion',
    ];
    if (parts.isEmpty) return 'Saved.';
    if (parts.length == 1) return 'Saved. ${parts.first} is covered.';
    if (parts.length == 2) {
      return 'Saved. ${parts[0]} and ${parts[1]} are covered.';
    }
    final last = parts.removeLast();
    return 'Saved. ${parts.join(', ')} and $last are covered.';
  }
  static const String whosInTheMemory = "WHO'S IN THE MEMORY";
  static const String includeYourself = 'INCLUDE YOURSELF';
  static const String locationOnly = 'LOCATION ONLY';
  static const String generateLocationMemory = 'GENERATE LOCATION MEMORY';
  static const String addWhereYouMetFirst = 'Add where you met first.';
  static const String aiMemoryLabel = 'AI MEMORY';
  static const String paintedFromYourMemory = 'PAINTED FROM YOUR MEMORY';
  static const String filmedFromYourMemory = 'FILMED FROM YOUR MEMORY';
  static const String addToIt = 'ADD TO IT';
  static const String addToItHint =
      'Anything your memory left out? e.g. gold streetlights, rooftop bar at dusk…';
  static const String pictureKeepsMoment =
      'Your picture keeps this moment: where you met, when, and what you remember.';
  static const String videoPlaysMoment =
      'The video plays this moment back: where you met, when, and what you remember.';
  static const String generate = 'Generate';
  static const String regenerate = 'Regenerate';
  static const String generating = 'Generating…';
  static const String aiGenerationLeaveTitle = 'Leave while generating?';
  static const String aiGenerationLeaveBody =
      'Your AI creation will keep running in the background. You can come back to this profile to see it when it’s ready.';
  static const String aiGenerationLeaveCta = 'Leave';
  static const String lockImage = 'Lock Image';
  static const String imageLocked = 'Image locked';
  static const String regenerateVideo = 'Regenerate video';
  static const String generateVideo = 'GENERATE VIDEO';
  static const String generateAnotherVideo = 'GENERATE ANOTHER VIDEO';
  static const String generatingEllipsis = 'GENERATING...';
  static const String wait2VideoTakesAboutAMinute =
      'The video takes about a minute.';
  static const String saveThisVideo = 'SAVE THIS VIDEO';
  static const String wait2PresetNeedProfilePhoto =
      'Add a profile photo before generating a Wait 2 preset video.';
  static const String wait2PresetNeedSourceVideo =
      'This preset has no source video to edit.';
  static const String wait2PresetNeedSourceImage =
      'This preset has no source image to personalize.';
  static const String editLabel = 'EDIT';
  static const String aiImagePlaceholder = 'Fumble AI image';
  static const String aiMomentToRemember = 'A MOMENT TO REMEMBER';
  static const String aiComingSoon = 'AI generation is coming soon.';
  static const String aiImageGenerateNeedMemory =
      'Record a memory before generating an AI image.';
  static const String aiPromptNeedMeaningful =
      'Enter a clear description with real words before generating. Random letters or numbers will not work.';
  static const String halfFumbleAiNeedProfilePhoto =
      'Add your profile photo before generating a Half Fumble AI image.';
  static const String aiImageLockedToast =
      'AI Image Memory locked for this Fumble.';
  static const String halfFumbleAiImageLockedToast =
      'AI Image Memory saved for this Half Fumble.';
  static const String aiImageProviderNoCredit =
      'AI image generation is temporarily unavailable. Please try again later.';
  static const String aiImageUnavailable =
      'We couldn\'t create this image right now. Please try again in a moment.';
  static const String aiImageFailedGeneric =
      'Something went wrong while creating your image. Please try again later.';
  static const String aiVideoGenerateNeedMemory =
      'Record a memory before generating an AI video.';
  static const String aiVideoNeedLockedImage =
      'Generate and lock an AI Image Memory before creating a video.';
  static const String aiVideoLockedToast =
      'AI Video Memory saved for this Fumble.';
  static const String aiVideoProviderNoCredit =
      'AI video generation is temporarily unavailable. Please try again later.';
  static const String aiVideoUnavailable =
      'We couldn\'t create this video right now. Please try again in a moment.';
  static const String aiVideoFailedGeneric =
      'Something went wrong while creating your video. Please try again later.';

  /// Rotating status lines shown while AI Image Memory is generating.
  static const List<String> aiImageGeneratingMessages = [
    'Painting your memory into a scene…',
    'Matching faces from both headshots…',
    'Recreating where you met…',
    'Setting the light and mood…',
    'Keeping both of you recognizable…',
    'Framing the moment like a photograph…',
    'Stitching memory and place together…',
    'Bringing your encounter back to life…',
    'Almost there — refining the details…',
    'One last pass for a natural look…',
  ];

  /// Rotating status lines shown while AI Video Memory is generating.
  static const List<String> aiVideoGeneratingMessages = [
    'Filming your memory into motion…',
    'Animating the locked scene…',
    'Keeping both faces recognizable…',
    'Building natural gestures and cuts…',
    'Adding ambient sound and music…',
    'Extending the encounter, not inventing a new one…',
    'Matching the locked image atmosphere…',
    'Letting the conversation unfold…',
    'Almost there — rendering the final cut…',
    'One last pass for a natural look…',
  ];

  static const List<String> memoryPrompts = [
    'Where did you meet?',
    'What were you doing?',
    'What happened, and what made the encounter memorable?',
  ];

  static const String speechUnavailable =
      'Speech recognition isn\'t available on this device.';
  static const String micPermissionTitle = 'Microphone access needed';
  static const String micPermissionSettings =
      'Fumble uses your microphone to record a short voice memory when you meet someone. Open Settings and allow Microphone for Fumble.';
  static const String speechPermissionTitle = 'Speech recognition needed';
  static const String speechPermissionSettings =
      'Fumble turns your voice memory into text so you can keep the moment. Open Settings and allow Speech Recognition for Fumble.';

  static const String connectionsTitle = 'CONNECTIONS';
  static const String connectionsTabFumbled = 'FUMBLED';
  static const String connectionsTabHalfFumble = 'HALF FUMBLE';
  static const String connectionsTabWait2Fumble = 'WAIT 2 FUMBLE';
  static const String connectionsTabFumblePlayground = 'FUMBLE PLAYGROUND';
  static const String connectionsTabAll = 'ALL';
  static const String wait2FumbleComingSoon = 'Wait 2 Fumble is coming soon.';
  static const String wait2MakeYourOwn = 'MAKE YOUR OWN';
  static const String wait2PresetVideos = 'PRESET VIDEOS';
  static const String wait2PresetsLoading = 'Loading preset adventures…';
  static const String wait2PresetsEmpty =
      'No Wait 2 presets are available right now.';
  static const String wait2PresetsLoadFailed =
      'Couldn\'t load Wait 2 presets. Pull to refresh or try again.';
  static const String playgroundPresetsLoading = 'Loading adventures…';
  static const String playgroundPresetsEmpty =
      'No Playground adventures are available right now.';
  static const String playgroundPresetsLoadFailed =
      'Couldn\'t load Playground adventures. Pull to refresh or try again.';
  static const String presetsLoadMoreFailed =
      'Couldn\'t load more presets. Tap to retry.';
  static const String endOfPresets = 'You\'re all caught up.';
  static const String loadMorePresets = 'LOAD MORE';
  static const String presetsOffline =
      'You\'re offline. Reconnect and we\'ll load the adventures.';
  static const String presetsRefreshFailed =
      'Couldn\'t refresh right now. Showing what we already have.';
  static const String whileYouWait2Fumble = 'WHILE YOU WAIT 2 FUMBLE';
  static const String wait2CaptureHint =
      'Capture a 5 to 8 second vertical video of a moment — travels, a night out, whatever you want to remember until it becomes a Fumble.';
  /// Wait 2 media frame — matches Base44 `aspect-[9/16]`.
  static const double wait2AspectRatio = 9 / 16;
  /// Full Fumble AI Video Memory — Base44 portrait `aspect-[9/16]`.
  static const double fullFumbleVideoAspectRatio = 9 / 16;
  /// Base44 preview: `max-h-[26rem]` (26 × 16 = 416).
  static const double wait2PreviewMaxHeight = 416;
  /// Full Fumble video panel max height (same Base44 cap as Wait 2).
  static const double fullFumbleVideoPreviewMaxHeight = 416;
  static const String wait2TypeItOrSayIt = 'TYPE IT OR SAY IT IN ONE GO';
  static const String wait2ThreeThingsHint =
      'Three things are needed: where you are, who should be in the video, and what you are doing.';
  static const String wait2WhereTheyAre = 'WHERE THEY ARE';
  static const String wait2WhosIncluded = "WHO'S INCLUDED";
  static const String wait2WhatYouAreDoing = 'WHAT YOU ARE DOING';
  static const String wait2PromptHint =
      "e.g. I'm in Italy on my trip, just me on screen, sightseeing and exploring the old streets.";
  static const String wait2WordCountLabel = 'words';
  static const int wait2MaxWords = 45;
  static const String wait2ReferenceGallery = 'REFERENCE GALLERY';
  static const String wait2AddReferenceImages = 'Add reference images';
  static const String wait2RecordVideoMemory = 'Record your video memory';
  static const String wait2WhoOrWhat = 'Who or what?';
  static const String wait2Where = 'Where?';
  static const String wait2WhatHappened =
      'What happened or what would you like to create?';
  static const String wait2FromGallery = 'FROM GALLERY';
  static const String wait2GenerateWithAi = 'GENERATE WITH AI';
  static const String wait2GenerateImage = 'Generate image';
  static const String generateImageMemory = 'GENERATE IMAGE MEMORY';
  static const String generateVideoMemory = 'Generate Video Memory';
  static const String wait2NeedPrompt =
      'Write a short story before generating.';
  static const String wait2MissingWhereHint =
      'Describe where the scene takes place.';
  static const String wait2MissingWhoHint =
      "Tell us who's included in the scene.";
  static const String wait2MissingWhatHint =
      'Describe what is happening in the scene.';
  static const String wait2PromptTooLong =
      'Keep your story to 45 words or fewer.';
  static const String wait2CheckingStory = 'CHECKING THE STORY…';
  static const String wait2NeedCompleteStory =
      "Your story needs where you are, who's included, and what you're doing.";
  static const String wait2NeedGalleryPhotos =
      'Add at least one photo from your gallery.';
  static const String wait2NeedReferenceOrProfile =
      'Add a reference image, or add a profile photo first.';
  static const String wait2TooManyImages = 'You can add up to 6 images.';
  static const String wait2MediaTooLarge =
      'Each photo must be under 8 MB.';
  static const String wait2ImageFailed =
      'We couldn\'t create this image right now. Please try again in a moment.';
  static const String wait2VideoFailed =
      'We couldn\'t create this video right now. Please try again in a moment.';
  static const String wait2VideoTimeout =
      'Creating your video is taking longer than expected. Please try again.';
  static const String wait2GeneratingImage = 'Creating your image…';
  static const String wait2GeneratingVideo = 'Creating your video memory…';
  static const String wait2Uploading = 'Uploading your media…';
  static const String wait2ImageReady = 'Your Wait 2 image is ready.';
  static const String wait2VideoReady = 'Your Wait 2 video is ready.';
  static const String wait2NoCreationsYet =
      'Your creations will show up here.';
  static const String wait2AddPhotosHint =
      'Tap + to add photos for references or your gallery story.';
  static const String pleaseSignInAgain = 'Please sign in again.';
  static const String wait2SampleTitle = 'Italy Trip';
  static const String wait2SampleLocation = 'Milan, italy';
  static const String wait2SampleCaption = '“Im in Italy enjoying my trip.”';
  static const String wait2SampleDate = '8 July 2026';
  static const String wait2SampleTime = '4:47';
  static const String wait2PresetComingSoon = 'Preset videos are coming soon.';
  static const String wait2PresetVideosTitle = 'PRESET VIDEOS';
  static const String wait2PresetVideosHint =
      "We already know you. Pick a scene and we'll make the video for you — no camera, no upload.";
  static const String wait2PresetDetailHint =
      'We already know you. No camera, no upload.';
  static const String wait2VideoOptions = 'Video options';
  static const String wait2Download = 'Download';
  static const String wait2PlaybackSpeed = 'Playback speed';
  static const String wait2PictureInPicture = 'Picture-in-Picture';
  static const String wait2ComingSoon = 'Coming soon.';
  static const String wait2Downloading = 'Downloading video…';
  static const String wait2DownloadPreparing = 'Starting…';
  static String wait2DownloadPercent(int percent) => '$percent%';
  static String wait2DownloadBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(0)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  static const String wait2DownloadShareText = 'Saved from Fumble';
  static const String wait2DownloadFailed = 'Couldn’t download this video.';
  static const String wait2SpeedNormal = 'Normal';
  static String wait2SpeedSet(String speed) => 'Playback speed set to $speed';
  static const String wait2PipStarted = 'Picture-in-Picture started';
  static const String wait2PipFailed = 'Couldn’t start Picture-in-Picture.';
  static String wait2WordCount(int count) => '$count/$wait2MaxWords words';
  static const String fumblePlaygroundComingSoon =
      'Fumble Playground is coming soon.';
  static const String fumblePlaygroundEyebrow = 'FUMBLE PLAYGROUND';
  static const String fumblePlaygroundHeadline = 'New adventures';
  static const String fumblePlaygroundTagline =
      'CONNECT IN SECONDS, HAVE FUN FOREVER';
  static const String whoAreYouFumblingWith = 'WHO ARE YOU FUMBLING WITH?';
  static const String pickAFumbleAbove = 'Pick a Fumble above';
  static const String generateAdventure = 'GENERATE ADVENTURE';
  static const String generateAnotherAdventure = 'GENERATE ANOTHER ADVENTURE';
  static const String playgroundNoConnections =
      'Fumble someone first to create an adventure together.';
  static const String playgroundNeedConnection =
      'Select a Fumble connection to generate this adventure.';
  static const String playgroundNeedProfilePhoto =
      'Add a profile photo before generating a Playground adventure.';
  static const String playgroundNeedPeerPhoto =
      'Your Fumble needs a profile photo before generating this adventure.';
  static const String playgroundNeedSourceImage =
      'This adventure has no source image to personalize.';
  static const String playgroundAdventureUnavailable =
      'This adventure is not available in your current app version.';
  static const String playgroundVideoReady =
      'Your Playground adventure video is ready.';
  static const String playgroundVideoFailed =
      'We couldn\'t create this adventure video right now. Please try again in a moment.';
  static const String playgroundVideoTimeout =
      'Creating your adventure is taking longer than expected. Please try again.';
  static const String playgroundImageFailed =
      'We couldn\'t personalize this adventure image right now. Please try again in a moment.';
  static const String playgroundVideoTakesAboutAMinute =
      'The adventure takes about a minute.';
  static const List<String> playgroundVideoGeneratingMessages = [
    'Preparing your personalized image…',
    'Creating your shared video…',
    'Finalizing your video…',
  ];
  static const String shareWithAFumble = 'SHARE WITH A FUMBLE';
  static const String shareNeedGeneratedVideo =
      'Generate a video first, then you can share it with a Fumble.';
  static const String shareYourAdventure = 'SHARE YOUR ADVENTURE';
  static const String pickAFumble = 'PICK A FUMBLE';
  static const String selectedLabel = 'SELECTED';
  static String wait2ShareAdventureHint(String presetTitle) =>
      'Send your $presetTitle creation to one of your Fumbles.';
  static String shareWithName(String name) =>
      'SHARE WITH ${name.trim().toUpperCase()}';
  static String wait2ShareLinkCopied(String name) =>
      'Link copied — paste it to $name';
  static String wait2ShareClipboardMessage({
    required String presetTitle,
    required String recipientName,
  }) =>
      'I shared $presetTitle with you on Fumble. Open the app to watch it.';
  static const String wait2SharedWithYou = 'SHARED WITH YOU';
  static const String wait2SharedWithYouHint =
      'Creations your Fumbles sent you — open any to watch.';
  static const String wait2PresetUnavailable =
      'This preset is not available in your current app version. Please update Fumble to access it.';
  static const String wait2ShareNeedConnection =
      'You can only share with someone you have Fumbled.';
  static const String wait2SharedBy = 'Shared by';
  static const String playgroundTheThread = 'THE THREAD';
  static const String playgroundThreadHint =
      'Anyone in Fumble can post — say something about this adventure.';
  static const String playgroundCommentHint = 'Add a comment…';
  static const String playgroundNoComments = 'No comments yet. Be the first.';
  static const String connectionsEmptyTitle = 'No fumbles yet';
  static const String connectionsEmptyBody =
      'Fumble someone to save the moment here.';
  static const String addSomeone = 'Add Someone';
  static const String addSomeoneSubtitle =
      'Invite someone who is not on Fumble yet. Enter their email or phone number — one is required. WhatsApp is only a contact detail.';
  static const String importPhoneContacts = 'Import phone contacts';
  static const String importPhoneContactsSubtitle =
      'Bring in numbers from your phone so they land in Half Fumble.';
  static const String sendInvitation = 'Send Invitation';
  static const String halfFumbleCta = 'Fumble';
  static const String resendInvitation = 'Resend Invitation';
  static const String resendFumble = 'Resend Fumble';
  static const String cancelInvitation = 'Cancel Invitation';
  static const String cancelFumble = 'Cancel Fumble';
  static const String acceptConnection = 'Accept Connection';
  static const String acceptFumble = 'Accept Fumble';
  static const String declineInvitation = 'Decline';
  static const String halfFumbleWantToFumbleYou =
      'Want to fumble you, review and accept.';

  static String wantToFumbleYou(String name) => '$name Want to fumble you';

  static String youWantToFumble(String name) => 'You Want to fumble $name';

  static String halfFumbled(String name) => 'Half Fumbled $name';

  static const String sendFumbleInvite = 'SEND FUMBLE INVITE';
  static const String halfFumbleStatusLabel = 'Half Fumble';
  static const String invitationSentLabel = 'Invitation sent';
  static const String pendingAcceptanceLabel = 'Pending acceptance';
  static const String whatsAppRequired = 'Please enter a WhatsApp number';
  static const String meetingLocationLabel = 'Meeting location';
  static const String meetingDateLabel = 'Meeting date';
  static const String personalNoteLabel = 'Personal note';
  static const String fullNameLabel = 'Full name';
  static const String emailAddressLabel = 'Email address';
  static const String emailOrPhoneLabel = 'Email address (or phone)';
  static const String phoneOrEmailLabel = 'Phone number (or email)';
  static const String halfFumblePermissionDenied =
      'Couldn\'t save invitation (Firestore permission). Deploy the latest rules for project fumble-2026.';
  static const String halfFumbleInviteShared =
      'Invitation ready — share the link to invite them.';
  static const String halfFumbleShareTitle = 'Send invitation';
  static const String halfFumbleShareSms = 'Text Message';
  static const String halfFumbleShareWhatsApp = 'WhatsApp';
  static const String halfFumbleShareMore = 'Share elsewhere';
  static const String halfFumbleShareMoreSubtitle =
      'Email, AirDrop, or other apps';
  static const String halfFumbleShareSmsFailed =
      'Couldn\'t open Messages. Try Share elsewhere.';
  static const String halfFumbleShareWhatsAppFailed =
      'Couldn\'t open WhatsApp. Try Share elsewhere.';
  static const String halfFumbleInviteRevoked = 'Invitation cancelled';
  static const String halfFumbleAlreadyInvited =
      'You already have an open Half Fumble for this email or phone.';
  static const String halfFumbleAlreadyConnected =
      'You\'re already connected with this email.';
  static const String halfFumbleCannotInviteSelf =
      'You can\'t invite yourself.';
  static const String halfFumbleCannotResend =
      'This invitation can\'t be resent.';
  static const String halfFumbleCannotCancel =
      'This invitation can\'t be cancelled.';
  static const String halfFumbleInviteExpired = 'This invitation has expired.';
  static const String halfFumbleInviteNotFound = 'Invitation not found.';
  static const String halfFumbleInviteInvalid = 'This invitation is invalid.';
  static const String halfFumbleInviteUnavailable =
      'This invitation is no longer available.';
  static const String halfFumbleEmailMismatch =
      'Sign in with the invited email address to accept.';
  static const String halfFumbleEmailRequired =
      'Verify your email to accept this invitation.';
  static const String halfFumbleInviterMissing =
      'The person who invited you is no longer available.';
  static const String halfFumbleAccepted = 'You\'re now connected on Fumble.';
  static const String halfFumbleDeclined = 'Invitation declined.';
  static const String verifyEmailTitle = 'Verify your email';
  static const String verifyEmailBody =
      'Check your inbox and verify your email before accepting invitations.';
  static const String verifyEmailSignupTitle = 'Verify your email';
  static const String verifyEmailSignupBody =
      'A verification link has been sent to your email. Please verify your email, then log in to continue.';
  static const String verifyEmailSignupCta = 'Login';
  static const String authEmailNotVerified =
      'Please verify your email before logging in. We just sent a new link to your inbox.';
  static const String fumbledOn = 'Fumbled';

  static String halfFumbleShareMessage({
    required String storeUrl,
    String invitedEmail = '',
    String invitedPhone = '',
  }) {
    final email = invitedEmail.trim();
    final phone = invitedPhone.trim();
    final match = [
      if (email.isNotEmpty) 'Sign up and verify this email: $email',
      if (phone.isNotEmpty) 'Add this phone number on your Fumble profile: $phone',
    ].join('\n');
    return 'Hey! I\'ve added you on Fumble. Join me so we can connect and keep our '
        'memories together.\n\n'
        '1) Download Fumble (if you don\'t have it):\n$storeUrl\n\n'
        '2) $match\n\n'
        '3) Verify your email, then log in — open Connections → Half Fumble to review invitations.\n\n'
        'The invite matches that email or phone number. WhatsApp is not used to connect.\n\n'
        'Already have Fumble? Open the app and connect.';
  }

  static const String halfFumblePendingInviteTitle = 'Fumble invitation';
  static const String halfFumblePendingInviteBody =
      'Want to fumble you, review and accept.';
  static const String metAtPrefix = 'Met at';
  static String metAt(String place) => '$metAtPrefix $place';

  /// Placeholder subtitle on connection tiles until place copy is finalized.
  static const String metAtCoffeeBar = 'Met at The Coffee Bar';
  static const String dataNotFound = 'No connections yet';

  static const String scannerHint = 'Point your camera at their Fumble code.';
  static const String tapToCancel = 'Tap to cancel';
  static const String authenticating = 'Authenticating…';
  static const String openSettings = 'Open Settings';
  static const String cameraPermissionTitle = 'Camera access needed';
  static const String cameraPermissionSettings =
      'Fumble needs the camera to scan someone’s Fumble QR code and to take a profile photo. Open Settings and allow Camera for Fumble.';
  static const String galleryPermissionTitle = 'Photos access needed';
  static const String galleryPermissionSettings =
      'Fumble needs access to your photos so you can choose a profile picture for your Fumble card. Open Settings and allow Photos for Fumble.';
  static const String locationPermissionTitle = 'Location access needed';
  static const String locationPermissionSettings =
      'Fumble uses your location to save where you met and to set your phone country code. Open Settings and allow Location While Using for Fumble.';
  static const String locationServicesTitle = 'Location is off';
  static const String locationServicesSettings =
      'Location services are turned off on this device. Turn them on so Fumble can fill the meeting place when you Fumble someone.';
  static const String locationServicesSettingsIos =
      'Location Services are turned off. Open Settings → Privacy & Security → Location Services, turn them on, then allow Fumble While Using the App.';
  static const String locationPickerTitle = 'Meeting place';
  static const String locationFindingPrecise = 'Finding a precise location…';
  static const String locationPreciseReady =
      'Precise location found. You can still move the pin.';
  static const String locationMovePin =
      'Move the map so the pin sits on the meeting place.';
  static const String locationPoorAccuracy =
      'GPS is not precise enough yet. Move the pin, or try again.';
  static const String locationApproximate =
      'Precise location is off, so the circle may be wide. Move the pin to the right place.';
  static const String locationTimedOut =
      'Could not get a precise location. Move the pin, or try again.';
  static const String locationServicesOffShort =
      'Location is off. Turn it on, or move the pin if the map is already showing.';
  static const String locationPermissionShort =
      'Location access is off. Allow it in Settings, or move the pin if the map is already showing.';
  static const String locationConfirm = 'Confirm location';
  static const String locationRetry = 'Try again';
  static const String locationUseCurrent = 'Use current location';
  static const String pinnedLocation = 'Pinned location';
  static const String invalidQr = 'This isn\'t a valid Fumble code.';
  static const String malformedQr = 'This Fumble code is malformed.';
  static const String unsupportedQrVersion =
      'This Fumble code isn\'t supported.';
  static const String qrMissingUserId = 'This Fumble code is missing a user.';
  static const String qrMissingFumbleCode =
      'This Fumble code is missing a code.';
  static const String qrMissingName = 'This Fumble code is missing a name.';
  static const String previewNeedsNetwork =
      'Connect to the internet to finish this Fumble.';

  static const String previewTitle = 'Connect?';
  static const String previewSubtitle = 'Confirm to exchange contact cards.';
  static const String confirmFumble = 'Connect';
  static const String successTitle = 'Connected';
  static const String successBody = 'You\'ve exchanged contact cards.';

  static String successBodyFor(String name) =>
      'You\'ve exchanged contact cards with $name.';
  static const String viewConnections = 'View connections';
  static const String done = 'Done';
  static const String noteLabel = 'NOTE';
  static const String addNote = 'Add Note';
  static const String addMemoryNote = typeMemoryHint;

  static String connectWith(String name) => 'Connect with $name';

  static String previewSubtitleFor(String name) =>
      'You\'re about to exchange contact cards with $name. Confirm to save their details to your connections.';

  static const String loading = 'Loading…';
  static const String videoBuffering = 'Buffering…';
  static const String videoLoadFailed = 'Couldn’t load this video.';
  static const String retry = 'Retry';
  static const String offline = 'You\'re offline';
  static const String offlineTryAgain =
      'It looks like you\'re offline. Please connect to the internet.';
  static const String offlineContinue =
      'You\'re offline. Some features may be unavailable.';
  static const String pendingSync = 'Pending sync';
  static const String syncStatusSyncing = 'Syncing';
  static const String syncStatusFailed = 'Sync failed';
  static const String somethingWrong = 'Something went wrong';
  static const String ok = 'OK';
  static const String removeConnection = 'Remove connection';
  static String removeConnectionConfirm(String name) =>
      'This will remove $name from your connections and remove you from theirs. This cannot be undone.';
  static const String connectionRemoved = 'Connection removed';
  static const String removeConnectionFailed =
      'Couldn\'t remove connection. Try again.';

  /// Shown only if we need to explain deferred cloud delete (optional UX).
  static const String connectionRemovedOffline =
      'Connection removed. It will sync when you\'re back online.';

  // Block / Report (App Store Guideline 1.2)
  static const String blockUser = 'Block user';
  static String blockUserConfirm(String name) =>
      'Block $name? You will be removed from each other\'s connections and won\'t be able to connect or invite each other.';
  static const String blockUserCta = 'Block';
  static const String userBlocked = 'User blocked';
  static const String blockUserFailed = 'Couldn\'t block user. Try again.';
  static const String unblockUser = 'Unblock';
  static const String userUnblocked = 'User unblocked';
  static const String unblockUserFailed = 'Couldn\'t unblock user. Try again.';
  static const String blockedUsers = 'Blocked users';
  static const String blockedUsersEmpty = 'No blocked users';
  static const String blockedUsersEmptyBody =
      'People you block appear here. You can unblock them anytime.';
  static const String cannotBlockSelf = 'You can\'t block yourself.';

  /// Neutral copy when a block prevents an action (never reveals block status).
  static const String blockedSendInvitation =
      'This invitation cannot be sent right now.';
  static const String blockedResendInvitation =
      'Unable to resend this invitation.';
  static const String blockedOpenInvitation =
      'This invitation is no longer available.';
  static const String blockedAcceptInvitation =
      'Unable to connect with this user.';
  static const String blockedConnect =
      'Unable to connect. Please try again later.';

  static const String reportUser = 'Report user';
  static const String reportUserTitle = 'Report user';
  static const String reportUserSubtitle =
      'Tell us what\'s wrong. Reports are reviewed by the Fumble team.';
  static const String reportDescriptionHint =
      'Optional details (max 500 characters)';
  static const String reportSubmit = 'Submit report';
  static const String reportSubmitted = 'Thanks — your report was submitted.';
  static const String reportFailed = 'Couldn\'t submit report. Try again.';
  static const String reportAlreadySubmitted =
      'You already submitted a similar report. Thanks for flagging this.';
  static const String reportDescriptionTooLong =
      'Please keep details under 500 characters.';
  static const String cannotReportSelf = 'You can\'t report yourself.';
  static const String reportReasonRequired = 'Please select a reason.';

  static const String contactSupport = 'Contact support';
  static const String safetyGroup = 'SAFETY';
  static const String moreOptions = 'More';

  static const String delete = 'Delete';
  static const String closeTooltip = 'Close';
  static const String reloadTooltip = 'Reload';

  static const String deleteAccountConfirm =
      'This permanently deletes your account, profile photo, and connections. This cannot be undone.';
  static const String logoutConfirm = 'Log out of Fumble?';

  static const String nameRequired = 'Please enter your name';
  static const String inviteeNameRequired = 'Please enter their full name';
  static const String emailRequired = 'Please enter your email';
  static const String inviteeEmailRequired = 'Please enter their email address';
  static const String inviteeContactRequired =
      'Enter their email or phone number.';
  static const String halfFumbleContactMismatch =
      'Sign in with the invited email, or add the invited phone number. A different email or phone cannot accept this invite.';
  static const String emailInvalid = 'Enter a valid email';
  static const String inviteeEmailInvalid =
      'Enter a valid email address for the invitation';
  static const String passwordRequired = 'Please enter your password';
  static const String confirmPasswordRequired = 'Please confirm your password';
  static const String passwordTooShort =
      'Password must be at least 8 characters';
  static const String passwordNeedsUppercase =
      'Include at least one uppercase letter';
  static const String passwordNeedsLowercase =
      'Include at least one lowercase letter';
  static const String passwordNeedsNumber = 'Include at least one number';
  static const String passwordNeedsSymbol =
      'Include at least one special character';
  static const String passwordMismatch = 'Passwords do not match';
  static const String phoneRequired = 'Please enter your phone number';
  static const String phoneInvalid = 'Enter a valid phone number';
  static const String phoneAlreadyUsed =
      'This phone number is already used by another account.';
  static const String photoRequired = 'Please add a photo to continue';
  static const String selectCountry = 'Select country';
  static const String searchCountry = 'Search country';

  static const String onboardingPhotoTitle = 'Add a photo';
  static const String onboardingPhotoSubtitle =
      'Your photo appears on your Fumble card when someone fumbles with you.';
  static const String onboardingPhotoHint = 'Tap to choose from your library';
  static const String onboardingPhoneTitle = 'Add your phone number';
  static const String onboardingPhoneSubtitle =
      'This number is shared when you exchange contact cards.';
  static const String onboardingContinue = 'Continue';
  static const String onboardingFinish = 'Finish';

  static String onboardingStepLabel(int current, int total) =>
      '$current of $total';

  static const String profileUpdated = 'Profile updated';
  static const String cannotFumbleSelf = 'You can\'t fumble yourself';
  static const String alreadyConnected = 'You\'re already connected';
  static String addToContactsTitle(String name) => 'Add $name to Contacts?';
  static const String addToContactsWithPhoneDesc =
      'Save their name and phone number to your phone contacts. You can skip this anytime.';
  static const String addToContactsNameOnlyDesc =
      'Save their name to your phone contacts. A phone number wasn’t shared for this Fumble.';
  static const String addToContactsCta = 'Add to Contacts';
  static const String addToContactsSuccess = 'Saved to your contacts.';
  static const String contactsPermissionTitle = 'Contacts access needed';
  static const String contactsPermissionDesc =
      'Fumble needs Contacts permission to save someone you just Fumbled. Open Settings and allow Contacts for Fumble.';
  static const String importContactsPermissionDesc =
      'Fumble needs Contacts permission to import a phone contact into Half Fumble. Open Settings and allow Contacts for Fumble.';
  static const String addToContactsFailed =
      'Could not save this contact. Please try again.';
  static const String connectionCreated = 'Connection created';

  static const String authEmailInUse =
      'An account already exists for this email. try logging in.';
  static const String authInvalidEmail = 'Enter a valid email address.';
  static const String authWeakPassword =
      'Use 8+ characters with upper, lower, number, and a symbol.';
  static const String authWrongCredentials = 'Incorrect email or password.';
  static const String authTooManyRequests =
      'Too many attempts. Try again later.';
  static const String authNetworkError =
      'Network error. Check your connection.';
  static const String authRequiresRecentLogin =
      'Please log in again to continue.';
  static const String authFailed = 'Authentication failed.';
  static const String authAccountCreationFailed = 'Account creation failed.';
  static const String authLoginFailed = 'Login failed.';
  static const String authNotSignedIn = 'Not signed in.';
  static const String authPleaseLogIn = 'Please log in again.';
  static const String firestoreUnavailable =
      'Firestore is not enabled yet. Open Firebase Console → Build → Firestore Database → Create database, then try again.';
  static const String firestoreUnavailableShort =
      'Firestore is not enabled in Firebase Console yet.';

  static const String fumbleCodeNotFound = 'Fumble code not found.';
  static const String unableToResolveCode =
      'Unable to resolve this Fumble code.';
  static const String profileMissing = 'Your profile is missing.';
  static const String defaultUserName = 'Fumble user';

  static String fumbledOnLabel(String date) => '$fumbledOn $date';

  static String settingsAppVersionLabel(String version, String build) =>
      '${AppConfig.displayName} $version ($build)';

  /// Fallback when PackageInfo is unavailable (matches pubspec Version 1).
  static String get appVersionLabel => settingsAppVersionLabel(
    AppConfig.appVersionName,
    '${AppConfig.appBuildNumber}',
  );
}
