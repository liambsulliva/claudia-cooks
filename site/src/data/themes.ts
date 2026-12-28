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
  theme("Midnight Blue", ["#e6eefb", "#b4c9eb", "#0b1322", "#070d18"]),
  theme("Espresso", ["#f3e5dc", "#e9d3c5", "#17110d", "#271d16"]),
  theme("Sage", ["#e7f0e9", "#b0d0ba", "#0e1612", "#1a2620"]),
  theme("Plum", ["#f1ecf4", "#cbb7da", "#160f1b", "#251a2c"]),
  theme("Ink", ["#ddedf1", "#c9e4eb", "#000000", "#151515"]),
];
