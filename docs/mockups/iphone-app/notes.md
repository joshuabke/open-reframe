# Mockups: the iPhone app

State of 2026-12-25, fourth round, and #51, #52, #55, #56 and #57 of 2026-12-26, copied from the design canvas. Open the HTML files in a browser at 390x844, `kleines-iphone` at 375x667; `prototyp.html` can be used. The texts are the ones for the app. Where a mockup and a decision in an issue differ, the decision counts.

![Start, overview, editor, moving all Shots, Movement and the finished export](screenshots/overview.jpg)

| Issue | Screens |
| --- | --- |
| [#3](https://github.com/joshuabke/open-reframe/issues/3) Library and import | `start`, `start-wieder`, `laden`, `fehler` (pick a part of a long video), `upload` (the first seconds are prepared), `format-fehler` |
| [#4](https://github.com/joshuabke/open-reframe/issues/4) Editor and export | `uebersicht`, `editor-b` (Finished View, the default), `editor-a` (Whole View), `modus-manuell`, `zoom-finger`, `ansicht-fertig`, `quelle-hochkant`, `quelle-opengate`, `hinweis-pixel`, `kleines-iphone`, `blatt-mehr`, `blatt-teilen` (split and join, opened by the scissors), `export`, `export-laeuft`, `export-unterbrochen`, `fertig` |
| [#30](https://github.com/joshuabke/open-reframe/issues/30) Within reach of the thumb | `editor-b` (strip and scissors at the bottom), `editor-ganzes-video` (the bar runs over the whole video), `alle-verschieben-raster` (all Shots, right in the pictures), `alle-verschieben` (one Shot after the other) |
| [#5](https://github.com/joshuabke/open-reframe/issues/5) Autoframe | `uebersicht-autoframe`, `hinweis-unsicher`, `blatt-aehnliche` |
| [#6](https://github.com/joshuabke/open-reframe/issues/6) Movement | `modus-schwenk` (both boxes can be dragged), `modus-schwenk-rand`, `modus-zoom` (one end selected) |
| [#52](https://github.com/joshuabke/open-reframe/issues/52) Times, curve and colours of a Movement | `bewegung-start`, `bewegung-ende` (each picked, the end just set), `bewegung-spielt`, `bewegung-fertig` (Finished View, linear), `bewegung-mehr`, `bewegung-320` |
| [#23](https://github.com/joshuabke/open-reframe/issues/23) Editing during the search for Cuts | `editor-suche` (the last tile shows how far the search is), `editor-suche-ende` (playing has caught up with the search), `uebersicht-suche` |
| [#32](https://github.com/joshuabke/open-reframe/issues/32) Preview with the buttons of other apps | `vergleich-auswahl`, `vergleich-tiktok`, `vergleich-instagram`, `vergleich-facebook`, `vergleich-youtube` |
| [#33](https://github.com/joshuabke/open-reframe/issues/33) A part of every video | `teil-kurz` |
| [#34](https://github.com/joshuabke/open-reframe/issues/34) HDR in the export | `export-hdr` |
| [#55](https://github.com/joshuabke/open-reframe/issues/55) Crop back to the centre, buttons at the lower right | `editor-daumen`, `editor-daumen-ganz` (nothing to put back), `editor-daumen-zieht` (no buttons during a drag), `editor-daumen-app`, `editor-daumen-auswahl`, `editor-daumen-320`, `verschieben-alle-zurueck`, `verschieben-einzeln-zurueck` |
| [#51](https://github.com/joshuabke/open-reframe/issues/51) Similar Shots as Groups in the overview | `uebersicht-a-alle`, `uebersicht-a-aehnliche`, `uebersicht-a-einzeln`, `uebersicht-320`, `aehnliche-gruppe`, `aehnliche-abgewaehlt` (one taken out), `aehnliche-allein` (one left), `aehnliche-leer`, `gruppen`, `gruppen-direkt` (a finger moves the Group right away), `gruppen-gross*` (a Group of 12), `gruppen-zuordnen`, `gruppen-neu` (into another Group or a new one), `gruppen-suche`, `einzeln-mehrere`, `autoframe-alle-fertig` (the message that stays), `autoframe-gewaehlte` |
| [#56](https://github.com/joshuabke/open-reframe/issues/56) What Autoframe looks at | `autoframe-bewegung` (the default), `autoframe-sucht` (just switched to people), `autoframe-personen`, `autoframe-nichts` (nothing moves), `autoframe-alle`, `autoframe-alle-wahl` (for all Shots) |
| [#57](https://github.com/joshuabke/open-reframe/issues/57) Tutorial | `tutorial-1` to `tutorial-6`, `tutorial-2-320`, `tutorial-start`, `tutorial-start-wieder` (the button "So geht’s" on the first screen) |

From #55 on the buttons over the picture are at the lower right. The other screens of the editor still show them at the upper right, and `alle-verschieben*` without the button; there `editor-daumen*` and `verschieben-*-zurueck` count. From the bottom: Shot or whole video with the time, the view, the reset, the button of the Mode, the interface of an app. So the others stay where they are when the view or the Mode changes. The bar reaches to the right edge. The choice of an app opens up and to the left, messages are beside the buttons. On a screen 320 points wide the title leaves out "von 18". These screens, `bewegung-*`, `autoframe-*`, `tutorial-*` and those of #51 are not in `design.json`: the canvas takes 48 screens at most, so there they are a design of their own.

From #51 on "Alle | Ähnliche | Einzeln" is in the header of the overview, also while Crops are moved. `uebersicht`, `uebersicht-autoframe`, `uebersicht-suche` and `alle-verschieben*` are from before; there `uebersicht-a-*` and `verschieben-*-zurueck` count. In "Ähnliche" the app does what `gruppen-direkt` shows. The names of the Shots in one Group and the picture of "Wohin gehört …?" are examples.

The six cards of the tutorial move, with the times at the top of each file. The app draws them from the same times, see `OpenReframe/Tutorial`; with "Reduce Motion" both show one still picture. For the first screen `tutorial-start` and `tutorial-start-wieder` count, `start` and `start-wieder` have the old words and no way to the tutorial. In the app the name and that button stay at the top while the videos scroll, except with very large text. The line about the pictures on the first card is only in the app.

Autoframe has a new icon without a person in it, in all screens. The reasons for a "?" speak of a "Motiv" and not of a person, because it can be anything that moves: `hinweis-unsicher` shows the old words.

Not drawn: a search that has stopped. The tile then says "Weiter", and a message with "Weitersuchen" is over the picture and at the top of the overview.

"Mehr" in the header of the overview is left out, it has nothing to open yet.

For Movement `bewegung-*` count and no longer `modus-schwenk*` and `modus-zoom`: green is the start, red and dashed the end, the picked box is pale, and there is no line between them. "[" and "]" at the ends of the bar set the time to what is seen and pick that end; filled means picked. The marks on the bar are no buttons, the finger snaps to them. To look at an end without setting it, tap its box. In the Whole View the picture lies above the middle and the buttons below it, in pairs on a low screen. There the app fills them from the lower right corner, also when there are three (`editor-daumen-ganz` at 320 points shows another order), so that none changes its place with the Mode.

Not drawn for Movement: the words for one that is too fast ("Gekürzt, damit es nicht zu schnell wird"), for a Shot that is too short ("Dieser Shot ist zu kurz für eine Bewegung") and while a better one is looked for ("Sucht eine Bewegung, die passt"). No Shot is marked "Bewegung möglich": decided on 2026-12-25 in #6.

In `vergleich-*` the places of the texts and buttons are a first guess. The app has them as measured in current pictures of the four apps, see "Interfaces of other apps" in [architecture.md](../../architecture.md). YouTube has no thumb down any more, Instagram a floating row of tabs.
While Autoframe is at work, the overview shows a panel with the number of the Shot and "Abbrechen" above the cards, and the editor shows the same as a message on the picture. There is no mockup of it, except for `autoframe-sucht`.

The zoom slider is not part of the app. The variable `--zoom-display` still shows it for comparison.

Pictures: *Tears of Steel*, (CC) Blender Foundation, [mango.blender.org](https://mango.blender.org), [CC BY 3.0](https://creativecommons.org/licenses/by/3.0/), cropped. Font: Instrument Sans, [OFL 1.1](fonts/OFL.txt).
