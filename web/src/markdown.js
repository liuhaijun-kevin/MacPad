import MarkdownIt from 'markdown-it';
import taskLists from 'markdown-it-task-lists';
import footnote from 'markdown-it-footnote';
import hljs from 'highlight.js';
import katex from 'katex';
import mermaid from 'mermaid';

let mermaidSeq = 0;

export function initMermaid(isDark) {
  mermaid.initialize({
    startOnLoad: false,
    theme: isDark ? 'dark' : 'default',
    securityLevel: 'loose',
    fontFamily: '-apple-system, BlinkMacSystemFont, "PingFang SC", sans-serif',
  });
}

function escapeHtml(str) {
  return String(str)
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;');
}

function slugify(text, seen) {
  let base = text
    .toLowerCase()
    .trim()
    .replace(/[^\p{L}\p{N}\s_-]/gu, '')
    .replace(/\s+/g, '-') || 'section';
  let slug = base;
  let i = 1;
  while (seen.has(slug)) {
    slug = `${base}-${i++}`;
  }
  seen.add(slug);
  return slug;
}

function extractFrontmatter(src) {
  const m = src.match(/^---\r?\n([\s\S]*?)\r?\n---(?:\r?\n|$)/);
  if (!m) return { frontmatter: null, body: src, lineOffset: 0 };
  const raw = m[1];
  const entries = [];
  for (const line of raw.split(/\r?\n/)) {
    const idx = line.indexOf(':');
    if (idx > 0) {
      const key = line.slice(0, idx).trim();
      const val = line.slice(idx + 1).trim();
      if (key) entries.push([key, val]);
    }
  }
  const lineOffset = m[0].split(/\r?\n/).length - 1;
  return { frontmatter: entries.length ? entries : null, body: src.slice(m[0].length), lineOffset };
}

