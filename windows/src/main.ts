// FocusEdit for Windows (experimental) — app shell: document lifecycle,
// toolbar, keyboard shortcuts, title and word count.

import "./styles.css";
import type { Text } from "@codemirror/state";
import { EditorView } from "@codemirror/view";
import { type DocKind, kindForPath } from "./completion";
import { clearDraft, loadDraft, saveDraft } from "./draft";
import { Editor, type LineSeparator, wrapWith } from "./editor";
import { copyAsHtml, htmlDocument, printMarkdown, titleOf } from "./export";
import { appendAbout, hintKeys, renderHints } from "./hints";
import { copyableFence, renderMarkdown } from "./markdown-html";
import { diagramFileMarkdown, drawStatic, loadedDiagrams, onDiagramMessage, refreshDiagrams } from "./diagrams";
import { DiagramCommands, directions, layouts, looks, themes as diagramThemes } from "./diagram-commands";
import * as Mermaid from "./mermaid-edit";
import { BoardLayer, boardName } from "./board";
import { colorsOf } from "./diagrams";
import { closeMenu, type MenuItem, showMenu } from "./menu";
import { fileContents, fileName, freeName, isoDate, joinPath, startingText } from "./newfile";
import { type Command, filterCommands, loadRecentCommands, Palette, recentFirst } from "./palette";
import { extractHeadings, OutlinePanel } from "./outline";
import { describeLost } from "./rtf";
import { type Appearance, clampShare, DEFAULT_SHARE, loadAppearance, saveAppearance } from "./appearance";
import { addRecent, folderOf, loadRecent, removeRecent, saveRecent } from "./recent";
import { countWords, formatDuration, Session } from "./session";
import type { VimAction } from "./vim";
import { markWelcomed, wasWelcomed, welcomeText } from "./welcome";
import { NewFileWizard } from "./wizard";
import * as platform from "./platform";
import {
  columnWidth,
  fontStack,
  fonts,
  focusModes,
  lineHeight,
  lineSpacings,
  loadSettings,
  next,
  saveSettings,
  sizes,
  type ThemeName,
  themeNames,
} from "./settings";
import { applyPreviewTheme, applyTheme } from "./themes";

const PROJECT_URL = "https://github.com/maximkurein/FocusEdit";

const settings = loadSettings();
const mod = platform.modKey;

interface DocState {
  path: string | null;
  name: string;
  kind: DocKind;
  dirty: boolean;
  bom: boolean;
}

// Edit → Split (editor and live preview side by side) → Preview (reading view).
type ViewMode = "edit" | "split" | "preview";
const viewModes: ViewMode[] = ["edit", "split", "preview"];
let view: ViewMode = "edit";
let share = DEFAULT_SHARE;

const doc: DocState = { path: null, name: "Untitled", kind: "plain", dirty: false, bom: false };

const $ = <T extends HTMLElement>(id: string) => document.getElementById(id) as T;
const nameEl = $("doc-name");
const statsEl = $("doc-stats");
const hintsEl = $("hints");

let cursorLine = 1;
let wordCount = 0;
let selectedWords = 0;
let notice = "";
const session = new Session();

const editor: Editor = new Editor($("editor"), {
  settings,
  hintsKey: platform.isMac ? "⌘?" : "F1",
  commandsKey: `${mod}Shift+P`,
  onChange: (text) => {
    if (!doc.dirty) {
      doc.dirty = true;
      updateTitle();
    }
    updateStats(text);
    session.note(wordCount);
    schedulePreview();
    scheduleDraft();
    scheduleOutline();
  },
  onCursor: (line, words) => {
    cursorLine = line;
    if (settings.outline) outline.setCursor(line);
    scheduleDiagramCursor();
    if (words !== selectedWords) {
      selectedWords = words;
      renderStats();
    }
  },
  vim: { coach: $("vim-coach"), perform: (action) => void performVim(action) },
  diagramWords: (state, prefix, linePrefix): string[] | null => diagrams.completions(state, prefix, linePrefix),
});

// ---------------------------------------------------------------- appearance

function applyAppearance(): void {
  applyTheme(settings.theme);
  applyPreviewTheme(settings.previewTheme);
  const root = document.documentElement.style;
  root.setProperty("--column", `${columnWidth[settings.size]}px`);
  root.setProperty("--editor-font", fontStack[settings.font]);
  root.setProperty("--mono-font", fontStack.monospace);
  root.setProperty("--font-size", `${settings.fontSize}px`);
  root.setProperty("--line-height", String(lineHeight[settings.lineSpacing]));
  document.body.classList.toggle("text-left", settings.textAtLeft);

  const focusLabel = { off: "Off", sentence: "Sentence", paragraph: "Paragraph" }[settings.focusMode];
  $("focus-label").textContent = focusLabel;
  $("btn-focus").classList.toggle("on", settings.focusMode !== "off");
  $("btn-focus").title = `Focus highlighting: ${{ off: "off", sentence: "the sentence you are writing", paragraph: "the paragraph you are writing, up to the blank line" }[settings.focusMode]} — click to change`;
  $("btn-typewriter").classList.toggle("on", settings.typewriter);
  $("btn-vim").classList.toggle("on", settings.vim);
  $("btn-vim").title = settings.vim ? "Vim mode is on — click (or :novim) to turn it off" : "Vim mode: learn Vim as you write";
  $("btn-theme").title = settings.previewTheme === "Same"
    ? `Theme: ${settings.theme} — the preview follows the editor. Click to choose the editor's and the preview's theme`
    : `Theme: ${settings.theme}, preview: ${settings.previewTheme} — click to change`;
  $("outline").hidden = !settings.outline;
  $("btn-outline").classList.toggle("on", settings.outline);
  if (settings.outline) refreshOutline();
  if (view !== "edit") void refreshDiagrams(previewEl);
  board.setTheme(colorsOf($("editor")).dark);
  $("btn-size").title = `Column width: ${settings.size} — click to change`;
  $("btn-font").title = `Font: ${settings.font} — click to change`;
}

function changeSettings(update: () => void): void {
  update();
  saveSettings(settings);
  applyAppearance();
  editor.applySettings();
  editor.setVim(settings.vim);
}

// ------------------------------------------------------------------- title

