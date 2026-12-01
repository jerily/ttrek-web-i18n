// Highlight DOM ranges after Lexical reconciles a visual editor. The ranges
// never enter the editor state, clipboard or saved Markdown.
export function tokenPattern(tokens) {
  // A doubled percent is a literal percent in clock format strings.
  const escaped = [...new Set([...tokens, "%%"])].sort((a, b) => b.length - a.length)
    .map(token => token.replace(/[.*+?^${}()|[\]\\]/g, "\\$&"));
  return new RegExp(escaped.join("|"), "g");
}

export function highlightPlaceholders(editor, root, tokens) {
  if (!tokens.length || !globalThis.CSS?.highlights || !globalThis.Highlight) return;
  const name = "i18n-placeholder";
  let highlight = CSS.highlights.get(name);
  if (!highlight) {
    highlight = new Highlight();
    CSS.highlights.set(name, highlight);
  }
  const pattern = tokenPattern(tokens);
  const declared = new Set(tokens);
  let ranges = [];
  editor.registerUpdateListener(({ dirtyElements, dirtyLeaves }) => {
    if (!dirtyElements.size && !dirtyLeaves.size) return;
    for (const range of ranges) highlight.delete(range);
    ranges = [];
    const walker = document.createTreeWalker(root, NodeFilter.SHOW_TEXT);
    while (walker.nextNode()) {
      const node = walker.currentNode;
      for (const match of node.data.matchAll(pattern)) {
        if (!declared.has(match[0])) continue;
        const range = new Range();
        range.setStart(node, match.index);
        range.setEnd(node, match.index + match[0].length);
        highlight.add(range);
        ranges.push(range);
      }
    }
  });
}