// Protect math expressions outside code blocks before markdown-it runs
function extractMath(src) {
  const placeholders = [];

  // Process outside fenced code blocks
  const parts = src.split(/(```[\s\S]*?```|~~~[\s\S]*?~~~)/g);
  for (let p = 0; p < parts.length; p++) {
    if (p % 2 === 1) continue; // fenced code
    let seg = parts[p];

    // Block math $$ ... $$ or \[ ... \]
    seg = seg.replace(/\$\$([\s\S]+?)\$\$/g, (_, expr) => {
      const id = placeholders.length;
      placeholders.push({ display: true, expr: expr.trim() });
      return `\n\nMACPADMATHBLOCK${id}END\n\n`;
    });

    // Inline math $...$ (avoid inline code spans `...` and escaped \$)
    const inlineParts = seg.split(/(`[^`\n]+`)/g);
    for (let k = 0; k < inlineParts.length; k++) {
      if (k % 2 === 1) continue;
      inlineParts[k] = inlineParts[k].replace(/(?<!\\)\$([^\s$](?:[^$\n]*?[^\s$])?)(?<!\\)\$/g, (full, expr) => {
        // Avoid accidental currency like "$100 to $200"
        if (/^\d+(?:[.,]\d+)?\s/.test(expr)) return full;
        const id = placeholders.length;
        placeholders.push({ display: false, expr: expr.trim() });
        return `MACPADMATHINLINE${id}END`;
      });
    }
    parts[p] = inlineParts.join('');
  }

  return { text: parts.join(''), placeholders };
}

function restoreMath(html, placeholders) {
  let out = html.replace(/<p>MACPADMATHBLOCK(\d+)END<\/p>|MACPADMATHBLOCK(\d+)END/g, (_, a, b) => {
    const idx = Number(a ?? b);
    const item = placeholders[idx];
    if (!item) return '';
    try {
      return `<div class="katex-block">${katex.renderToString(item.expr, { displayMode: true, throwOnError: false })}</div>`;
    } catch {
      return `<pre>${escapeHtml(item.expr)}</pre>`;
    }
  });

  out = out.replace(/MACPADMATHINLINE(\d+)END/g, (_, a) => {
    const item = placeholders[Number(a)];
    if (!item) return '';
    try {
      return katex.renderToString(item.expr, { displayMode: false, throwOnError: false });
    } catch {
      return `<code>${escapeHtml(item.expr)}</code>`;
    }
  });

  return out;
}

const ALERT_MAP = {
  NOTE: { cls: 'note', icon: 'ℹ️', label: '说明' },
  TIP: { cls: 'tip', icon: '💡', label: '提示' },
  IMPORTANT: { cls: 'important', icon: '📌', label: '重要' },
  WARNING: { cls: 'warning', icon: '⚠️', label: '注意' },
  CAUTION: { cls: 'caution', icon: '🚨', label: '警告' },
};

function transformGithubAlerts(html) {
  return html.replace(/<blockquote>\s*<p>\[!(NOTE|TIP|IMPORTANT|WARNING|CAUTION)\]\s*(?:<br\s*\/?>|\n)?([\s\S]*?)<\/blockquote>/gi, (_, kind, rest) => {
    const meta = ALERT_MAP[kind.toUpperCase()] || ALERT_MAP.NOTE;
    return `<div class="markdown-alert markdown-alert-${meta.cls}"><div class="markdown-alert-title">${meta.icon} ${meta.label}</div><p>${rest}</div>`;
  });
}

function rewriteLocalImages(html, fileDir) {
  if (!fileDir) return html;
  return html.replace(/<img([^>]*?)\ssrc="([^"]+)"/gi, (full, attrs, src) => {
    if (/^(https?:|data:|macpad-local:)/i.test(src)) return full;
    let absPath = src;
    if (src.startsWith('file://')) {
      absPath = decodeURIComponent(src.replace(/^file:\/\//, ''));
    } else if (!src.startsWith('/')) {
      absPath = `${fileDir.replace(/\/+$/, '')}/${src.replace(/^\.\//, '')}`;
    }
    const url = `macpad-local://file?path=${encodeURIComponent(absPath)}`;
    return `<img${attrs} src="${url}"`;
  });
}

export function createMarkdownRenderer() {
  const md = new MarkdownIt({
    html: true,
    linkify: true,
    breaks: false,
  });

  md.use(taskLists, { enabled: true, label: true });
  md.use(footnote);

  // Fence renderer supporting Mermaid + highlight.js + copy header
  md.renderer.rules.fence = (tokens, idx) => {
    const token = tokens[idx];
    const info = (token.info || '').trim();
    const lang = info.split(/\s+/)[0].toLowerCase();
    const code = token.content;
    const lineAttr = token.map ? ` data-line="${token.map[0] + 1}"` : '';

    if (lang === 'mermaid') {
      return `<div class="mermaid-container" data-mermaid-src="${escapeHtml(code)}"${lineAttr}><div class="mermaid-loading">渲染 Mermaid 图表中…</div></div>`;
    }

    let highlighted;
    if (lang && hljs.getLanguage(lang)) {
      try {
        highlighted = hljs.highlight(code, { language: lang, ignoreIllegals: true }).value;
      } catch {
        highlighted = escapeHtml(code);
      }
    } else {
      try {
        highlighted = hljs.highlightAuto(code).value;
      } catch {
        highlighted = escapeHtml(code);
      }
    }

    const displayLang = lang || 'text';
    return `<div class="code-block-wrap"${lineAttr}><div class="code-block-header"><span>${escapeHtml(displayLang)}</span><button class="code-copy-btn" data-copy="${escapeHtml(code)}">复制</button></div><pre><code class="hljs language-${escapeHtml(displayLang)}">${highlighted}</code></pre></div>`;
  };

  return md;
}

const mdRenderer = createMarkdownRenderer();

export function renderMarkdownDocument(rawText, fileDir = '') {
  const { frontmatter, body, lineOffset } = extractFrontmatter(rawText);
  const { text: mathSafeBody, placeholders } = extractMath(body);

  const env = {};
  const tokens = mdRenderer.parse(mathSafeBody, env);
  const toc = [];
  const seenSlugs = new Set();

  for (let i = 0; i < tokens.length; i++) {
    const t = tokens[i];
    if (t.map && (t.type === 'paragraph_open' || t.type === 'table_open' || t.type === 'blockquote_open' || t.type === 'bullet_list_open' || t.type === 'ordered_list_open')) {
      t.attrSet('data-line', String(t.map[0] + 1 + lineOffset));
    }
    if (t.type === 'heading_open') {
      const level = Number(t.tag.slice(1));
      const inlineToken = tokens[i + 1];
      const text = inlineToken ? inlineToken.content.replace(/[`*_~]/g, '').trim() : '';
      const slug = slugify(text, seenSlugs);
      const line = (t.map ? t.map[0] + 1 : 1) + lineOffset;
      t.attrSet('id', slug);
      t.attrSet('data-line', String(line));
      toc.push({ level, text, slug, line });
    }
  }

  let html = mdRenderer.renderer.render(tokens, mdRenderer.options, env);
  html = restoreMath(html, placeholders);
  html = transformGithubAlerts(html);
  html = rewriteLocalImages(html, fileDir);

  if (frontmatter) {
    const rows = frontmatter
      .map(([k, v]) => `<tr><td>${escapeHtml(k)}</td><td>${escapeHtml(v)}</td></tr>`)
      .join('');
    html = `<details class="frontmatter-card" open><summary>文档属性（Frontmatter）</summary><table class="frontmatter-table">${rows}</table></details>${html}`;
  }

  return { html, toc };
}

export async function hydrateMermaidDiagrams(container, isDark) {
  initMermaid(isDark);
  const nodes = container.querySelectorAll('.mermaid-container');
  for (const node of nodes) {
    const src = node.getAttribute('data-mermaid-src');
    if (!src) continue;
    const id = `macpad-mermaid-${++mermaidSeq}`;
    try {
      const { svg } = await mermaid.render(id, src);
      node.innerHTML = svg;
    } catch (err) {
      node.innerHTML = `<div class="mermaid-error">Mermaid 语法提示：${escapeHtml(err?.message || String(err))}\n\n${escapeHtml(src)}</div>`;
      // Remove orphan temp SVG mermaid may inject into body
      const tempEl = document.getElementById(`d${id}`);
      if (tempEl) tempEl.remove();
    }
  }
}

// CSV / TSV table preview renderer
export function renderCsvPreview(text, isTsv = false) {
  const sep = isTsv ? '\t' : ',';
  const rows = [];
  let row = [];
  let cell = '';
  let inQuotes = false;

  for (let i = 0; i < text.length; i++) {
    const ch = text[i];
    if (inQuotes) {
      if (ch === '"' && text[i + 1] === '"') {
        cell += '"';
        i++;
      } else if (ch === '"') {
        inQuotes = false;
      } else {
        cell += ch;
      }
    } else {
      if (ch === '"') {
        inQuotes = true;
      } else if (ch === sep) {
        row.push(cell);
        cell = '';
      } else if (ch === '\r' && text[i + 1] === '\n') {
        row.push(cell);
        rows.push(row);
        row = [];
        cell = '';
        i++;
      } else if (ch === '\n') {
        row.push(cell);
        rows.push(row);
        row = [];
        cell = '';
      } else {
        cell += ch;
      }
    }
  }
  if (cell.length > 0 || row.length > 0) {
    row.push(cell);
    rows.push(row);
  }

  const maxRows = 1500;
  const displayRows = rows.slice(0, maxRows);
  if (!displayRows.length) return '<p>空表格</p>';

  const header = displayRows[0];
  const thead = `<thead><tr><th>#</th>${header.map((c) => `<th>${escapeHtml(c)}</th>`).join('')}</tr></thead>`;
  const tbody = `<tbody>${displayRows
    .slice(1)
    .map((r, i) => `<tr><td>${i + 1}</td>${header.map((_, ci) => `<td>${escapeHtml(r[ci] ?? '')}</td>`).join('')}</tr>`)
    .join('')}</tbody>`;

  const note = rows.length > maxRows ? `（预览前 ${maxRows} 行，共 ${rows.length} 行）` : `（共 ${Math.max(0, rows.length - 1)} 条数据，${header.length} 列）`;
  return `<div class="csv-info">CSV 表格预览 ${note}</div><div class="csv-table-wrap"><table>${thead}${tbody}</table></div>`;
}