/** The start screen over an empty, unsaved document: new file, open, or a recent file. */
function updateStart(): void {
  const start = $("start");
  const show = doc.path === null && !doc.dirty && editor.text === "";
  start.hidden = !show;
  if (!show) return;
  const panel = document.createElement("div");
  panel.className = "start-panel";
  const title = Object.assign(document.createElement("h2"), { className: "start-title", textContent: "Start" });
  const hint = Object.assign(document.createElement("p"), { className: "start-hint", textContent: "Make a file, open one, or just start typing." });
  const action = (label: string, key: string, run: () => void, primary = false) => {
    const button = Object.assign(document.createElement("button"), { type: "button", className: "start-button" + (primary ? " primary" : "") });
    button.append(Object.assign(document.createElement("span"), { textContent: label }), Object.assign(document.createElement("span"), { className: "start-key", textContent: key }));
    button.addEventListener("click", run);
    return button;
  };
  panel.append(title, hint, action("New file…", `${mod}Shift+N`, () => void newFile(), true), action("Open…", `${mod}O`, () => void openDocument()), action("All commands…", `${mod}Shift+P`, openPalette));
  const recent = platform.isTauri ? loadRecent().slice(0, 5) : [];
  if (recent.length > 0) {
    panel.append(Object.assign(document.createElement("div"), { className: "start-recent", textContent: "Recent" }));
    for (const file of recent) {
      const row = Object.assign(document.createElement("button"), { type: "button", className: "start-file" });
      row.append(Object.assign(document.createElement("span"), { textContent: file.name }), Object.assign(document.createElement("small"), { textContent: folderOf(file.path) }));
      row.addEventListener("click", () => void openRecent(file.path));
      panel.append(row);
    }
  }
  start.replaceChildren(panel);
}

function updateTitle(): void {
  updateStart();
  nameEl.textContent = (doc.dirty ? "• " : "") + doc.name;
  void platform.setWindowTitle(`${doc.dirty ? "• " : ""}${doc.name} — FocusEdit`);
  (window as unknown as { focusEditDirty: boolean }).focusEditDirty = doc.dirty;
}

function updateStats(text: Text): void {
  wordCount = countWords(text.toString());
  renderStats();
}

const plural = (n: number) => `${n} word${n === 1 ? "" : "s"}`;

/** The line under the title: a notice, the selection, the session goal, or the document's size. */
function renderStats(): void {
  const goal = settings.goal;
  const bar = $("goal-bar");
  bar.hidden = goal <= 0;
  if (goal > 0) {
    const progress = session.progress(goal);
    $("goal-fill").style.width = `${Math.round(progress * 100)}%`;
    bar.classList.toggle("done", progress >= 1);
  }
  if (notice) statsEl.textContent = notice;
  else if (selectedWords > 0) statsEl.textContent = `${plural(selectedWords)} selected`;
  else if (goal > 0) statsEl.textContent = `+${session.written} / ${goal} words · ${formatDuration(session.activeMs)}${session.progress(goal) >= 1 ? " · goal reached" : ""}`;
  else statsEl.textContent = wordCount === 0 ? "" : `${plural(wordCount)} · ${Math.max(1, Math.ceil(wordCount / 200))} min read`;
}

// The session timer counts the seconds spent writing; the line is redrawn while a goal is set.
window.setInterval(() => {
  session.tick();
  if (settings.goal > 0) renderStats();
}, 1000);

function setGoal(words: number): void {
  changeSettings(() => (settings.goal = words));
  session.reset(wordCount); // count from now
  renderStats();
}

// --------------------------------------------------------------- documents

const EXTENSION: Record<DocKind, string> = { markdown: ".md", fountain: ".fountain", plain: ".txt", mermaid: ".mmd" };

function load(text: string, path: string | null, name: string, keepDraft = false): void {
  const bom = text.startsWith("﻿");
  const body = bom ? text.slice(1) : text;
  const separator: LineSeparator = body.includes("\r\n") ? "\r\n" : "\n";
  Object.assign(doc, { path, name, kind: kindForPath(path ?? name), dirty: false, bom });
  editor.load(body, doc.kind, separator);
  updateTitle();
  updateStats(editor.view.state.doc);
  session.reset(wordCount);
  renderHelp();
  if (path) restoreAppearance(path);
  applyView();
  refreshOutline(1);
  if (!keepDraft) dropDraft();
  if (path) remember(path, name);
  editor.focusEditor();
}

/**
 * Before something replaces the document: with unsaved changes, ask Save / Don't Save / Cancel.
 * True when it is fine to go on (saved, or thrown away on purpose).
 */
async function canDiscard(): Promise<boolean> {
  if (!doc.dirty) return true;
  const choice = await platform.confirmClose(doc.name);
  if (choice === "cancel") return false;
  if (choice === "save") {
    await save();
    return !doc.dirty; // a cancelled Save As or a failed write keeps the document open
  }
  return true;
}

/** Close the file but not the app: back to an empty document and the start screen. */
async function closeDocument(): Promise<void> {
  if (!(await canDiscard())) return;
  load("", null, "Untitled");
}

async function newDocument(): Promise<void> {
  if (await canDiscard()) load("", null, "Untitled");
}

/** The three-step dialog, then the file on disk: format, template, name and folder. */
async function newFile(): Promise<void> {
  if (wizard.isOpen || !(await canDiscard())) return;
  const result = await wizard.ask({
    date: isoDate(),
    folder: await platform.defaultFolder(),
    chooseFolder: () => platform.chooseFolder(),
  });
  if (!result) return;
  const text = startingText(result.template, result.format, result.name, isoDate());
  const wanted = fileName(result.name, result.format);
  if (result.folder === null) {
    // No folders in a browser: the file is downloaded and the editor starts from it.
    platform.download(wanted, fileContents(result.format, text));
    load(text, null, wanted);
    editor.goToLine(Number.MAX_SAFE_INTEGER);
    return;
  }
  const folder = result.folder;
  const name = await freeName(wanted, (candidate) => platform.fileExists(joinPath(folder, candidate)));
  const path = joinPath(folder, name);
  if (!(await platform.writeFile(path, fileContents(result.format, text)))) return;
  load(text, path, name);
  remember(path, name);
  editor.goToLine(Number.MAX_SAFE_INTEGER); // ready to write under the template
  notify(`Created ${name}`);
}

