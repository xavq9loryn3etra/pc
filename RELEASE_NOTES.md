# Popcorn release notes

What's new in each version, newest first, in plain words for the people who
watch with Popcorn. The app shows these on its update pages (the newest five
versions), and each version's notes also go on its page on the download site.

Adding a version: before bumping `version:` in `flutter_client/pubspec.yaml`,
put a `## x.y.z` heading at the top with a `- ` line for each change people
will notice. Keep each line short and free of technical words.

- A new **last** number (4.5.3 → 4.5.4) is a small update: nobody is
  interrupted; Settings offers it, with a dot on its tab.
- A new **middle or first** number (4.5.x → 4.6.0) is a big update: everyone
  older sees the full-screen update when they open the app.

## 5.0.2

- Smoother everywhere: scrolling, switching tabs and opening titles, on slower phones and computers too.
- On Windows, Home no longer stutters when you scroll it right after opening Popcorn.
- A title's page now fades in softly instead of popping in.
- On slow connections, Popcorn shares less with others while your film is catching up, so more of your connection goes to the film.
- Sharper film logos on the start screen and Home.
- Top Rated is shorter: the 20 best films and series.
- Fixed: links that open a title in Popcorn could cause an error.

## 5.0.1

- Smoother films on slower laptops, where they could stutter or flash black: Popcorn now sharpens the picture only on computers fast enough for it.
- Subtitles no longer go missing when the connection is busy: Popcorn keeps trying, and says "Syncing subtitles…" meanwhile.

## 5.0.0

- Films and episodes can start sooner, above all when few people are sharing them.
- Subtitles no longer get stuck: if one doesn't download within a few seconds, Popcorn moves on to the next.
- Carry on watching straight from the slideshow on Home: titles you've started have a Resume button there.
- Home is ready when you open it, and its slideshow never waits for a picture.
- Top Rated now lists the best-loved films and series, in the order of their IMDb ratings.
- A series' page shows the picture of the season you're watching.
- On phones, Quality, Audio, Subtitles and Video Size each have their own button in the player, and the Quality button shows the quality you're watching.
- Continue Watching cards are easier to read: the episode sits above a full-length progress bar.
- On phones, the clock and icons at the top stay easy to see over bright pictures.
- Good copies of films still in cinemas show up as soon as they exist.
- The update page opens smoothly.

## 4.10.11

- Fixed: when you'd watched every episode out so far, a series lost its "Watched" marks. They now stay, and lost ones come back.
- Continue Watching shows the poster of the season you're watching.
- Trending shows a new season's own poster for its first three months.

## 4.10.10

- On computers, films look better: a sharper picture, slightly richer colours, smoother skies and dark scenes, and brighter HDR films.
- Voices are clearer in films with surround sound, above all in earphones.
- The player no longer waits for the download while you watch, which could freeze it for a few seconds.
- On computers and TVs, the player's controls stay on screen while the list of episodes is open.
- Fixed: on computers, Popcorn could close by itself when another film or episode started.
- The sync button inside the player's Subtitles button looks better: it now has its own soft circle.

## 4.10.9

- Subtitles out of time? The sync button now checks them against the part you're watching, so it can find a better fit. It works while paused too.
- The sync button is easier to reach: it's in the player's Subtitles button. On phones, it's in the player's Settings, beside Subtitles.

## 4.10.8

- More subtitles: when a film comes with its own subtitle files, Popcorn now uses them. New films often have subtitles this way first.
- Films no longer play in another language by mistake: copies dubbed in Polish, Czech, Ukrainian and many more languages are now recognised and left out.
- Copies that are really a different film are left out.
- The description now shows for every film and series when you pause.

## 4.10.7

- Goosebumps: The Vanishing now really plays: it was stuck loading.

## 4.10.6

- Some series that wouldn't play now do, such as Goosebumps: The Vanishing. Their subtitles and Skip Intro work too.

## 4.10.5

- Subtitles now follow what's actually said: versions retold from another language are only used until a proper one is ready.
- Copies of a film with another language's subtitles stuck on the picture are no longer picked.
- Fake copies of new films are skipped. A film with no real copy yet now simply says "Still in cinemas".
- Clearer messages when a quality won't start.

## 4.10.4

- Episodes that come as two parts in one video no longer treat the second part as end credits, and aren't marked as watched halfway through.

## 4.10.3

- Subtitles stay in time through the whole episode. Before, they could fit one part and drift seconds early or late in the rest.

## 4.10.2

- Subtitles line up with what's said sooner and more reliably.
- Opening a movie or show is smoother: its page no longer jerks just as it finishes sliding in.

## 4.10.1

- Subtitles now pick the copy made for the same kind of video you're watching, so episodes no longer end up a couple of seconds late partway through.

## 4.10.0
- Skip Intro, Skip Recap and Skip Credits now jump to exactly where the show carries on, even when the intro is short, and the button goes away once pressed.
- While subtitles are being synced, a small spinner shows on the Subtitles button (Settings on phones), so you can see it without opening the menu.
- The subtitle list now opens at the language you've chosen.
- Subtitles that drift out of time in different parts of a film, for example in a different cut or around ad breaks, are now timed part by part.
- On phones, you can swipe up and down for brightness and volume anywhere beside the film, the black bars at the sides included.
- While a title page checks a film, its Play button shows a soft shimmer instead of a spinner.
- On Android TVs, films play more lightly: the TV now puts the picture on screen itself.
- On Windows, Popcorn opens more smoothly and responds to clicks sooner after it starts.
- On Windows, buttons no longer switch between frosted and plain black from one day to the next.

