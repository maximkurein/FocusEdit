# Changelog

Все заметные изменения FocusEdit. Формат — [Keep a Changelog](https://keepachangelog.com/),
версии — [Semantic Versioning](https://semver.org/). Заголовки правит
`scripts/update_version.py`; текст заметок пишется руками.

## [Unreleased]

## [1.11.0] - 2026-12-22

### Added
- Text at the left edge: View ▸ Align Text Left (⌃⌘L), the palette (*Text position*) or an Align Left button from Customize Toolbar… move the writing column from the middle to the left, in the editor and in Preview; the choice is remembered. Windows: the palette
- Line spacing: Compact, Normal, Relaxed (Mac: View ▸ Line Spacing; both: the palette)
- Command palette: the commands you ran last come first, the letters that matched are bold, and a line at the bottom names the keys. Mac: an icon for each command, the chosen row in the accent colour, and ↑ on the first row goes to the last one, as on Windows
- Start screen: All Commands… opens the palette. Mac: icons, and rows light up under the mouse
- Mac: a short notice at the bottom of the window says what a shortcut or a toolbar click changed (focus, font, text size, typewriter, sounds…) and when HTML was copied or exported

### Changed
- Mac: the editor's lines have a little more room by default (Normal), closer to the preview; Compact is the old look

### Fixed
- Mac: Export as HTML… said nothing when the file could not be written; now it shows the error

## [1.10.2] - 2026-12-01

### Added
- Mac: buttons over each flowchart in the preview — Compare, Code, To Board, From Board — so the diagram commands are one click away instead of in Edit ▸ Diagram and File. They show while the mouse is over the picture, while the cursor is in that diagram and while comparing. Code links the block clicked last (it says so when none is); To Board exports that diagram; From Board imports a board in place of it

### Fixed
- Mac: Link to Code, Replace Diagram and the code popover now work in Markdown files with Windows line endings (CRLF), which keep their CRLF

## [1.10.1] - 2026-12-01

### Fixed
- Mac: File ▸ Export Diagram as Claude Whiteboard… (and the Diagram commands) were greyed out when the window itself had the focus — after a click on the toolbar, or in Preview with nothing selected. The window now passes them on to the editor. Export is always enabled and says why when the document has no flowchart
- Mac: in a file with Windows line endings (CRLF) the board export took a plain row layout instead of the preview's, and Compare with Last Commit did not mark the picture; both now match the drawn diagram
- The Windows version of the 1.10 diagram features (code links, Compare with Last Commit, Claude Whiteboard) is planned for a later 1.10.x release

## [1.10.0] - 2026-12-01

### Added
- Mac: diagram blocks linked to source code. A `%% src: E1 PriborTL7/SPI.c:104-109` line (or `path#"text on the line"`, and `%% src-root:` for the folder) gives block E1 a ‹/› badge in the picture; a click on it shows those lines of the file over the diagram, with buttons to open them in FocusEdit (selected, in their own window), in VS Code, Cursor, Xcode or Sublime Text at that line, or to copy `SPI.c:104`. If the lines moved, the text after `#` finds them again and the popover says so. Link Block to Code… (Edit ▸ Diagram, the block's right-click menu, the palette) asks for the file and lines and writes the `%%` line
- Mac: Edit ▸ Diagram ▸ Compare with Last Commit (⌥⌘D): each flowchart of a file in git is compared with its last commit (or, when the file has no changes since, with the commit before). New blocks and arrows are green with a +, blocks with a new label orange (the old one in the tooltip), removed arrows a dashed red line; a bar over the picture picks another commit, counts the changes, steps through them (‹ Prev / Next ›) and lists what was removed. The lines in the text are marked too, and the picture follows while you type
- Mac: File ▸ Export Diagram as Claude Whiteboard… (⇧⌘E) saves the flowchart under the cursor as a board, `<file>.board.json`: blocks with their shape, colour, text and group, groups as containers, arrows with their label and sides, at the places they have in the preview. File ▸ Import Claude Whiteboard… turns such a board back into Mermaid: shown first, with "Match to this diagram by label" (keeps the block ids of the diagram it replaces) and "Keep notes as %% board: comments", then saved as a new `.mmd` file or put in place of the diagram under the cursor (⌘Z undoes it)
- Mac: `--snapshot` takes `--diagram-code ID`, `--compare` and `--board out.json` for checking these from the command line

### Changed
- Mac: a file that is not UTF-8 (Windows-1251 source code, for example) opens as Windows-1251 and is saved back in it, instead of failing to open

## [1.9.2] - 2026-11-28

### Added
- Windows: Mermaid diagrams in the preview, as on the Mac: ```` ```mermaid ```` blocks are drawn (zoom, full size view on double-click, copy as PNG, SVG or code from the ⧉ button or a right-click), and printing draws them too. Mermaid and the ELK layout load on first use, so documents without diagrams start as fast as before
- Windows: `.mmd` / `.mermaid` diagram files open (Open, drop, "Open with") and show their picture in Split; File ▸ New file… has "Mermaid diagram .mmd" with the ten diagram templates
- Windows: the Diagram button in the toolbar: insert a template, Block / Arrow / Group, and the direction, hand-drawn look, ELK layout and theme of the diagram under the cursor (written to its front matter; Ctrl+Z undoes each change). The same commands are in the palette
- Windows: the outline has Headings / Diagrams tabs: every diagram of the document, Block / Arrow / Group, Template, and Properties (shape, color, arrow kind) of the block on the cursor's line
- Windows: editing from the picture: a click on a block puts the cursor on its line (Split), a double-click renames it in place, a drag from block to block adds an arrow, the right-click menu adds a next block, duplicates or deletes it; a diagram Mermaid cannot read gets the wrong line underlined; the block on the cursor's line is outlined in orange; inside a diagram the suggestions are its block ids and Mermaid's words
- Windows: Excalidraw boards (built in, offline): New Excalidraw Board (Diagram button, palette), `.excalidraw` files open like documents, Save / Save As (Ctrl+S), export to PNG and SVG, Copy PNG; the board covers the window and Close (or Esc when saved) goes back to the text. Open in Excalidraw (Diagram button, palette, the picture's right-click menu) turns the diagram into an editable drawing

## [1.9.1] - 2026-11-27

### Added
- Mac: Excalidraw boards for free drawing with a hand-drawn look (Excalidraw 0.18.1, MIT, built in, works offline): File ▸ New From Template ▸ Excalidraw Board or the palette opens a board; shapes and arrows are moved with the mouse; boards are saved as `.excalidraw` files (⌘S, opened like any document); File ▸ Export Board as PNG… / SVG… and Copy Board as PNG
- Mac: Open in Excalidraw (Edit ▸ Diagram, the Diagram toolbar menu, the palette and the picture's right-click menu) turns the Mermaid diagram into an editable drawing on a new board, its blocks, arrows and groups as shapes

### Fixed
- Mac: the Headings / Diagrams tabs of the outline sidebar no longer slide under the toolbar

## [1.9.0] - 2026-11-27

### Added
- Mac: Edit ▸ Diagram works on the Mermaid diagram under the cursor (in Markdown or a .mmd file). Insert Template adds a ready diagram: flowchart, flowchart with groups, sequence, class, state, entity relationship, Gantt, mindmap, timeline, architecture. Direction turns a flowchart top to bottom, left to right, bottom to top or right to left. Look switches between the classic and the hand-drawn style. Layout ELK lays out large diagrams with fewer crossing arrows. Diagram Theme gives one diagram its own colours (default, neutral, dark, forest) instead of the preview's. The settings go into the diagram's own front matter (`config:`), so GitHub and mermaid.live show it the same way; ⌘Z undoes each change. The command palette has the same commands
- Mac: in Split, a click on a block in the picture puts the cursor on the line that defines it
- Mac: a diagram Mermaid cannot read gets the line with the mistake underlined in red in the text, until the next edit
- Mac: the outline sidebar has a Diagrams tab in Markdown (a diagram file shows it on its own): every Mermaid diagram of the document by its title and kind, the one under the cursor selected, a click goes to it. Below the list, Block, Arrow and Group add to the diagram under the cursor after its line, with the placeholder text selected: in a flowchart a block with a new id, an arrow from the block on that line to a new one, a subgraph; in a sequence diagram a participant, a message, a loop. Template ▾ inserts a ready diagram. The same commands are in Edit ▸ Diagram (Insert, Show Diagram List) and in the palette
- Mac: double-click a block of a flowchart in the preview to rename it right in the picture: Enter changes its label in the text (⌘Z undoes it), Esc cancels. A double-click outside the blocks still opens the full size view
- Mac: edit a flowchart with the mouse in the preview: drag from one block to another to add an arrow between them; right-click a block for Rename…, Add Next Block, Duplicate and Delete (the copy commands stay in the same menu). Each change is made in the text and ⌘Z undoes it
- Mac: File ▸ New File… makes Mermaid diagram files too: choose "Mermaid diagram .mmd", then one of the ten diagram templates
- Mac: the Diagram menu, the Diagrams tab and the completions work in plain text too (an untitled document is plain text), not only in Markdown and diagram files
- Mac: completion inside a diagram: while you type, the grey suggestion (and the ⌥Esc list) offers the diagram's own block ids (participants in a sequence) and Mermaid's words for its kind (subgraph, style, classDef, participant, loop, section…), the diagram kinds on its first line and config words in its front matter, instead of dictionary words
- Mac: in Split, the block on the cursor's line is outlined in orange in the picture
- Mac: Properties on the Diagrams tab (and Edit ▸ Diagram ▸ Block Shape, Block Color, Arrow) for the block on the cursor's line: shape (rectangle, rounded, stadium, subroutine, database, circle, decision, hexagon, parallelogram, flag), fill colour (a `style` line; None removes it) and the kind of its arrow (arrow, dotted, thick, line, both ways)
- Mac: a Diagram button in the toolbar: a click shows the Diagrams list, its arrow offers New Diagram, New File… and the templates to insert at the cursor. A template chosen in an empty untitled document makes it a diagram file (.mmd); one inserted while only the text is shown opens Split, so the picture is beside it

## [1.8.0] - 2026-11-27

### Added
- Mac: Mermaid diagrams in the preview. A ```mermaid block is drawn as a picture in the preview's colours (Mermaid 12.3.0 ships inside the app, no internet needed). The picture fits the page width and is never cut off; a wide diagram may use the whole window width in Preview
- Mac: zoom a diagram with the − / Fit / + buttons that appear over it, with ⌥-scroll or a pinch; zoomed, it scrolls in its own frame and can be dragged
- Mac: double-click a diagram (or ⤢) to open it over the whole page, fitted to the window: scroll or pinch to zoom, drag to move, Esc or × to close
- Mac: a diagram with a syntax error shows Mermaid's message under the last good picture while you type
- Mac: copy a diagram from the preview: the ⧉ button over it or a right-click gives Copy as PNG (twice the size, on the page's background), Copy as SVG and Copy Mermaid code
- Mac: Export as HTML and Copy as HTML put the diagrams in as pictures (SVG inside the page). File ▸ Export Preview as PDF… saves the page as the preview shows it, diagrams included, in pages. A .mmd file prints and exports to PDF as its picture
- Mac: Mermaid diagram files (.mmd, .mermaid). They open in Split with the picture beside the text, updated as you type and fitted to the pane; the text gets light highlighting (diagram kind, keywords, arrows, labels, %% comments). File ▸ New From Template ▸ Mermaid Diagram; the Library and drag-and-drop take them too; the ? hints sheet has a Mermaid section

## [1.7.2] - 2026-10-30

### Added
- Windows: a Save as… button in the toolbar next to Save (Ctrl+Shift+S). The hints sheet lists it on its own row: a new name, folder or format (.txt, .md, .fountain, .rtf). The same row is in the Mac hints

## [1.7.1] - 2026-10-29

### Added
- Windows: Edit / Split / Preview are three buttons in the toolbar instead of one that cycles; Ctrl+Shift+V still cycles
- Windows: a divider between the editor and the preview; drag to resize, double-click for equal panes
- Windows: each saved file remembers its view, outline and pane split and gets them back when opened again
- Windows: the theme button opens a menu like the Mac: the editor's theme and the preview's own (or "Same as editor")
- Windows: Ctrl+wheel zooms, Ctrl+0 resets, the keypad +/- work; zoom steps by 2 (10-40)
- Windows: with no file given the start screen (New file, Open, recent files) is shown instead of reopening the last document

### Changed
- Windows: a more modern preview (headings, quotes, code blocks, tables, links, rules)

### Fixed
- Windows: in Split the preview was 64px wider than the editor; the panes are equal now

## [1.7.0] - 2026-10-28

### Added
- Mac and Windows: in the Markdown preview, a click in a fenced code block copies the command. A drag-selection is left for ⌘C / Ctrl+C
- Mac and Windows: the ? hints sheet is up to date (palette, view, print, new file, click to copy, preview theme). It shows this app's shortcuts: ⌘ on the Mac app, Ctrl (or ⌘ if that build is running on a Mac) on Windows

### Fixed
- Mac: closing a window no longer crashes. The preview's click-to-copy hook was being set up while the window was already going away
- Mac: switching to Split before the preview had loaded no longer crashes (nil web view)
- Mac: the library and outline widths are remembered. A file opens again with the side panels at the width they were dragged to, and a file never opened before uses the last width. Resizing the window and switching Edit / Split / Preview leave them alone

## [1.6.11] - 2026-10-28

### Added
- Mac and Windows: a Print button in the toolbar next to Save (⌘P / Ctrl+P); the print dialog also saves as PDF. On the Mac a customised toolbar starts from the default layout once more
- FocusEdit is open source under the GNU GPL v3.0. The About window (Mac) and the About block in the hints (Windows) have one quiet line for an optional tip

### Changed
- Mac: the app identifier is now `com.kurein.focusedit`, as on Windows, instead of the `com.example…` placeholder. Settings saved by earlier versions are copied over at the first launch

### Fixed
- Mac: underscores inside words (`app_keys.json`, `snake_case`) no longer turn the text between them italic, nothing is styled inside `` `code` ``, and the lines of a fenced code block are shown as code without emphasis

## [1.6.10] - 2026-10-28

### Changed
- Mac: the column-width button (Small / Medium / Large) is gone from the toolbar and from View. In the editor the text keeps one reading column; beside the preview the divider sets the width

### Fixed
- Mac: Split opens with the editor and preview at equal widths, and they stay in that proportion when the window is resized, a sidebar opens or the file is opened again. Only dragging the divider changes the proportion, and that is what the file remembers. Widths saved by earlier versions are forgotten once

## [1.6.9] - 2026-10-28

### Fixed
- Mac: closing a split view no longer stores the preview collapsed to a narrow strip. The next open keeps the editor and preview widths that were on screen

## [1.6.8] - 2026-10-28

### Changed
- Typewriter scrolling starts off. A new file and a file opened again begin at the top, under the toolbar. The toolbar button (⌘T / Ctrl+T) still keeps the caret line in the middle
- Mac: the first Split opens both panes at a reading width (not half of a large screen). A window that is already wider is narrowed to that. After you drag the divider or resize the window, a file you close opens again with that view and those sizes
- Mac and Windows: the preview can use the editor's theme, including Sepia, or its own. The choice is remembered. Until you pick one, the preview follows the editor. Print and exported HTML stay black on white
- Mac and Windows: a PowerShell theme, the PowerShell 7 console — navy background and light gray text — for the editor and, separately, for the preview
- The built app and DMG are written to `build/`, which Finder shows. The compiler's own files stay in the hidden `.build`

### Added
- Mac: Edit | Split | Preview switcher in the toolbar in place of the single eye button, as on Windows. ⌥⌘P still cycles, Esc leaves Preview, and the switcher follows. For Fountain, Split and Preview are disabled. The default window is a little wider (1180 pt) so Hints and Outline stay out of the overflow menu
- Mac: zoom as on Windows: ⌘+ / ⌘= / ⌘− step by 2 points (10–40), ⌘0 (View ▸ Actual Text Size) returns to 16, and ⌘-scroll with a mouse wheel or trackpad zooms. The preview's text follows the editor's size without reloading the page

## [1.6.5] - 2026-10-22

### Changed
- Mac: typewriter scrolling keeps the caret line in the middle of the page below the toolbar, as on Windows. The margin is 45% of that area, so the line is no longer shoved to the bottom of the window with a blank band above it. Clicking and dragging leave the page where it is; typing and the keyboard recenter the line. With the button off, the text starts under the toolbar with a short margin
- Mac: Preview, Split, and HTML export work for plain text as well as Markdown. Fountain stays in the editor, as on Windows

## [1.6.4] - 2026-10-22

### Added
- Mac: Column width, font and full screen buttons in the toolbar, as on Windows. Column width uses the same horizontal icon (two bars and a left-right arrow) and cycles Small, Medium and Large; the arrow lists them. Font cycles System, Monospace and Serif. Full screen hides the toolbar and the menu bar (⌃⌘F). A customised toolbar starts from the new default layout once

## [1.6.3] - 2026-10-21

### Added
- Mac: quitting (`⌘Q`) with unsaved changes always asks: Save / Don't Save / Cancel, or Review Changes… for several documents. Before, with autosave and window restoration, macOS could quit without asking and only offer the text back at the next launch
- Mac: the Library sidebar explains itself: a header with the folder's name and buttons to reload it and to choose another; when no folder is chosen, a short explanation and a Choose Folder… button. Dropping a folder on the sidebar chooses it (the hint promised this but it did not work); the folder is read again whenever the sidebar is shown, so new files appear; double-clicking a subfolder opens or closes it

## [1.6.2] - 2026-10-21

### Added
- Mac: a Save As… button in the toolbar next to Save (a customised toolbar starts from the default layout once more)

### Fixed
- Mac: `--snapshot` ignores the saved window state, so a check run never reopens (and then closes) your own windows

## [1.6.1] - 2026-10-21

### Added
- Mac: New File…, Open and Save buttons in the toolbar, as on Windows (a toolbar you had customised starts from the new default layout once)
- Mac: the start screen, as on Windows: an empty untitled document shows New File…, Open… and up to five recent files; the first letter you type removes it. A file opened while only such an empty document is on screen takes its window
- Mac: File ▸ Close File (`⌘W`) keeps a window when it closes the last document: an empty one with the start screen, like Close file on Windows. The window's close button still closes everything

## [1.6.0] - 2026-10-21

### Added
- Mac: the Markdown preview and HTML export now render tables with column alignment, task lists, strikethrough, nested and loose lists, numbered lists that start at any number, setext headings, rules, hard line breaks, reference links (`[text][label]`), bare web addresses, backslash escapes, `~~~` fences and code blocks with `class="language-…"`. Raw HTML stays text and links stay limited to web and mail addresses, as before
- Mac: command palette (`⇧⌘P`, View ▸ Command Palette…): every action by typing a few letters, as on Windows — files, export, view modes, outline and library, focus, typewriter, themes, column width, fonts, text size, full screen, Vim, writing aids, Markdown formatting, hints, About and the recent files. The shortcuts shown are read from the menus. A number offers "Word goal: N words" and "Go to line N"
- Mac: word goal (palette: Word goal 250 / 500 / 1000 / 2000 / off, or any number) with a thin progress bar under the toolbar, green when reached; the subtitle shows `+written / goal words · m:ss` with a timer that counts only the time spent writing (30 s after the last change, a sleeping computer is not counted). While text is selected the subtitle shows the number of selected words
- Mac: pasting a web address over selected text makes a Markdown link `[text](address)`, as on Windows; brackets in the text and parentheses in the address are escaped, spaces at the edges of the selection stay outside (not in Fountain)
- Mac: the first start without a file opens a welcome document (as on Windows, with the Mac keys) instead of an empty one; Help ▸ Welcome Tour and the palette ("Open the welcome tour") open it again. It is untitled, so Save asks for a name
- Mac: the outline follows the Windows rules: it skips `#` lines inside ``` and ~~~ code blocks and the YAML front matter, reads setext headings (`===`, `---` under a line), lists the headings of plain-text files too, and puts Fountain scenes under the sections. The heading the cursor is in stays selected as you move, and choosing one puts it near the top of the view
- Mac: live Markdown, as on Windows: the marks of formatting (`#` with its space, `**`, `*`, `_`, `~~`, `` ` ``, `[`…`](address)`, image and autolink marks) are hidden away from the cursor and shown when the cursor or the selection touches the element; headings get their size wherever the cursor is, struck-through text is drawn struck through, image descriptions are in italics. Lists, quotes, code blocks, tables, rules and setext underlines are left alone; the file stays plain Markdown. Modus ▸ Live Markup and the palette ("Markup") turn it off
- Mac: View ▸ Preview (`⌥⌘P`, the eye button) cycles Edit → Split (live preview beside the text) → Preview (the page alone, opened where the cursor was); Esc in Preview goes back to editing with the cursor at the place being read. The button's tooltip names the current mode
- Mac: theme System (View ▸ Theme, the palette): Light or Dark following the macOS appearance, switching with it. The preview follows a theme change

### Changed
- Mac: print and Export as PDF print the text dark on white whatever the theme, with nothing faded by focus, across the page width and split into pages (the PDF was one long page in the editor's colours)
- Mac: the preview key is now `⌥⌘P` (`⇧⌘P` goes to the command palette)

### Fixed
- Mac: with the preview beside it, the writing column narrows to fit its pane instead of running past the edge
- Mac: clicking the Dock icon with no windows open makes a new document, also when the app was started with a file
- Mac: the build has no compiler warnings (menu actions use `#selector`)

## [1.5.2] - 2026-10-21

### Changed
- Windows: closing the window, Close file, New, Open and New file… with unsaved changes ask "Do you want to save the changes to …?" with Save, Don't Save and Cancel (it was only Discard / Keep Editing, with no way to save from the question). Save on an untitled document opens Save As; cancelling it keeps the document open

## [1.5.1] - 2026-10-21

### Added
- Windows: Close file (`Ctrl+W`, the ⋯ menu, the palette) closes the document but not the app, and an empty unsaved document shows a start screen: New file…, Open…, and the recent files. On the Mac `⌘W` already closes the window and the app stays; File ▸ New File… works with no window open

## [1.5.0] - 2026-10-21

### Added
- New File… (`⌘⇧N` on the Mac, `Ctrl+Shift+N` on Windows, File menu, the new-file button and the palette): a dialog of three steps that makes a file and opens it. Step 1 picks the format (plain text `.txt`, Markdown `.md` or rich text `.rtf`), step 2 what to start from (blank, note, to-do list, meeting notes), step 3 the name and the folder, with the final path shown before the file is made. A name that is taken becomes `name (2)`; forbidden characters are removed from names
- Windows: `.rtf` files open as Markdown and save back as RTF, as on the Mac: bold, italic, strikethrough, headings, lists, quotes, links and code survive; underline, colours, images, tables and other fonts do not, and the status line says so when such a file is opened. `.rtf` is also accepted by Open and by drag and drop


### Changed
- `⌘N` / `Ctrl+N` still makes an empty document; the hints (F1, ⌘?) list both
- Focus ▸ Paragraph now lights the whole paragraph, up to the blank lines, instead of one line; a heading and each list item (with the lines that continue it) are blocks of their own. Focus ▸ Sentence follows a sentence across the lines of a hard-wrapped paragraph. The toolbar tooltip says what each mode keeps lit
- The Vim button is the word "Vim" (Windows: no more doubled icon; Mac: instead of a bare keyboard)

## [1.4.0] - 2026-10-20

### Added
- Windows: live Markdown. The marks of formatting (`#`, `**`, `*`, `~~`, `` ` ``, `[`…`](address)`, image and autolink marks) are hidden away from the cursor and shown when it comes near, headings get their size; the file stays plain Markdown. Palette: "Markup" turns it off

## [1.3.0] - 2026-10-20

### Added
- Windows: command palette (`Ctrl+Shift+P`): every action by typing a few letters; a number offers "Word goal" and "Go to line"
- Windows: word goal with a progress bar under the toolbar and a session timer that counts only the time spent writing; the number of selected words replaces the word count while text is selected
- Windows: a welcome document on the first start (and from the palette)
- Windows: select text and paste a web address to get a Markdown link

### Changed
- Windows: the View switch (Edit → Split → Preview) moved from `Ctrl+Shift+P` to `Ctrl+Shift+V`; `Ctrl+Shift+P` now opens the command palette

## [1.2.0] - 2026-10-20

### Added
- Windows: recovery after a crash. Unsaved text is kept in storage while you write; at the next start FocusEdit offers to restore it
- Windows: the ⋯ button opens a menu with recent files, Export as HTML…, Print or save as PDF… (`Ctrl+P`) and Copy as HTML. The last document reopens at start
- Windows: outline of headings (`Ctrl+Shift+O`, the list button) with the current heading highlighted; Fountain scripts show scenes and sections
- Windows: theme "System" (now the default) follows the Windows light/dark setting and switches live
- Mac: autosave elsewhere every 60 seconds, so unsaved text survives a crash (the system offers it back at the next launch)

## [1.1.8] - 2026-10-20

### Fixed
- Mac: the preview pane scrolls together with the editor, both ways
- Windows: in Split view scrolling the preview now scrolls the editor too (it only worked the other way round); leaving Preview (`Esc`) puts the caret and the editor where you were reading

## [1.1.7] - 2026-10-20

### Changed
- Windows: only the NSIS `.exe` installer is built; the `.msi` is dropped because installing it on Windows 11 showed warning 1946 (the shortcut's AppUserModel.ID could not be set)

### Security
- Mac preview and HTML export: a link or image address could close its attribute and add an event handler. Quotes are now escaped, addresses are limited to web, mail and relative links (images: web, relative and data:), the preview page runs no scripts, and a clicked web link opens in the browser while every other navigation is cancelled

### Changed
- Mac: the Markdown preview (⇧⌘P, the eye button) is now a pane beside the text inside the window instead of a separate window; it updates while you type without jumping to the top, and links open in the browser

## [1.1.6] - 2026-10-20

### Changed
- Windows: the F1 hints panel has its own View section (`Ctrl+Shift+P`: Edit → Split → Preview)

## [1.1.5] - 2026-10-20

### Added
- Windows: Markdown preview. The View button (`Ctrl+Shift+P`) cycles Edit → Split (live preview next to the editor, scrolling together) → Preview (reading view; `Esc` returns to editing). Headings, emphasis, lists, task lists, quotes, code, tables and links; raw HTML is shown as text, links open in the browser (http/https only), images appear as their alt text
- Windows: drag a `.md`, `.markdown`, `.fountain` or `.txt` file onto the window to open it (asks before discarding unsaved changes; other file types are refused with a message)

## [1.1.4] - 2026-10-20

### Changed
- Windows: the app identifier is now `com.kurein.focusedit` instead of the `com.example…` placeholder (aimed at the MSI warning 1946 about the shortcut's AppUserModel.ID). The WebView profile moves with it, so settings (theme, Vim mode) start from defaults once

## [1.1.3] - 2026-10-20

### Added
- About: developer (Kurein M.N.) and a link to the GitHub page — in the Windows hints panel (F1) and in the Mac About panel (credits)

### Changed
- The Windows version now shares the macOS version number; `update_version.py` updates the Windows files too

## [1.1.2] - 2026-10-20

### Fixed
- Vim mode (Mac): `i` and `a` in Normal mode waited for a text object instead of entering Insert mode (the `where` clause of the `case` applied to `a` only); self-test added

### Added
- Windows port: the Vim learning mode (`windows/src/vim.ts`, `vim-cm.ts`) — a TypeScript port of VimEngine with the coach bar, block cursor, Russian-layout keys and tests (`windows/tests/vim.test.ts`)

## [1.1.1] - 2026-10-19

### Added
- Vim coach bar: an always-visible hint of how to reach the other modes, and an Exit Vim button
- `:novim` / `:vimoff` turn Vim mode off from the keyboard

### Changed
- VIM_GUIDE.md, START_HERE.md: how to turn Vim mode on, switch its modes and get back to the normal editor
- Windows port: vitest 5 (npm audit is clean)

## [1.1.0] - 2026-10-19
### Added
- Учебный Vim-режим (Modus ▸ Vim Mode, кнопка в тулбаре): Normal, Insert, Visual, Visual Line и командная строка; грамматика «оператор + движение» со счётчиками (`d c y > <` с `h j k l w b e W B E ge 0 ^ $ gg G { } f F t T ; , n N`), текстовые объекты (`iw aw ip ap i" a" i' a' i( a( i[ a[ i{ a{`), `x X D C Y s S r ~ J p P u Ctrl-r .`, поиск `/ ?` (smartcase), `:w :q :wq :x :q! :help :N`. Блочный курсор в Normal.
- Учебная панель под текстом: режим, набранные клавиши, пояснение каждой команды, подсказки (например, `5l` после пяти `l`); раздел Vim в шпаргалке ⌘?.
- Русская раскладка в Vim-режиме: команды по физической клавише (как `langmap` в NeoVim), аргументы `f`/`t`/`r` и поиск — как набраны.
- VIM_GUIDE.md — курс из семи уроков с упражнениями (`examples/vim-practice.md`) и переходом в NeoVim; 43 проверки Vim-режима в `--selftest`.

## [1.0.0] - 2026-10-19
### Added
- Экспериментальная Windows-версия в `windows/`: Tauri 2 + CodeMirror 6, логика перенесена из Swift — фокус-подсветка, печатная машинка, серая подсказка, автоскобки, продолжение списков, темы, файлы с сохранением кодировки и переводов строк. Установщики `.msi`/`.exe` собирает GitHub Actions. Описано в README, BUILD.md, START_HERE.md и `windows/BUILD.md`.
- RTF: `.rtf` открывается как Markdown и сохраняется обратно в RTF. Переносятся жирный, курсив, зачёркнутый, заголовки (по размеру), маркированные, нумерованные и вложенные списки, ссылки, моноширинный текст и абзацы с отступом; шрифты, цвета, подчёркивание, картинки и таблицы — нет, и при открытии такого файла появляется предупреждение.
- FocusEdit ▸ Make Default Editor for .txt and .rtf, `FocusEdit --make-default` и `./install.sh --make-default` — FocusEdit открывает `.txt` и `.rtf` по двойному щелчку. Назначается только копия из /Applications.
- `.rtf` в библиотеке и при перетаскивании файлов в окно; проверки RTF ↔ Markdown в `--selftest`.

### Fixed
- В «Открыть с помощью» и Spotlight рядом с установленной FocusEdit появлялись рабочие сборки с тем же именем (`.build/`, тестовая сборка Windows-порта): `install.sh` снимает их с регистрации в Launch Services.

## [0.3.3] - 2026-10-19
### Changed
- Убраны клавиши ⌘0 / ⌘1 / ⌘2 у режимов подсветки — они конфликтовали с пользовательскими сочетаниями. Режимы переключает кнопка-прицел в тулбаре и меню Modus ▸ Focus Highlighting; свою клавишу можно назначить в Системных настройках (START_HERE.md).

## [0.3.2] - 2026-10-19
### Added
- `package.sh` собирает универсальный Release (Apple Silicon и Intel) и DMG `.build/dist/FocusEdit-X.Y.Z.dmg` со ссылкой на «Программы», проверяет подпись и DMG; `--no-dmg` — только приложение, `--open` — открыть DMG.
- `install.sh` ставит DMG в `/Applications`: прежняя копия уходит в Корзину, приложение регистрируется в Launch Services, Dock перезапускается.
- START_HERE.md — как работать в приложении: режимы фокуса, подсказки при наборе, Markdown, CriticMarkup, Fountain, навигация, клавиши, частые проблемы.

### Fixed
- После Save As с другим расширением (например, Untitled → `notes.md`) подсветка, продолжение списков, outline и превью переключаются сразу, без переоткрытия файла.
- Документ из шаблона Markdown или Fountain при сохранении предлагает `.md` / `.fountain`, а не `.txt`.

## [0.3.1] - 2026-10-19
### Added
- Современная оболочка окна: unified toolbar с SF Symbols (Liquid Glass на macOS 26) — библиотека, фокус, typewriter, звук, тема, превью, подсказки, outline; включённый режим подсвечивается акцентным цветом; панель настраивается (View ▸ Customize Toolbar…).
- Подсказки: tooltip с горячей клавишей у каждой кнопки, поповер-шпаргалка Help ▸ FocusEdit Hints (⌘?) под тип документа, плейсхолдер в пустом документе.
- Автодополнение: серое продолжение слова из слов документа и системного словаря (русский и английский); Tab или → — принять, Esc — убрать, ⌥Esc — полный список. Для Fountain — `INT./EXT.` и имена персонажей.
- Автозакрытие скобок и кавычек с оборачиванием выделения; продолжение списков, задач `- [ ]` и цитат по Return (Markdown).
- Полноэкранный режим без отвлечений: тулбар и меню прячутся. Меню Window и Help.
- `--selftest` проверяет дополнение и правку текста; `--snapshot out.png` снимает окно без разрешения на запись экрана (окно невидимо и не забирает фокус; `--theme`, `--content`).
- README.md на английском со скриншотами; `update_version.py` синхронизирует и строку версии в README.

### Changed
- Outline — инспектор справа (macOS 14+); счётчик слов перенесён в подзаголовок окна.
- Действия редактора работают и когда фокус в библиотеке или outline.

### Fixed
- Документ, начинающийся с заголовка, целиком становился жирным: базовый шрифт брался из первого символа.
- `package.sh` подписывает весь бандл ad-hoc и проверяет подпись; раньше был подписан только бинарь, без идентификатора и без печати Info.plist.

## [0.3] - 2026-10-19
### Added
- M6: подсветка CriticMarkup и команды Accept/Reject; меню Edit ▸ Format (Markdown) и CriticMarkup.
- Шаблоны документов (File ▸ New From Template: Markdown, Fountain).
- Печать и экспорт в PDF; экспорт и копирование в HTML.
- Редактор пользовательских тем (View ▸ Theme ▸ Edit Themes…), сохранение в UserDefaults.
- Иконка приложения, рисуемая кодом (`IconFactory`, `--makeicon`).

## [0.2] - 2026-10-18
### Added
- M4: сайдбар-библиотека (папка документов), outline по заголовкам, статистика, Find & Replace.
- M5: живое HTML-превью в WKWebView, экспорт в HTML.
- M2/M3: переход на NSDocument (.txt/.md/.fountain), инкрементальная подсветка Markdown и Fountain.

## [0.1] - 2026-10-18
### Added
- M0/M1: каркас редактора на AppKit + TextKit 1, фокус-колонка, typewriter-scrolling,
  focus-highlighting с плавным fade, темы/размеры/шрифты, звуки печатной машинки, персист настроек.