async function openDocument(): Promise<void> {
  const file = await platform.openFile();
  if (file) await openDropped(file);
}

/** A file dropped on the window: ask before discarding unsaved changes, then open it.
 *  A board opens over the text, which stays as it is. */
async function openDropped(file: platform.OpenedFile): Promise<void> {
  if (platform.isBoard(file.name)) {
    if (await board.open(file.text, file.path, file.name)) {
      if (file.path) remember(file.path, file.name);
    }
    return;
  }
  if ((await board.close()) === false) return;
  if (await canDiscard()) loadFile(file);
}

async function openPath(path: string): Promise<void> {
  try {
    const file = await platform.readFile(path);
    await openDropped(file);
  } catch (error) {
    await platform.showError(`Could not open ${platform.baseName(path)}: ${String(error)}`);
  }
}

/** Show a file that was just read; an .rtf file may have formatting that Markdown cannot keep. */
function loadFile(file: platform.OpenedFile): void {
  load(file.text, file.path, file.name);
  if (file.lost?.length) notify(`Saving this RTF file drops its ${describeLost(file.lost)}`, 8000);
}

function contents(): string {
  return (doc.bom ? "﻿" : "") + editor.text;
}

async function save(): Promise<void> {
  if (!doc.path) return saveAs();
  if (await platform.writeFile(doc.path, contents())) markSaved();
}

async function saveAs(): Promise<void> {
  const suggested = /\.[^.]+$/.test(doc.name) ? doc.name : doc.name + EXTENSION[doc.kind];
  const path = await platform.chooseSavePath(suggested, contents());
  if (path === null) {
    if (!platform.isTauri) markSaved(); // browser fallback downloaded the file
    return;
  }
  if (!(await platform.writeFile(path, contents()))) return;
  doc.path = path;
  rememberAppearance();
  doc.name = platform.baseName(path);
  // Untitled → notes.md switches highlighting and list continuation at once.
  doc.kind = kindForPath(path);
  editor.setKind(doc.kind);
  renderHelp();
  applyView();
  remember(path, doc.name);
  markSaved();
  refreshOutline();
}

function markSaved(): void {
  doc.dirty = false;
  dropDraft();
  updateTitle();
}

// ------------------------------------------------- crash recovery, recent files

let draftTimer = 0;

/** Keep a copy of the unsaved text, so a crash or power cut doesn't lose it. */
function flushDraft(): void {
  window.clearTimeout(draftTimer);
  if (doc.dirty) saveDraft({ path: doc.path, name: doc.name, text: contents(), savedAt: Date.now() });
}

function scheduleDraft(): void {
  window.clearTimeout(draftTimer);
  draftTimer = window.setTimeout(flushDraft, 1500);
}

function dropDraft(): void {
  window.clearTimeout(draftTimer);
  clearDraft();
}

function remember(path: string, name: string): void {
  if (platform.isTauri) addRecent({ path, name });
}

async function openRecent(path: string): Promise<void> {
  try {
    const file = await platform.readFile(path);
    await openDropped(file);
  } catch {
    removeRecent(path);
    await platform.showError(`Could not open ${platform.baseName(path)}. It was moved or deleted, so it was removed from the recent list.`);
  }
}

// ----------------------------------------------------------------- outline

const diagrams: DiagramCommands = new DiagramCommands({ editor, kind: () => doc.kind, notify: (m) => notify(m, 4000) });

// Excalidraw boards, over the text.
const board = new BoardLayer($("board"), {
  notify: (m) => notify(m),
  dark: () => colorsOf($("editor")).dark,
  closed: () => editor.focusEditor(),
});

/** Open in Excalidraw: the diagram under the cursor as a drawing to move by hand. */
function openDiagramInExcalidraw(source = diagrams.currentSource()): void {
  if (source === null) {
    notify("Put the cursor in a Mermaid diagram first", 4000);
    return;
  }
  void board.openMermaid(source, boardName(doc.name));
}
onDiagramMessage("openBoard", (m: { source: string }) => openDiagramInExcalidraw(m.source));

const outline = new OutlinePanel($("outline"), (line) => editor.goToLine(line), {
  pick: (line) => editor.goToLine(line),
  insert: (element) => {
    diagrams.insertElement(element);
    editor.focusEditor();
  },
  template: (i) => {
    diagrams.insertTemplate(i);
    editor.focusEditor();
  },
  shape: (i) => diagrams.setShape(i),
  color: (i) => diagrams.setColor(i),
  arrow: (i) => diagrams.setArrow(i),
  templates: Mermaid.templates.map((t) => t.title),
  shapes: Mermaid.shapes.map((s) => s.title),
  colors: Mermaid.colors.map((c) => c.title),
  arrows: Mermaid.arrows.map((a) => a.title),
});
let outlineTimer = 0;

/** What the Diagrams tab shows (null where there can be no diagrams). */
function diagramTab() {
  if (!diagrams.allowed) return null;
  const text = editor.text;
  const list = Mermaid.diagrams(text, doc.kind);
  const here = diagrams.currentRange();
  return {
    items: list.map((d) => ({ title: d.title, line: d.line })),
    current: here ? list.findIndex((d) => d.body.from === here.from) : -1,
    only: doc.kind === "mermaid",
    properties: diagrams.properties(),
  };
}

function refreshOutline(line = cursorLine): void {
  if (!settings.outline) return;
  window.clearTimeout(outlineTimer);
  outline.update(extractHeadings(editor.text, doc.kind), line, diagramTab());
}

/** The cursor moved: the Diagrams tab's selection and Properties, the block outlined in the picture. */
let diagramCursorTimer = 0;
function scheduleDiagramCursor(): void {
  window.clearTimeout(diagramCursorTimer);
  diagramCursorTimer = window.setTimeout(() => {
    if (settings.outline && outline.showing === "diagrams") refreshOutline();
    if (view === "split") {
      const at = diagrams.cursorBlock();
      loadedDiagrams()?.highlight(at?.source ?? "", at?.id ?? null);
    }
  }, 120);
}

/** Show the Diagrams tab of the outline. */
function showDiagramList(): void {
  outline.tab = "diagrams";
  if (!settings.outline) actions["btn-outline"]();
  else refreshOutline();
}