## 4.9.3
- On Windows, Popcorn no longer sometimes stays running in the background after you close it, which stopped it from opening again until it was ended in Task Manager.

## 4.9.2
- On Windows with two screens, Popcorn no longer gets smaller each time it opens and then stops opening at all. It opens where you left it, at the same size.

## 4.9.1
- With subtitles on, Popcorn now prefers a copy of the film that has subtitles made for it, so they get in time sooner and more often.
- Subtitles no longer give up after the first couple of minutes, and "Syncing subtitles…" stays on screen until they're ready.
- The home slideshow shows a film's logo again after a moment's trouble loading it.
- The player's buttons sit a little lower, with even space above and below.

## 4.9.0
- Subtitles get in time much sooner, also when you carry on watching partway through an episode, where they sometimes never got in time before.
- Films with surround sound now get their subtitles in time on phones too.
- On a computer, a click on the film pauses it straight away, and clicks no longer get missed when the mouse moves a little.
- Continue Watching shows the play button on the next episode too, even before you start it.
- On TVs, the "i" button on a Continue Watching card lets you open the title or remove it from the row.
- The subtitle list starts with Off and Sinhala, then every other language from A to Z.

## 4.8.2
- Subtitles are ready sooner after a film starts.
- Subtitles that come inside the video are now checked too, and moved if they're out of time. Their sync button works as well.
- On TVs, the screen switches to the film's own speed, so camera pans look smoother. Some TVs go dark for a moment as the film starts.
- On TVs with a soundbar or receiver, Dolby Digital and DTS sound goes straight to it, for the full surround.
- TVs with little memory have more room to spare while a film plays.
- Posters take less memory, so scrolling is smoother on older phones.

## 4.8.1
- In Search and Ask, a tap on the page or a swipe up or down puts the keyboard away, so the buttons at the bottom show again.

## 4.8.0
- Ask has four fresh suggestions every day, made with your Gemini key and the same on all your devices.
- In Ask, your question moves to the top while the answer is on its way.
- The note under each Ask answer now shows the Ask logo.
- The film's logo on the start screen is bigger on large screens.
- The notes on the update page scroll smoothly from top to bottom.
- The update page opens more smoothly, and its posters stand straight.
- When sync needs you (for example to sign in again), the Settings button shows a small red dot and the Sync row says Error.
- On phones, the back button takes you to Home first, then a second press leaves the app.

## 4.7.5
- Updates download more reliably: if the download gets stuck, it carries on from where it stopped instead of failing.
- The update button now fills all the way when the download is done.
- Films and episodes start sooner on mobile data too: Popcorn gets a small head start (about 6 MB) on what you're likely to play next, as it already did on Wi-Fi. The "Download ahead" switch in Settings is gone.
- Ask no longer leaves a big empty space under an answer to scroll into.

## 4.7.4
- The Ask logo is back to the plain popcorn, now with crisp, clean edges on every screen.

## 4.7.3
- A sharper Ask logo with a friendly little face, on the Ask page and its button.

## 4.7.2
- On a Mac, double-click the film (or press F) to watch it full screen, like on Windows. Double-clicking no longer skips ahead.
- Behind-the-scenes improvements that help us find and fix problems faster.

## 4.7.1
- The keyboard no longer pops up over the film when you play something you found in Search.
- Messages at the bottom of the screen now sit just above the buttons, instead of floating too high.

## 4.7.0
- On TVs with little memory, Popcorn now uses much less of it while you browse, so it runs more steadily there.
- On the Home screen, the Popcorn logo now scrolls away smoothly instead of being cut off at the top.
- Subtitles stay above the progress bar when you open a menu while watching.
- Sinhala subtitles stay in time with the video, and show straight away when you switch back to them.
- Sinhala subtitles are now the same size as English ones.
- On Windows, Popcorn always opens when you click it, even right after closing it.

## 4.6.0
- Small updates no longer interrupt you: Settings shows when one is ready, with what's new, and you update when you like.
- The update screen now shows what's new.
- Sinhala subtitles get in time much sooner, using the English subtitles built into the video when it has them.
- When two people speak in one Sinhala subtitle, each gets their own line again.
- Subtitles stay on screen when you pause.
- The "Syncing subtitles…" note is now the same size as the subtitles.
- The Home slideshow is cleaner, with the title's logo a little lower.
- Moving between tabs is calmer: the background glow stays still.
- On Windows, the side panel is tidier and the Ask button shows the Ask logo.

## 4.5.3
- When something goes wrong, Popcorn sends a short crash report so it can be fixed. It never includes your Google account or keys.

## 4.5.2
- Sinhala subtitles are in time straight away when the English ones already are.

## 4.5.1
- Page titles get their frosted backing back as you scroll.
- Logos in the Home slideshow no longer appear late.

## 4.5.0
- Subtitles get in time with the film by themselves, and Popcorn picks the copy that fits.
- Finished films leave Continue Watching. A finished series comes back when a new episode is out.
- Press and hold a Continue Watching card for More Info, or to remove it, with Undo.
- Smoother playback on TVs while subtitles sync.
