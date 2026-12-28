//* wraps each svg file in a symbol whose id is the file's name
export const iconSprite = (files: Record<string, string>) => {
  const symbols = Object.entries(files).map(([path, svg]) => {
    const id = path.split("/").pop()?.replace(".svg", "");
    const viewBox = svg.match(/viewBox="([^"]+)"/)?.[1];
    const body = svg
      .replace(/^[\s\S]*?<svg[^>]*>/, "")
      .replace(/<\/svg>\s*$/, "")
      .replaceAll('fill="#000000"', 'fill="currentColor"');
    return `<symbol id="${id}" viewBox="${viewBox}">${body}</symbol>`;
  });
  return `<svg xmlns="http://www.w3.org/2000/svg">${symbols.join("")}</svg>`;
};