// ------------------------------------------------------------ diagram menu

/** The Diagram button: templates, Block / Arrow / Group, and the look of the diagram under the cursor. */
function openDiagramMenu(): void {
  if (closeMenu()) return;
  const mark = (on: boolean) => (on ? "✓" : "");
  const run = (f: () => void) => () => {
    f();
    editor.focusEditor();
  };
  const now = diagrams.current();
  const items: MenuItem[] = [{ label: "Insert Template", heading: true }];
  Mermaid.templates.forEach((t, i) => items.push({ label: t.title, run: run(() => diagrams.insertTemplate(i)) }));
  items.push({ label: "", separator: true }, { label: "Insert", heading: true });
  for (const [element, label] of [["block", "Block"], ["arrow", "Arrow"], ["group", "Group"]] as const) {
    items.push({ label, disabled: !now, run: run(() => diagrams.insertElement(element)) });
  }
  items.push({ label: "Show Diagram List", run: showDiagramList });
  items.push({ label: "", separator: true }, { label: "Excalidraw", heading: true });
  items.push({ label: "Open in Excalidraw", disabled: !now, run: () => openDiagramInExcalidraw() });
  items.push({ label: "New Excalidraw Board", run: () => void board.open() });
  if (now) {
    if (now.direction !== null) {
      items.push({ label: "", separator: true }, { label: "Direction", heading: true });
      for (const d of directions) items.push({ label: d.title, detail: mark(now.direction === d.value), run: run(() => diagrams.setDirection(d.value)) });
    }
    items.push({ label: "", separator: true }, { label: "Look", heading: true });
    for (const l of looks) items.push({ label: l.title, detail: mark((now.look ?? null) === l.value || (l.value === null && now.look === "classic")), run: run(() => diagrams.setConfig("look", l.value)) });
    items.push({ label: "", separator: true }, { label: "Layout", heading: true });
    for (const l of layouts) items.push({ label: l.title, detail: mark((now.layout ?? null) === l.value), run: run(() => diagrams.setConfig("layout", l.value)) });
    items.push({ label: "", separator: true }, { label: "Diagram Theme", heading: true });
    for (const t of diagramThemes) items.push({ label: t.title, detail: mark((now.theme ?? null) === t.value), run: run(() => diagrams.setConfig("theme", t.value)) });
  } else {
    items.push({ label: "", separator: true }, { label: "Put the cursor in a diagram to change it", disabled: true });
  }
  showMenu($("btn-diagram"), items);
}

/** Palette commands for diagrams. */
function diagramCommands(): Command[] {
  const boardCommand: Command = { title: "New Excalidraw Board", keywords: "draw sketch whiteboard excalidraw", run: () => void board.open() };
  if (!diagrams.allowed) return [boardCommand];
  const list: Command[] = [boardCommand];
  list.push(...Mermaid.templates.map((t, i) => ({
    title: `Diagram: Insert ${t.title}`,
    keywords: "mermaid template chart",
    run: () => diagrams.insertTemplate(i),
  })));
  list.push({ title: "Diagram: Show Diagram List", keywords: "mermaid outline sidebar", run: showDiagramList });
  const now = diagrams.current();
  if (!now) return list;
  list.push({ title: "Diagram: Open in Excalidraw", keywords: "mermaid draw board sketch hand drawn", run: () => openDiagramInExcalidraw() });
  for (const [element, label] of [["block", "Block"], ["arrow", "Arrow"], ["group", "Group"]] as const) {
    list.push({ title: `Diagram: Insert ${label}`, keywords: "mermaid add node edge subgraph", run: () => diagrams.insertElement(element) });
  }
  if (now.direction !== null) {
    for (const d of directions) list.push({ title: `Diagram Direction: ${d.title}`, keywords: "mermaid flowchart " + d.value, run: () => diagrams.setDirection(d.value) });
  }
  for (const l of looks) list.push({ title: `Diagram Look: ${l.title}`, keywords: "mermaid sketch hand drawn", run: () => diagrams.setConfig("look", l.value) });
  for (const l of layouts) list.push({ title: `Diagram Layout: ${l.title}`, keywords: "mermaid elk dagre", run: () => diagrams.setConfig("layout", l.value) });
  for (const t of diagramThemes) list.push({ title: `Diagram Theme: ${t.title}`, keywords: "mermaid colours colors", run: () => diagrams.setConfig("theme", t.value) });
  const p = diagrams.properties();
  if (p?.block) {
    Mermaid.shapes.forEach((sh, i) => list.push({ title: `Block Shape: ${sh.title}`, keywords: "mermaid node " + p.block, run: () => diagrams.setShape(i) }));
    list.push({ title: "Block Color: None", keywords: "mermaid fill style", run: () => diagrams.setColor(null) });
    Mermaid.colors.forEach((c, i) => list.push({ title: `Block Color: ${c.title}`, keywords: "mermaid fill style", run: () => diagrams.setColor(i) }));
  }
  if (p?.arrow !== null && p?.arrow !== undefined) {
    Mermaid.arrows.forEach((a, i) => list.push({ title: `Arrow: ${a.title.replace(/\s+/g, " ")}`, keywords: "mermaid link edge", run: () => diagrams.setArrow(i) }));
  }
  return list;
}

// Messages from the picture in the preview.
onDiagramMessage("diagramNode", (m: { source: string; id: string; label: string }) => {
  if (view === "split") diagrams.reveal(m.source, m.id, m.label ?? "");
});
onDiagramMessage("diagramError", (m: { source: string; line: number | null }) => diagrams.markError(m.source, m.line));
onDiagramMessage("diagramRename", (m: { source: string; id: string; text: string }) => diagrams.rename(m.source, m.id, m.text));
onDiagramMessage("diagramConnect", (m: { source: string; from: string; to: string }) => diagrams.connect(m.source, m.from, m.to));
onDiagramMessage("diagramNodeAction", (m: { source: string; id: string; action: string }) => {
  diagrams.nodeAction(m.source, m.id, m.action);
  if (m.action === "next") editor.focusEditor();
});

