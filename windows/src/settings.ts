// Persisted user preferences (localStorage in the app's WebView profile).

export type FocusMode = "off" | "sentence" | "paragraph";
/** "System" follows the Windows light/dark setting. */
export type ThemeName = "System" | "Light" | "Dark" | "Sepia" | "PowerShell";
export type EditorSize = "small" | "medium" | "large";
/** Room between the editor's lines, as `LineSpacing` on the Mac. */
export type LineSpacing = "compact" | "normal" | "relaxed";
export type FontKind = "system" | "monospace" | "serif";

export interface Settings {
  focusMode: FocusMode;
  typewriter: boolean;
  theme: ThemeName;
  size: EditorSize;
  font: FontKind;
  fontSize: number;
  lineSpacing: LineSpacing;
  /** The text column at the left edge instead of the middle. */
  textAtLeft: boolean;
  autocomplete: boolean;
  pairing: boolean;
  vim: boolean;
  outline: boolean;
  /** Hide the marks of Markdown formatting away from the cursor. */
  liveMarkdown: boolean;
  /** Words to write per session; 0 = no goal. */
  goal: number;
  /** "Same" uses the editor's theme. Anything else is the preview's own theme. */
  previewTheme: ThemeName | "Same";
}

export const defaults: Settings = {
  focusMode: "paragraph",
  typewriter: false,
  theme: "System",
  size: "medium",
  font: "system",
  fontSize: 17,
  lineSpacing: "normal",
  textAtLeft: false,
  autocomplete: true,
  pairing: true,
  vim: false,
  outline: false,
  liveMarkdown: true,
  goal: 0,
  previewTheme: "Same",
};

const KEY = "focusedit.settings.v1";

export function loadSettings(): Settings {
  try {
    const raw = localStorage.getItem(KEY);
    return { ...defaults, ...(raw ? (JSON.parse(raw) as Partial<Settings>) : {}) };
  } catch {
    return { ...defaults };
  }
}

export function saveSettings(s: Settings): void {
  try {
    localStorage.setItem(KEY, JSON.stringify(s));
  } catch {
    // Private mode or blocked storage: settings just don't persist.
  }
}

export const columnWidth: Record<EditorSize, number> = { small: 550, medium: 650, large: 800 };

export const lineHeight: Record<LineSpacing, number> = { compact: 1.4, normal: 1.65, relaxed: 1.95 };

export const fontStack: Record<FontKind, string> = {
  system: '"Segoe UI Variable Text", "Segoe UI", -apple-system, system-ui, sans-serif',
  monospace: '"Cascadia Mono", Consolas, ui-monospace, Menlo, monospace',
  serif: "Georgia, Cambria, serif",
};

export const focusModes: FocusMode[] = ["off", "sentence", "paragraph"];
export const themeNames: ThemeName[] = ["System", "Light", "Dark", "Sepia", "PowerShell"];
export const sizes: EditorSize[] = ["small", "medium", "large"];
export const lineSpacings: LineSpacing[] = ["compact", "normal", "relaxed"];
export const fonts: FontKind[] = ["system", "monospace", "serif"];

export function next<T>(list: T[], current: T): T {
  return list[(list.indexOf(current) + 1) % list.length];
}
