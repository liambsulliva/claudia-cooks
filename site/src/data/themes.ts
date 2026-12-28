export interface AppTheme {
  name: string;
  light: { page: string; sidebar: string };
  dark: { page: string; sidebar: string };
}

const theme = (
  name: string,
  [lightPage, lightSidebar, darkPage, darkSidebar]: [
    string,
    string,
    string,
    string,
  ],
): AppTheme => ({
  name,
  light: { page: lightPage, sidebar: lightSidebar },
  dark: { page: darkPage, sidebar: darkSidebar },
});

export const themes: AppTheme[] = [
  theme("Default", ["#f6efde", "#dce2ca", "#0f0f0f", "#1a1a1a"]),
  theme("Midnight Blue", ["#e6eefb", "#c6d6f1", "#0b1322", "#040810"]),
  theme("Espresso", ["#f3e5dc", "#eddace", "#17110d", "#17110d"]),
  theme("Sage", ["#e7f0e9", "#c3dbca", "#0e1612", "#060a07"]),
  theme("Plum", ["#f1ecf4", "#d8cae3", "#160f1b", "#0b070d"]),
  theme("Ink", ["#ddedf1", "#d1e8ed", "#000000", "#000000"]),
];