function scheduleOutline(): void {
  if (!settings.outline) return;
  window.clearTimeout(outlineTimer);
  outlineTimer = window.setTimeout(() => refreshOutline(), 250);
}

// ------------------------------------------------------- file menu, export

/** A short message in place of the word count. */
function notify(message: string, ms = 2500): void {
  notice = message;
  renderStats();
  window.setTimeout(() => {
    notice = "";
    renderStats();
  }, ms);
}

async function exportHtml(): Promise<void> {
  const html = htmlDocument(editor.text, titleOf(doc.name));
  const path = await platform.chooseSavePath(`${titleOf(doc.name)}.html`, html, platform.HTML_FILTERS);
  if (path !== null && (await platform.writeFile(path, html))) notify("Exported as HTML");
}

async function copyHtml(): Promise<void> {
  notify((await copyAsHtml(editor.text)) ? "Copied as HTML" : "Could not copy");
}

function printDocument(): void {
  void printMarkdown($("print-root"), previewText(), drawStatic);
}

/** The theme button, as on the Mac: the editor's theme, then the preview's own ("Same" follows the editor). */
function openThemeMenu(): void {
  if (closeMenu()) return;
  const mark = (on: boolean) => (on ? "✓" : "");
  const items: MenuItem[] = [{ label: "Editor", heading: true }];
  for (const theme of themeNames) {
    items.push({ label: theme, detail: mark(settings.theme === theme), run: () => changeSettings(() => (settings.theme = theme)) });
  }
  items.push({ label: "", separator: true }, { label: "Preview", heading: true });
  const choices: (ThemeName | "Same")[] = ["Same", ...themeNames];
  for (const choice of choices) {
    items.push({
      label: choice === "Same" ? "Same as editor" : choice,
      detail: mark(settings.previewTheme === choice),
      run: () => changeSettings(() => (settings.previewTheme = choice)),
    });
  }
  showMenu($("btn-theme"), items);
}

function openFileMenu(): void {
  if (closeMenu()) return; // the click that closes it must not open it again
  const items: MenuItem[] = [
    { label: "New", heading: true },
    { label: "New file…", detail: `${mod}Shift+N`, run: () => void newFile() },
    { label: "New document", detail: `${mod}N`, run: () => void newDocument() },
    { label: "Close file", detail: `${mod}W`, run: () => void closeDocument() },
    { label: "Save as…", detail: `${mod}Shift+S`, run: () => void saveAs() },
    { label: "", separator: true },
  ];
  if (platform.isTauri) {
    const recent = loadRecent();
    items.push({ label: "Recent files", heading: true });
    if (recent.length === 0) items.push({ label: "No recent files", disabled: true });
    for (const file of recent) {
      items.push({ label: file.name, detail: folderOf(file.path), run: () => void openRecent(file.path) });
    }
    if (recent.length > 0) items.push({ label: "Clear the list", run: () => saveRecent([]) });
    items.push({ label: "", separator: true });
  }
  items.push(
    { label: "Export", heading: true },
    { label: "Export as HTML…", run: () => void exportHtml() },
    { label: "Print or save as PDF…", detail: `${mod}P`, run: printDocument },
    { label: "Copy as HTML", run: () => void copyHtml() },
  );
  showMenu($("btn-file"), items);
}

// ------------------------------------------------------------------- hints

function renderHelp(): void {
  renderHints(hintsEl, doc.kind, hintKeys(platform.isMac));
  appendAbout(
    hintsEl,
    __APP_VERSION__,
    () => void platform.openUrl(PROJECT_URL),
    () => void platform.openUrl(`${PROJECT_URL}#support`),
  );
}

function toggleHints(show = hintsEl.hidden): void {
  hintsEl.hidden = !show;
  $("btn-hints").classList.toggle("on", show);
  if (!show) editor.focusEditor();
}

// ----------------------------------------------------------------- preview

const previewEl = $("preview");
const viewButtons = [...document.querySelectorAll<HTMLButtonElement>("[data-view]")];
let previewTimer = 0;

/** Fountain scripts are not Markdown; everything else can be previewed. */
const previewable = () => doc.kind !== "fountain";

/** What the preview shows: the Markdown, or a diagram file as one ```mermaid block. */
const previewText = () => (doc.kind === "mermaid" ? diagramFileMarkdown(editor.text) : editor.text);

function renderPreview(): void {
  previewEl.innerHTML = renderMarkdown(previewText());
  for (const pre of previewEl.querySelectorAll("pre:not(.raw)")) {
    if (!pre.querySelector("code.language-mermaid")) (pre as HTMLElement).title = "Click to copy";
  }
  void refreshDiagrams(previewEl);
}

// ---------------------------------------------------------------- diagrams

/** The full size view (or a rename field) is open: Esc closes it, not the preview. */
let diagramOpen = false;
onDiagramMessage("diagramView", (open) => (diagramOpen = open === true));
onDiagramMessage("copyDiagram", (message: { type: string; data: string }) => {
  if (message.type === "png") {
    const bytes = Uint8Array.from(atob(message.data), (c) => c.charCodeAt(0));
    const item = new ClipboardItem({ "image/png": new Blob([bytes], { type: "image/png" }) });
    void navigator.clipboard.write([item]).catch(() => notify("Could not copy the picture"));
  } else {
    void navigator.clipboard.writeText(message.data);
  }
});

function schedulePreview(): void {
  if (view === "edit") return;
  window.clearTimeout(previewTimer);
  previewTimer = window.setTimeout(renderPreview, 120);
}

// In Split view scrolling either pane scrolls the other. The pane that was just
// moved by code ignores the scroll event that causes, or the two would chase each other.
const quiet = { editor: 0, preview: 0 };
const hold = (pane: keyof typeof quiet) => void (quiet[pane] = performance.now() + 100);
const maxScroll = (el: HTMLElement) => Math.max(0, el.scrollHeight - el.clientHeight);
const scrollRatio = (el: HTMLElement) => (maxScroll(el) > 0 ? el.scrollTop / maxScroll(el) : 0);

/** Put the preview at the same relative place as the editor (or its cursor). */
function syncPreviewScroll(fromCursor = false): void {
  if (view === "edit") return;
  const state = editor.view.state;
  const ratio = fromCursor
    ? (state.doc.lineAt(state.selection.main.head).number - 1) / Math.max(1, state.doc.lines - 1)
    : scrollRatio(editor.view.scrollDOM);
  hold("preview");
  previewEl.scrollTop = ratio * maxScroll(previewEl);
}

