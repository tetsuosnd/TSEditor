"use strict";

const md = window.markdownit({html: false, linkify: false});
const root = document.querySelector("main");

// Recognize math before Markdown interprets TeX escapes, emphasis or line breaks.
// Backticks and fenced code have their own tokens and never pass through KaTeX.
function mathAt(text, start) {
  if (text.startsWith("$$", start)) return ["$$", "$$"];
  if (text.startsWith("\\[", start)) return ["\\[", "\\]"];
  if (text.startsWith("\\(", start)) return ["\\(", "\\)"];
  if (text[start] === "$" && !/\s/.test(text[start + 1])) return ["$", "$"];
}

md.inline.ruler.before("escape", "math", (state, silent) => {
  const {src, pos, posMax} = state;
  const pair = mathAt(src, pos);
  if (!pair) return false;
  const [open, close] = pair;
  const start = pos + open.length;
  let end = start;
  for (; end < posMax; ++end) {
    if (src.startsWith(close, end)) break;
    if (src[end] === "\\") ++end;
    if (open === "$" && src[end] === "\n") return false;
  }
  if (end === start || end + close.length > posMax) return false;
  if (open === "$" && (/\s/.test(src[end - 1]) || /\d/.test(src[end + 1]))) return false;
  if (!silent) {
    const token = state.push("math", "math", 0);
    token.content = src.slice(start, end);
    token.block = open === "$$" || open === "\\[";
  }
  state.pos = end + close.length;
  return true;
});

md.block.ruler.before("fence", "math_block", (state, start, end, silent) => {
  const line = i => state.src.slice(state.bMarks[i] + state.tShift[i], state.eMarks[i]).trimEnd();
  const first = line(start);
  const pair = mathAt(first, 0);
  if (!pair || (pair[0] !== "$$" && pair[0] !== "\\[")) return false;
  const [open, close] = pair;
  const parts = [first.slice(open.length)];
  let last = start;
  if (parts[0].includes(close) && !parts[0].endsWith(close)) return false;
  while (!parts.at(-1).endsWith(close)) {
    if (++last >= end || !line(last)) return false;
    parts.push(line(last));
  }
  if (silent) return true;
  const token = state.push("math", "math", 0);
  token.block = true;
  token.content = parts.join("\n").slice(0, -close.length).trim();
  state.line = last + 1;
  token.map = [start, state.line];
  return true;
}, {alt: ["paragraph", "reference", "blockquote", "list"]});

md.renderer.rules.math = (tokens, i) => {
  const {content, block} = tokens[i];
  return katex.renderToString(content, {
    displayMode: block, throwOnError: false, trust: false, maxSize: 24, maxExpand: 500,
    errorColor: "#d15c45", strict: "ignore"
  });
};

function relativePath(url) {
  try {
    const path = decodeURIComponent(url.split(/[?#]/)[0]);
    if (!path || /^[/\\]/.test(path) || /[\\:\x00-\x1f]/.test(path)) return null;
    return encodeURIComponent(path);
  } catch {
    return null;
  }
}

// Only the native image loader can access files, and only under the document folder.
md.renderer.rules.image = (tokens, i) => {
  const token = tokens[i];
  const path = relativePath(token.attrGet("src"));
  const alt = md.utils.escapeHtml(token.content || "画像");
  if (!path) return '<span class="missing">[' + alt + ']</span>';
  return '<img alt="' + alt + '" src="tse-image://local/' + path + '">';
};

md.renderer.rules.link_open = (tokens, i, options, env, self) => {
  const token = tokens[i];
  const href = token.attrGet("href");
  if (!/^(https?:\/\/|#)/i.test(href)) {
    const path = relativePath(href);
    if (path && /\.(md|markdown)$/i.test(path)) token.attrSet("href", "tse-doc://local/" + path);
    else token.attrs = [];
  }
  return self.renderToken(tokens, i, options);
};

root.addEventListener("click", event => {
  const href = event.target.closest("a")?.getAttribute("href");
  if (!href?.startsWith("#")) return;
  event.preventDefault();
  try { document.getElementById(decodeURIComponent(href.slice(1)))?.scrollIntoView(); }
  catch { /* Invalid anchor. */ }
});

window.renderMarkdown = (source, compact) => {
  const top = window.scrollY;
  root.classList.toggle("compact", compact);
  try {
    root.innerHTML = md.render(source) || '<p class="empty">Markdown プレビュー</p>';
    const used = new Set();
    root.querySelectorAll("h1,h2,h3,h4,h5,h6").forEach(heading => {
      const slug = heading.textContent.trim().toLowerCase().replace(/[^\p{L}\p{N}\p{M}\s_-]/gu, "").replace(/\s+/g, "-");
      let id = slug, n = 0;
      while (used.has(id)) id = slug + "-" + (++n);
      heading.id = id;
      used.add(id);
    });
    window.scrollTo(0, top);
  } catch {
    root.textContent = "プレビューを更新できませんでした。";
  }
};