/** Put the editor at the same relative place as the preview. */
function syncEditorScroll(): void {
  const scroller = editor.view.scrollDOM;
  hold("editor");
  scroller.scrollTop = scrollRatio(previewEl) * maxScroll(scroller);
}

/** After reading in the preview: continue editing where the reading stopped. */
function moveCaretTo(ratio: number): void {
  const doc = editor.view.state.doc;
  const line = doc.line(1 + Math.round(ratio * (doc.lines - 1)));
  editor.view.dispatch({
    selection: { anchor: line.from },
    effects: EditorView.scrollIntoView(line.from, { y: "center" }),
  });
}

/** Remember this file's view, outline and pane split for the next time it opens. */
function rememberAppearance(): void {
  if (doc.path) saveAppearance(doc.path, { view, outline: settings.outline, share });
}

function setShare(value: number, persist = true): void {
  share = clampShare(value);
  document.documentElement.style.setProperty("--share", String(share));
  if (persist) rememberAppearance();
}

/** A file that was opened before comes back as it was left; a new one starts in Edit with equal panes. */
function restoreAppearance(path: string): void {
  const look: Appearance = loadAppearance(path) ?? {
    view: kindForPath(path) === "mermaid" ? "split" : "edit", // a diagram file shows its picture
    outline: settings.outline,
    share: DEFAULT_SHARE,
  };
  view = look.view;
  setShare(look.share, false);
  if (settings.outline !== look.outline) {
    settings.outline = look.outline;
    saveSettings(settings);
    applyAppearance();
  }
}

function applyView(): void {
  if (!previewable()) view = "edit";
  document.body.dataset.view = view;
  $("splitter").hidden = view !== "split";
  previewEl.hidden = view === "edit";
  for (const button of viewButtons) {
    button.classList.toggle("on", button.dataset.view === view);
    button.disabled = button.dataset.view !== "edit" && !previewable();
  }
  if (view !== "edit") renderPreview();
}

function setView(mode: ViewMode): void {
  if (mode !== "edit" && !previewable()) return;
  const readingAt = view === "preview" ? scrollRatio(previewEl) : null;
  view = mode;
  applyView();
  rememberAppearance();
  syncPreviewScroll(mode === "preview");
  if (mode === "preview") {
    previewEl.focus();
    return;
  }
  if (readingAt !== null) moveCaretTo(readingAt);
  editor.focusEditor();
}

// Drag the divider between the editor and the preview; a double-click makes the panes equal.
const splitter = $("splitter");
splitter.addEventListener("pointerdown", (e) => {
  e.preventDefault();
  splitter.setPointerCapture(e.pointerId);
  document.body.classList.add("resizing");
  const move = (ev: PointerEvent) => {
    const left = $("editor").getBoundingClientRect();
    const right = previewEl.getBoundingClientRect();
    setShare((ev.clientX - left.left) / (right.right - left.left), false);
  };
  const stop = () => {
    splitter.removeEventListener("pointermove", move);
    splitter.removeEventListener("pointerup", stop);
    splitter.removeEventListener("pointercancel", stop);
    document.body.classList.remove("resizing");
    rememberAppearance();
  };
  splitter.addEventListener("pointermove", move);
  splitter.addEventListener("pointerup", stop);
  splitter.addEventListener("pointercancel", stop);
});
splitter.addEventListener("dblclick", () => setShare(DEFAULT_SHARE));

editor.view.scrollDOM.addEventListener("scroll", () => {
  if (view === "split" && performance.now() >= quiet.editor) syncPreviewScroll();
});
previewEl.addEventListener("scroll", () => {
  if (view === "split" && performance.now() >= quiet.preview) syncEditorScroll();
});

// Links in the preview open in the browser; the window itself never navigates.
// A click in a fenced code block copies the command.
previewEl.addEventListener("click", (e) => {
  const target = e.target as Element;
  const link = target.closest("a");
  if (link) {
    e.preventDefault();
    const href = link.getAttribute("href");
    if (href) void platform.openUrl(href);
    return;
  }
  const pre = target.closest("pre");
  if (!pre || pre.classList.contains("raw") || target.closest(".fe-diagram")) return;
  const selected = (window.getSelection()?.toString() ?? "") !== "";
  const text = copyableFence(pre.textContent ?? "", selected);
  if (!text) return;
  void navigator.clipboard.writeText(text).then(() => {
    notify("Copied");
    pre.classList.add("copied");
    window.setTimeout(() => pre.classList.remove("copied"), 800);
  });
});

// --------------------------------------------------------------------- vim

async function performVim(action: VimAction): Promise<void> {
  switch (action) {
    case "save":
      return save();
    case "close":
      return platform.closeWindow(); // the close guard asks about unsaved changes
    case "saveAndClose":
      await save();
      if (!doc.dirty) await platform.closeWindow();
      return;
    case "discardAndClose":
      doc.dirty = false;
      return platform.closeWindow();
    case "help":
      return toggleHints(true);
    case "exitVim":
      changeSettings(() => (settings.vim = false));
      editor.focusEditor();
  }
}

// ----------------------------------------------------------- command palette

const palette = new Palette($("palette"), () => editor.focusEditor());
const wizard = new NewFileWizard($("wizard"), () => editor.focusEditor());

async function showWelcome(): Promise<void> {
  if (!(await canDiscard())) return;
  load(welcomeText(mod), null, "Welcome.md");
}

/** Everything the app can do, for the palette. */
function allCommands(): Command[] {
  const key = (s: string) => `${mod}${s}`;
  const format = (before: string, after: string) => () => {
    const view = editor.view;
    wrapWith(before, after)({ state: view.state, dispatch: (tr) => view.dispatch(tr) });
    editor.focusEditor();
  };
  const list: Command[] = [
    { title: "New file…", shortcut: key("Shift+N"), keywords: "create wizard steps template txt text md markdown rtf rich", run: () => void newFile() },
    { title: "New document", shortcut: key("N"), run: () => void newDocument() },
    { title: "Close file", shortcut: key("W"), keywords: "close without quitting start screen", run: () => void closeDocument() },
    { title: "Open…", shortcut: key("O"), run: () => void openDocument() },
    { title: "Save", shortcut: key("S"), run: () => void save() },
    { title: "Save as…", shortcut: key("Shift+S"), run: () => void saveAs() },
    { title: "Export as HTML…", run: () => void exportHtml() },
    { title: "Print or save as PDF…", shortcut: key("P"), keywords: "pdf", run: printDocument },
    { title: "Copy as HTML", run: () => void copyHtml() },
    { title: "View: Edit", shortcut: key("Shift+V"), keywords: "source write", run: () => setView("edit") },
    { title: "View: Split", keywords: "side by side live preview", run: () => setView("split") },
    { title: "View: Preview", keywords: "read reading", run: () => setView("preview") },
    { title: settings.outline ? "Outline: hide" : "Outline: show", shortcut: key("Shift+O"), keywords: "headings", run: () => actions["btn-outline"]() },
    ...focusModes.map((mode): Command => ({
      title: `Focus: ${mode[0].toUpperCase()}${mode.slice(1)}`,
      keywords: "highlight dim sentence paragraph block",
      run: () => changeSettings(() => (settings.focusMode = mode)),
    })),
    { title: settings.typewriter ? "Typewriter scrolling: off" : "Typewriter scrolling: on", shortcut: key("T"), keywords: "centre center", run: () => actions["btn-typewriter"]() },
    ...themeNames.map((theme): Command => ({
      title: `Theme: ${theme}`,
      keywords: { System: "auto follow windows", Light: "day white", Dark: "night black", Sepia: "paper warm", PowerShell: "powershell blue navy console" }[theme],
      run: () => changeSettings(() => (settings.theme = theme)),
    })),
    { title: "Preview theme: Same as editor", keywords: "follow match", run: () => changeSettings(() => (settings.previewTheme = "Same")) },
    ...themeNames.map((theme): Command => ({
      title: `Preview theme: ${theme}`,
      keywords: "preview page " + ({ System: "auto follow", Light: "day white", Dark: "night black", Sepia: "paper warm", PowerShell: "powershell blue navy console" }[theme]),
      run: () => changeSettings(() => (settings.previewTheme = theme)),
    })),
    ...sizes.map((size): Command => ({ title: `Column width: ${size}`, run: () => changeSettings(() => (settings.size = size)) })),
    ...fonts.map((font): Command => ({ title: `Font: ${font[0].toUpperCase()}${font.slice(1)}`, run: () => changeSettings(() => (settings.font = font)) })),
    { title: settings.textAtLeft ? "Text position: centre" : "Text position: left", keywords: "align column center centered middle edge", run: () => changeSettings(() => (settings.textAtLeft = !settings.textAtLeft)) },
    ...lineSpacings.map((spacing): Command => ({
      title: `Line spacing: ${spacing[0].toUpperCase()}${spacing.slice(1)}`,
      keywords: "leading height room",
      run: () => changeSettings(() => (settings.lineSpacing = spacing)),
    })),
    { title: "Text size: larger", shortcut: key("+"), run: () => setFontSize(2) },
    { title: "Text size: smaller", shortcut: key("−"), run: () => setFontSize(-2) },
    { title: "Full screen", shortcut: platform.isMac ? "⌃⌘F" : "F11", run: () => void platform.toggleFullscreen() },
    {
      title: settings.liveMarkdown ? "Markup: always show the marks" : "Markup: hide the marks away from the cursor",
      keywords: "markdown symbols asterisks hashes wysiwyg live",
      run: () => changeSettings(() => (settings.liveMarkdown = !settings.liveMarkdown)),
    },
    { title: settings.vim ? "Vim mode: turn off" : "Vim mode: turn on", keywords: "learn", run: () => actions["btn-vim"]() },
    { title: "Format: Bold", shortcut: key("B"), run: format("**", "**") },
    { title: "Format: Italic", shortcut: key("I"), run: format("*", "*") },
    { title: "Format: Link", shortcut: key("K"), run: format("[", "](https://)") },
    ...[250, 500, 1000, 2000].map((n): Command => ({ title: `Word goal: ${n} words`, keywords: "target session progress timer", run: () => setGoal(n) })),
    { title: "Word goal: off", keywords: "target session progress timer", run: () => setGoal(0) },
    { title: "Hints and shortcuts", shortcut: platform.isMac ? "⌘?" : "F1", run: () => toggleHints(true) },
    { title: "About FocusEdit", keywords: "version developer github", run: () => toggleHints(true) },
    { title: "Open the welcome tour", keywords: "introduction help start", run: () => void showWelcome() },
    ...diagramCommands(),
  ];
  if (platform.isTauri) {
    for (const file of loadRecent()) {
      list.push({ title: `Open recent: ${file.name}`, keywords: folderOf(file.path), run: () => void openRecent(file.path) });
    }
  }
  return list;
}

/** What the palette lists for what has been typed; a number also offers a word goal and a line. */
function paletteCommands(query: string): Command[] {
  const list = query.trim() === "" ? recentFirst(allCommands(), loadRecentCommands()) : filterCommands(allCommands(), query);
  const number = /^\d+$/.test(query.trim()) ? parseInt(query.trim(), 10) : null;
  if (number !== null && number > 0) {
    list.unshift(
      { title: `Word goal: ${number} words`, oneOff: true, run: () => setGoal(number) },
      { title: `Go to line ${number}`, oneOff: true, run: () => editor.goToLine(number) },
    );
  }
  return list;
}

function openPalette(): void {
  closeMenu();
  palette.open(paletteCommands);
}

// ----------------------------------------------------------------- toolbar

const actions: Record<string, () => void> = {
  "btn-new": () => void newFile(),
  "btn-open": () => void openDocument(),
  "btn-save": () => void save(),
  "btn-save-as": () => void saveAs(),
  "btn-print": printDocument,
  "btn-focus": () => changeSettings(() => (settings.focusMode = next(focusModes, settings.focusMode))),
  "btn-file": openFileMenu,
  "btn-outline": () => {
    changeSettings(() => (settings.outline = !settings.outline));
    rememberAppearance();
  },
  "btn-typewriter": () => changeSettings(() => (settings.typewriter = !settings.typewriter)),
  "btn-vim": () => changeSettings(() => (settings.vim = !settings.vim)),
  "btn-theme": openThemeMenu,
  "btn-diagram": openDiagramMenu,
  "btn-size": () => changeSettings(() => (settings.size = next(sizes, settings.size))),
  "btn-font": () => changeSettings(() => (settings.font = next(fonts, settings.font))),
  "btn-fullscreen": () => void platform.toggleFullscreen(),
  "btn-hints": () => toggleHints(),
};

for (const button of viewButtons) {
  button.title = button.title.replaceAll("Ctrl+", mod);
  button.addEventListener("click", () => setView(button.dataset.view as ViewMode));
}

for (const [id, run] of Object.entries(actions)) {
  const button = $(id);
  button.addEventListener("click", () => {
    run();
    if (id !== "btn-hints" && id !== "btn-file" && id !== "btn-theme" && id !== "btn-diagram") editor.focusEditor();
  });
  // Show the platform's modifier in tooltips (⌘ on macOS test builds).
  button.title = button.title.replaceAll("Ctrl+", mod);
}
$("btn-hints").title = `Hints and shortcuts (${platform.isMac ? "⌘?" : "F1"})`;
$("btn-fullscreen").title = `Full screen (${platform.isMac ? "⌃⌘F" : "F11"})`;

// ----------------------------------------------------------------- shortcuts

/** Zoom scales the editor and the preview together: both read --font-size. */
function setFontSize(delta: number, reset = false): void {
  changeSettings(() => (settings.fontSize = reset ? 17 : Math.min(40, Math.max(10, settings.fontSize + delta))));
}

window.addEventListener(
  "wheel",
  (e) => {
    if (!(platform.isMac ? e.metaKey : e.ctrlKey)) return;
    e.preventDefault();
    setFontSize(e.deltaY < 0 ? 2 : -2);
  },
  { passive: false },
);

window.addEventListener(
  "keydown",
  (e) => {
    const cmd = platform.isMac ? e.metaKey : e.ctrlKey;
    const key = e.key.toLowerCase();
    let handled = true;
    if (board.isOpen && cmd && key === "s") void board.save(e.shiftKey);
    else if (board.isOpen && e.key === "Escape") void board.run("escape");
    else if (cmd && e.shiftKey && key === "s") void saveAs();
    else if (cmd && key === "s") void save();
    else if (cmd && e.shiftKey && key === "o") actions["btn-outline"]();
    else if (cmd && key === "o") void openDocument();
    else if (cmd && !e.shiftKey && key === "p") printDocument();
    else if (cmd && e.shiftKey && key === "n") void newFile();
    else if (cmd && key === "n") void newDocument();
    else if (cmd && key === "w") void closeDocument();
    else if (cmd && e.shiftKey && key === "p") openPalette();
    else if (cmd && e.shiftKey && key === "v") setView(next(viewModes, view));
    else if (cmd && key === "t") actions["btn-typewriter"]();
    else if (cmd && (key === "=" || key === "+" || e.code === "Equal" || e.code === "NumpadAdd")) setFontSize(2);
    else if (cmd && (key === "-" || e.code === "Minus" || e.code === "NumpadSubtract")) setFontSize(-2);
    else if (cmd && (e.code === "Digit0" || e.code === "Numpad0")) setFontSize(0, true);
    else if (e.key === "F1" || (cmd && e.key === "?")) toggleHints();
    else if (e.key === "F11" || (platform.isMac && e.metaKey && e.ctrlKey && key === "f")) void platform.toggleFullscreen();
    else if (e.key === "Escape" && !hintsEl.hidden) toggleHints(false);
    else if (e.key === "Escape" && diagramOpen) {
      loadedDiagrams()?.close();
      diagramOpen = false;
    } else if (e.key === "Escape" && view === "preview") setView("edit");
    // A reload would throw away the document: swallow the WebView's refresh keys.
    // Ctrl+R is Vim's redo: outside Insert mode Vim itself cancels the reload (a handler that
    // already called preventDefault would stop the editor from seeing the key).
    else if (cmd && (key === "r" || e.code === "KeyR") && editor.vimOwnsKeys) handled = false;
    else if (e.key === "F5" || (cmd && (key === "r" || e.code === "KeyR"))) handled = true;
    else handled = false;
    if (handled) {
      e.preventDefault();
      e.stopPropagation();
    }
  },
  { capture: true },
);

// ------------------------------------------------------------------- start

applyAppearance();
// Read before anything can clear it: a draft left by a crash is offered back below.
const pendingDraft = loadDraft();
load("", null, "Untitled", true);
editor.setVim(settings.vim);

// "System" theme follows Windows switching between light and dark.
matchMedia("(prefers-color-scheme: dark)").addEventListener("change", () => {
  if (settings.theme === "System" || settings.previewTheme === "System") applyAppearance();
});

const dropOverlay = $("drop-overlay");
void platform.onFileDrop(
  (file) => void openDropped(file),
  (hovering) => (dropOverlay.hidden = !hovering),
);

void platform.onCloseRequested(async () => {
  const leave = (await board.canDiscard()) && (await canDiscard());
  if (leave) dropDraft(); // a clean exit leaves nothing to recover
  return leave;
});

/** Start-up order: unsaved text from a crash, then a file given on the command line, then the last document. */
async function start(): Promise<void> {
  if (pendingDraft && pendingDraft.text.trim() !== "") {
    if (await platform.confirmRestore(pendingDraft.name)) {
      load(pendingDraft.text, pendingDraft.path, pendingDraft.name);
      doc.dirty = true;
      updateTitle();
      flushDraft();
      return;
    }
  }
  dropDraft();
  const startup = await platform.startupFile();
  if (startup) return openPath(startup);
  // No file given: the start screen (New / Open / Recent) instead of silently reopening the last document.
  // The very first start: a document that teaches by being edited.
  if (!wasWelcomed()) load(welcomeText(mod), null, "Welcome.md");
  markWelcomed();
}
void start();

// Small hook for scripted checks (scripts/snapshot.mjs).
(window as unknown as { focusEdit: unknown }).focusEdit = {
  load: (text: string, name: string) => load(text, null, name),
  editor,
  settings,
};
