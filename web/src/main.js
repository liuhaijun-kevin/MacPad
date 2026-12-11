import { EditorState, Compartment } from '@codemirror/state';
import {
  EditorView,
  keymap,
  lineNumbers,
  highlightActiveLineGutter,
  highlightSpecialChars,
  drawSelection,
  dropCursor,
  rectangularSelection,
  crosshairCursor,
  highlightActiveLine,
  highlightWhitespace,
} from '@codemirror/view';
import {
  defaultKeymap,
  history,
  historyKeymap,
  indentWithTab,
} from '@codemirror/commands';
import {
  foldGutter,
  indentOnInput,
  syntaxHighlighting,
  defaultHighlightStyle,
  bracketMatching,
  foldKeymap,
  StreamLanguage,
} from '@codemirror/language';
import {
  SearchQuery,
  setSearchQuery,
  findNext,
  findPrevious,
  replaceNext,
  replaceAll,
  highlightSelectionMatches,
  search,
} from '@codemirror/search';
import { oneDark } from '@codemirror/theme-one-dark';
import { markdown } from '@codemirror/lang-markdown';
import { json } from '@codemirror/lang-json';
import { yaml } from '@codemirror/lang-yaml';
import { xml } from '@codemirror/lang-xml';
import { html as htmlLang } from '@codemirror/lang-html';
import { sql } from '@codemirror/lang-sql';
import { javascript } from '@codemirror/lang-javascript';
import { python } from '@codemirror/lang-python';
import { java } from '@codemirror/lang-java';
import { css } from '@codemirror/lang-css';
import { cpp } from '@codemirror/lang-cpp';
import { go } from '@codemirror/lang-go';
import { rust } from '@codemirror/lang-rust';
import { shell } from '@codemirror/legacy-modes/mode/shell';
import { properties } from '@codemirror/legacy-modes/mode/properties';

import { renderMarkdownDocument, hydrateMermaidDiagrams, renderCsvPreview } from './markdown.js';
import { exportToDocxBase64, exportStandaloneHTML, buildRichClipboardPayload } from './exporter.js';

// Swift Native Bridge helper
function postNative(type, payload = {}) {
  try {
    window.webkit?.messageHandlers?.macpad?.postMessage({ type, ...payload });
  } catch (e) {
    console.warn('Bridge error:', e);
  }
}

// Compartments for dynamic settings
const languageCompartment = new Compartment();
const themeCompartment = new Compartment();
const wrapCompartment = new Compartment();
const whitespaceCompartment = new Compartment();

function getLanguageExtension(langId) {
  switch (langId) {
    case 'markdown': return markdown();
    case 'json': return json();
    case 'yaml': return yaml();
    case 'xml': return xml();
    case 'html': return htmlLang();
    case 'sql': return sql();
    case 'javascript': return javascript({ jsx: true });
    case 'typescript': return javascript({ jsx: true, typescript: true });
    case 'python': return python();
    case 'java': return java();
    case 'css': return css();
    case 'cpp': return cpp();
    case 'go': return go();
    case 'rust': return rust();
    case 'shell': return StreamLanguage.define(shell);
    case 'ini': return StreamLanguage.define(properties);
    default: return [];
  }
}

let state = {
  tabId: '',
  language: 'markdown',
  viewMode: 'split',
  fileDir: '',
  isDark: false,
  wordWrap: true,
  showWhitespace: false,
  fontSize: 14,
  suppressChange: false,
  findCase: false,
  findWord: false,
  findRegex: false,
};

let previewTimer = null;
let contentSyncTimer = null;

// DOM refs
const cmHost = document.getElementById('cm-host');
const previewPane = document.getElementById('preview-pane');
const previewContent = document.getElementById('preview-content');
const splitDivider = document.getElementById('split-divider');
const editorPane = document.getElementById('editor-pane');

const findBar = document.getElementById('find-bar');
const findInput = document.getElementById('find-input');
const replaceInput = document.getElementById('replace-input');
const replaceRow = document.getElementById('replace-row');
const findCountEl = document.getElementById('find-count');
const btnToggleReplace = document.getElementById('btn-toggle-replace');
const optCase = document.getElementById('opt-case');
const optWord = document.getElementById('opt-word');
const optRegex = document.getElementById('opt-regex');

const mermaidModal = document.getElementById('mermaid-modal');
const mermaidModalBody = document.getElementById('mermaid-modal-body');

// Create CodeMirror 6 View
const editorView = new EditorView({
  state: EditorState.create({
    doc: '',
    extensions: [
      lineNumbers(),
      highlightActiveLineGutter(),
      highlightSpecialChars(),
      history(),
      foldGutter(),
      drawSelection(),
      dropCursor(),
      EditorState.allowMultipleSelections.of(true),
      indentOnInput(),
      syntaxHighlighting(defaultHighlightStyle, { fallback: true }),
      bracketMatching(),
      rectangularSelection(),
      crosshairCursor(),
      highlightActiveLine(),
      highlightSelectionMatches(),
      search({ createPanel: () => ({ dom: document.createElement('div') }) }), // use our custom find bar
      keymap.of([
        indentWithTab,
        ...defaultKeymap,
        ...historyKeymap,
        ...foldKeymap,
      ]),
      languageCompartment.of(markdown()),
      themeCompartment.of([]),
      wrapCompartment.of(EditorView.lineWrapping),
      whitespaceCompartment.of([]),
      EditorView.updateListener.of((update) => {
        if (update.selectionSet || update.docChanged) {
          emitCursorAndStats(update.state);
        }
        if (update.docChanged && !state.suppressChange) {
          const text = update.state.doc.toString();
          scheduleContentSync(text);
          schedulePreviewRender(text);
          if (!findBar.classList.contains('hidden')) {
            updateSearchQuery(false);
          }
        }
      }),
    ],
  }),
  parent: cmHost,
});

function emitCursorAndStats(cmState) {
  const sel = cmState.selection.main;
  const lineObj = cmState.doc.lineAt(sel.head);
  const col = sel.head - lineObj.from + 1;
  const selLen = Math.abs(sel.to - sel.from);
  postNative('cursorChanged', {
    tabId: state.tabId,
    line: lineObj.number,
    col,
    selectionLength: selLen,
    totalLines: cmState.doc.lines,
    charCount: cmState.doc.length,
  });
}

function scheduleContentSync(text) {
  clearTimeout(contentSyncTimer);
  contentSyncTimer = setTimeout(() => {
    postNative('contentChanged', {
      tabId: state.tabId,
      content: text,
      totalLines: editorView.state.doc.lines,
      charCount: text.length,
    });
  }, 120);
}

function schedulePreviewRender(text) {
  if (state.viewMode === 'edit') return;
  clearTimeout(previewTimer);
  previewTimer = setTimeout(() => {
    renderPreviewNow(text);
  }, 160);
}

async function renderPreviewNow(text) {
  if (state.language === 'markdown') {
    const { html, toc } = renderMarkdownDocument(text, state.fileDir);
    previewContent.innerHTML = html;
    postNative('tocUpdated', { tabId: state.tabId, toc });
    await hydrateMermaidDiagrams(previewContent, state.isDark);
  } else if (state.language === 'csv') {
    const isTsv = text.slice(0, 1024).includes('\t') && !text.slice(0, 1024).includes(',');
    previewContent.innerHTML = renderCsvPreview(text, isTsv);
    postNative('tocUpdated', { tabId: state.tabId, toc: [] });
  } else if (state.language === 'html') {
    previewContent.innerHTML = '';
    const iframe = document.createElement('iframe');
    iframe.className = 'html-preview-frame';
    iframe.setAttribute('sandbox', 'allow-scripts');
    iframe.srcdoc = text;
    previewContent.appendChild(iframe);
    postNative('tocUpdated', { tabId: state.tabId, toc: [] });
  } else {
    previewContent.innerHTML = `<p style="color:var(--fg-muted)">当前文件类型（${state.language}）不支持渲染预览，请切换到「编辑」视图。</p>`;
    postNative('tocUpdated', { tabId: state.tabId, toc: [] });
  }
}

// Preview interactions (copy code button, external links, mermaid zoom)
previewContent.addEventListener('click', (e) => {
  const copyBtn = e.target.closest('.code-copy-btn');
  if (copyBtn) {
    const code = copyBtn.getAttribute('data-copy') || '';
    postNative('copyPlainText', { text: code });
    copyBtn.textContent = '已复制';
    setTimeout(() => { copyBtn.textContent = '复制'; }, 1200);
    return;
  }

  const link = e.target.closest('a[href]');
  if (link) {
    const href = link.getAttribute('href');
    if (href && /^https?:\/\//i.test(href)) {
      e.preventDefault();
      postNative('openExternalURL', { url: href });
      return;
    }
    if (href && href.startsWith('#')) {
      e.preventDefault();
      const target = previewContent.querySelector(`[id="${CSS.escape(href.slice(1))}"]`);
      target?.scrollIntoView({ behavior: 'smooth', block: 'start' });
      return;
    }
  }

  const mBox = e.target.closest('.mermaid-container');
  if (mBox && mBox.querySelector('svg')) {
    mermaidModalBody.innerHTML = mBox.innerHTML;
    mermaidModal.classList.remove('hidden');
  }
});

document.getElementById('mermaid-modal-close').addEventListener('click', () => {
  mermaidModal.classList.add('hidden');
});
mermaidModal.addEventListener('click', (e) => {
  if (e.target === mermaidModal) mermaidModal.classList.add('hidden');
});

// Resizable Split Divider
let isDraggingSplit = false;
splitDivider.addEventListener('mousedown', () => {
  isDraggingSplit = true;
  splitDivider.classList.add('dragging');
  document.body.style.cursor = 'col-resize';
});
window.addEventListener('mousemove', (e) => {
  if (!isDraggingSplit) return;
  const pct = Math.max(20, Math.min(80, (e.clientX / window.innerWidth) * 100));
  editorPane.style.flex = `0 0 ${pct}%`;
  previewPane.style.flex = `1 1 ${100 - pct}%`;
});
window.addEventListener('mouseup', () => {
  if (!isDraggingSplit) return;
  isDraggingSplit = false;
  splitDivider.classList.remove('dragging');
  document.body.style.cursor = '';
});

// Editor -> Preview Sync Scroll (approximate ratio in split mode)
let scrollSyncLock = false;
editorView.scrollDOM.addEventListener('scroll', () => {
  if (state.viewMode !== 'split' || scrollSyncLock) return;
  const el = editorView.scrollDOM;
  const maxSrc = el.scrollHeight - el.clientHeight;
  if (maxSrc <= 0) return;
  const ratio = el.scrollTop / maxSrc;
  scrollSyncLock = true;
  previewPane.scrollTop = ratio * (previewPane.scrollHeight - previewPane.clientHeight);
  setTimeout(() => { scrollSyncLock = false; }, 30);
});

// MARK: - Find / Replace / Replace All / Find All

function buildSearchQuery() {
  return new SearchQuery({
    search: findInput.value,
    replace: replaceInput.value,
    caseSensitive: state.findCase,
    wholeWord: state.findWord,
    regexp: state.findRegex,
  });
}

function updateSearchQuery(jumpToFirst = false) {
  const q = buildSearchQuery();
  editorView.dispatch({ effects: setSearchQuery.of(q) });

  if (!q.search) {
    findCountEl.textContent = '';
    return;
  }

  if (!q.valid) {
    findCountEl.textContent = '正则无效';
    return;
  }

  let total = 0;
  let currentIdx = 0;
  const selFrom = editorView.state.selection.main.from;
  const cursor = q.getCursor(editorView.state.doc);
  while (!cursor.next().done) {
    total++;
    if (cursor.value.from <= selFrom) {
      currentIdx = total;
    }
    if (total > 50000) break;
  }
  if (total === 0) {
    findCountEl.textContent = '无结果';
  } else {
    findCountEl.textContent = total > 50000 ? '50000+' : `${Math.max(1, currentIdx)} / ${total}`;
  }

  if (jumpToFirst && total > 0) {
    findNext(editorView);
  }
}

function openFindBar(showReplace = false) {
  if (state.viewMode === 'preview') {
    setViewMode('split');
    postNative('viewModeChanged', { tabId: state.tabId, viewMode: 'split' });
  }
  findBar.classList.remove('hidden');
  if (showReplace) {
    replaceRow.classList.remove('hidden');
    btnToggleReplace.textContent = '▾';
  }
  const sel = editorView.state.selection.main;
  if (sel.to > sel.from && sel.to - sel.from < 200) {
    const selectedText = editorView.state.sliceDoc(sel.from, sel.to);
    if (!selectedText.includes('\n')) {
      findInput.value = selectedText;
    }
  }
  findInput.focus();
  findInput.select();
  updateSearchQuery(false);
}

function closeFindBar() {
  findBar.classList.add('hidden');
  editorView.dispatch({ effects: setSearchQuery.of(new SearchQuery({ search: '' })) });
  editorView.focus();
}

function runFindAll() {
  const q = buildSearchQuery();
  if (!q.search || !q.valid) {
    postNative('findAllResults', { tabId: state.tabId, query: q.search, matches: [], truncated: false });
    return;
  }
  const doc = editorView.state.doc;
  const cursor = q.getCursor(doc);
  const matches = [];
  let truncated = false;
  const maxMatches = 5000;
  while (!cursor.next().done) {
    if (matches.length >= maxMatches) {
      truncated = true;
      break;
    }
    const { from, to } = cursor.value;
    const lineObj = doc.lineAt(from);
    const col = from - lineObj.from + 1;
    const len = to - from;
    const lineText = lineObj.text;
    const startIdx = Math.max(0, (col - 1) - 30);
    const endIdx = Math.min(lineText.length, (col - 1) + len + 70);
    matches.push({
      lineNumber: lineObj.number,
      column: col,
      length: len,
      snippet: lineText.slice(startIdx, endIdx),
      matchOffsetInSnippet: (col - 1) - startIdx,
    });
  }
  postNative('findAllResults', { tabId: state.tabId, query: q.search, matches, truncated });
}

btnToggleReplace.addEventListener('click', () => {
  const hidden = replaceRow.classList.toggle('hidden');
  btnToggleReplace.textContent = hidden ? '▸' : '▾';
  if (!hidden) replaceInput.focus();
});

findInput.addEventListener('input', () => updateSearchQuery(false));
replaceInput.addEventListener('input', () => updateSearchQuery(false));

findInput.addEventListener('keydown', (e) => {
  if (e.key === 'Enter') {
    e.preventDefault();
    if (e.shiftKey) findPrevious(editorView);
    else findNext(editorView);
    updateSearchQuery(false);
  } else if (e.key === 'Escape') {
    closeFindBar();
  }
});

replaceInput.addEventListener('keydown', (e) => {
  if (e.key === 'Enter') {
    e.preventDefault();
    replaceNext(editorView);
    updateSearchQuery(false);
  } else if (e.key === 'Escape') {
    closeFindBar();
  }
});

optCase.addEventListener('click', () => {
  state.findCase = !state.findCase;
  optCase.classList.toggle('active', state.findCase);
  updateSearchQuery(false);
});
optWord.addEventListener('click', () => {
  state.findWord = !state.findWord;
  optWord.classList.toggle('active', state.findWord);
  updateSearchQuery(false);
});
optRegex.addEventListener('click', () => {
  state.findRegex = !state.findRegex;
  optRegex.classList.toggle('active', state.findRegex);
  updateSearchQuery(false);
});

document.getElementById('btn-find-prev').addEventListener('click', () => {
  findPrevious(editorView);
  updateSearchQuery(false);
});
document.getElementById('btn-find-next').addEventListener('click', () => {
  findNext(editorView);
  updateSearchQuery(false);
});
document.getElementById('btn-find-all').addEventListener('click', runFindAll);
document.getElementById('btn-find-close').addEventListener('click', closeFindBar);

document.getElementById('btn-replace-one').addEventListener('click', () => {
  updateSearchQuery(false);
  replaceNext(editorView);
  updateSearchQuery(false);
});

document.getElementById('btn-replace-all').addEventListener('click', () => {
  const q = buildSearchQuery();
  if (!q.search || !q.valid) return;
  let count = 0;
  const cursor = q.getCursor(editorView.state.doc);
  while (!cursor.next().done) count++;
  if (count === 0) {
    postNative('toast', { message: '未找到匹配项' });
    return;
  }
  editorView.dispatch({ effects: setSearchQuery.of(q) });
  replaceAll(editorView);
  updateSearchQuery(false);
  postNative('toast', { message: `已替换 ${count} 处` });
});

// Keyboard shortcuts inside WebView
window.addEventListener('keydown', (e) => {
  if (e.metaKey && !e.shiftKey && !e.altKey && e.key.toLowerCase() === 'f') {
    e.preventDefault();
    openFindBar(false);
  } else if (e.metaKey && e.altKey && e.key.toLowerCase() === 'f') {
    e.preventDefault();
    openFindBar(true);
  } else if (e.metaKey && e.key.toLowerCase() === 'h') {
    e.preventDefault();
    openFindBar(true);
  } else if (e.metaKey && e.key.toLowerCase() === 's') {
    e.preventDefault();
    postNative('saveRequested', { tabId: state.tabId, content: editorView.state.doc.toString() });
  } else if (e.key === 'Escape' && !findBar.classList.contains('hidden')) {
    e.preventDefault();
    closeFindBar();
  }
});

// MARK: - Text Transformation Tools (Notepad-- Toolbox)

function formatXml(xmlStr) {
  const PADDING = '  ';
  let reg = /(>)(<)(\/*)/g;
  let formatted = '';
  let pad = 0;
  xmlStr = xmlStr.replace(/\r?\n/g, '').replace(/>\s+</g, '><').replace(reg, '$1\n$2$3');
  for (const node of xmlStr.split('\n')) {
    let indent = 0;
    if (node.match(/.+<\/\w[^>]*>$/)) indent = 0;
    else if (node.match(/^<\/\w/) && pad > 0) pad -= 1;
    else if (node.match(/^<\w([^>]*[^\/])?>.*$/)) indent = 1;
    formatted += PADDING.repeat(pad) + node + '\n';
    pad += indent;
  }
  return formatted.trimEnd();
}

function applyTextTransform(action) {
  const sel = editorView.state.selection.main;
  const hasSelection = sel.to > sel.from;
  const from = hasSelection ? sel.from : 0;
  const to = hasSelection ? sel.to : editorView.state.doc.length;
  const target = editorView.state.sliceDoc(from, to);

  let result = target;
  try {
    switch (action) {
      case 'formatJson':
        result = JSON.stringify(JSON.parse(target), null, 2);
        break;
      case 'minifyJson':
        result = JSON.stringify(JSON.parse(target));
        break;
      case 'formatXml':
        result = formatXml(target);
        break;
      case 'sortAsc':
        result = target.split('\n').sort((a, b) => a.localeCompare(b, 'zh-CN')).join('\n');
        break;
      case 'sortDesc':
        result = target.split('\n').sort((a, b) => b.localeCompare(a, 'zh-CN')).join('\n');
        break;
      case 'dedupeLines': {
        const seen = new Set();
        result = target.split('\n').filter((l) => (seen.has(l) ? false : (seen.add(l), true))).join('\n');
        break;
      }
      case 'removeEmptyLines':
        result = target.split('\n').filter((l) => l.trim().length > 0).join('\n');
        break;
      case 'trimTrailing':
        result = target.split('\n').map((l) => l.replace(/[ \t]+$/, '')).join('\n');
        break;
      case 'toUpper':
        result = target.toUpperCase();
        break;
      case 'toLower':
        result = target.toLowerCase();
        break;
      case 'base64Encode':
        result = btoa(unescape(encodeURIComponent(target)));
        break;
      case 'base64Decode':
        result = decodeURIComponent(escape(atob(target.trim())));
        break;
      case 'urlEncode':
        result = encodeURIComponent(target);
        break;
      case 'urlDecode':
        result = decodeURIComponent(target);
        break;
      default:
        return;
    }
  } catch (err) {
    postNative('toast', { message: `处理失败：${err?.message || String(err)}` });
    return;
  }

  editorView.dispatch({
    changes: { from, to, insert: result },
  });
  postNative('toast', { message: '处理完成' });
}

// MARK: - View Mode & Appearance Helpers

function setViewMode(mode) {
  state.viewMode = mode;
  document.body.classList.remove('mode-edit', 'mode-split', 'mode-preview');
  document.body.classList.add(`mode-${mode}`);
  editorPane.style.flex = '';
  previewPane.style.flex = '';
  if (mode !== 'edit') {
    renderPreviewNow(editorView.state.doc.toString());
  }
  if (mode !== 'preview') {
    requestAnimationFrame(() => editorView.requestMeasure());
  }
}

function setTheme(isDark) {
  state.isDark = !!isDark;
  document.body.classList.toggle('theme-dark', state.isDark);
  document.body.classList.toggle('theme-light', !state.isDark);
  editorView.dispatch({
    effects: themeCompartment.of(state.isDark ? oneDark : []),
  });
  if (state.viewMode !== 'edit') {
    renderPreviewNow(editorView.state.doc.toString());
  }
}

// MARK: - Public API called from Swift

window.MacPadAPI = {
  loadDocument(opts) {
    // Flush any pending debounced edits from the outgoing tab before switching
    if (contentSyncTimer && state.tabId && state.tabId !== opts.tabId) {
      clearTimeout(contentSyncTimer);
      contentSyncTimer = null;
      const prevText = editorView.state.doc.toString();
      postNative('contentChanged', {
        tabId: state.tabId,
        content: prevText,
        totalLines: editorView.state.doc.lines,
        charCount: prevText.length,
      });
    }
    state.tabId = opts.tabId || '';
    state.language = opts.language || 'plaintext';
    state.fileDir = opts.fileDir || '';
    state.wordWrap = opts.wordWrap !== false;
    state.showWhitespace = !!opts.showWhitespace;
    state.fontSize = opts.fontSize || 14;
    state.isDark = !!opts.isDark;

    document.documentElement.style.setProperty('--editor-font-size', `${state.fontSize}px`);
    document.body.classList.toggle('theme-dark', state.isDark);
    document.body.classList.toggle('theme-light', !state.isDark);

    state.suppressChange = true;
    editorView.setState(
      EditorState.create({
        doc: opts.content || '',
        extensions: [
          lineNumbers(),
          highlightActiveLineGutter(),
          highlightSpecialChars(),
          history(),
          foldGutter(),
          drawSelection(),
          dropCursor(),
          EditorState.allowMultipleSelections.of(true),
          indentOnInput(),
          syntaxHighlighting(defaultHighlightStyle, { fallback: true }),
          bracketMatching(),
          rectangularSelection(),
          crosshairCursor(),
          highlightActiveLine(),
          highlightSelectionMatches(),
          search({ createPanel: () => ({ dom: document.createElement('div') }) }),
          keymap.of([
            indentWithTab,
            ...defaultKeymap,
            ...historyKeymap,
            ...foldKeymap,
          ]),
          languageCompartment.of(getLanguageExtension(state.language)),
          themeCompartment.of(state.isDark ? oneDark : []),
          wrapCompartment.of(state.wordWrap ? EditorView.lineWrapping : []),
          whitespaceCompartment.of(state.showWhitespace ? highlightWhitespace() : []),
          EditorView.updateListener.of((update) => {
            if (update.selectionSet || update.docChanged) {
              emitCursorAndStats(update.state);
            }
            if (update.docChanged && !state.suppressChange) {
              const text = update.state.doc.toString();
              scheduleContentSync(text);
              schedulePreviewRender(text);
              if (!findBar.classList.contains('hidden')) {
                updateSearchQuery(false);
              }
            }
          }),
        ],
      })
    );
    state.suppressChange = false;

    setViewMode(opts.viewMode || 'edit');
    if (state.language === 'markdown' && state.viewMode === 'edit') {
      // Still extract TOC for sidebar even in edit mode
      const { toc } = renderMarkdownDocument(opts.content || '', state.fileDir);
      postNative('tocUpdated', { tabId: state.tabId, toc });
    }
    if (!findBar.classList.contains('hidden')) {
      updateSearchQuery(false);
    }
    emitCursorAndStats(editorView.state);
  },

  setLanguage(langId) {
    state.language = langId;
    editorView.dispatch({ effects: languageCompartment.of(getLanguageExtension(langId)) });
    if (state.viewMode !== 'edit') {
      renderPreviewNow(editorView.state.doc.toString());
    }
  },

  setViewMode(mode) {
    setViewMode(mode);
  },

  setTheme(isDark) {
    setTheme(isDark);
  },

  setFontSize(size) {
    state.fontSize = size;
    document.documentElement.style.setProperty('--editor-font-size', `${size}px`);
  },

  setWordWrap(enabled) {
    state.wordWrap = !!enabled;
    editorView.dispatch({ effects: wrapCompartment.of(state.wordWrap ? EditorView.lineWrapping : []) });
  },

  setShowWhitespace(enabled) {
    state.showWhitespace = !!enabled;
    editorView.dispatch({ effects: whitespaceCompartment.of(state.showWhitespace ? highlightWhitespace() : []) });
  },

  openFind(showReplace) {
    openFindBar(!!showReplace);
  },

  goToLine(lineNumber, column = 1) {
    const doc = editorView.state.doc;
    const clampedLine = Math.max(1, Math.min(doc.lines, Number(lineNumber) || 1));
    const lineObj = doc.line(clampedLine);
    const pos = Math.min(lineObj.to, lineObj.from + Math.max(0, (Number(column) || 1) - 1));
    editorView.dispatch({
      selection: { anchor: pos },
      scrollIntoView: true,
    });
    editorView.focus();
  },

  scrollToHeading(slug, line) {
    if (state.viewMode !== 'edit') {
      const target = previewContent.querySelector(`[id="${CSS.escape(slug)}"]`);
      target?.scrollIntoView({ behavior: 'smooth', block: 'start' });
    }
    if (state.viewMode !== 'preview' && line) {
      window.MacPadAPI.goToLine(line, 1);
    }
  },

  transformText(action) {
    applyTextTransform(action);
  },

  getContent() {
    return editorView.state.doc.toString();
  },

  async exportDocument(format, title) {
    const text = editorView.state.doc.toString();
    const wasHidden = state.viewMode === 'edit';
    if (wasHidden) {
      previewPane.style.cssText = 'display:block !important;position:fixed;left:-99999px;top:0;width:820px;height:auto;overflow:visible;';
    }
    try {
      // Ensure preview is rendered with latest Mermaid SVGs before export
      if (state.language === 'markdown' || state.language === 'csv') {
        await renderPreviewNow(text);
      } else {
        previewContent.innerHTML = `<pre><code>${text.replace(/&/g, '&amp;').replace(/</g, '&lt;')}</code></pre>`;
      }

      if (format === 'docx') {
        const base64 = await exportToDocxBase64(previewContent, title || 'Document');
        postNative('exportReady', { format: 'docx', data: base64, title });
      } else if (format === 'html') {
        const html = exportStandaloneHTML(previewContent, title || 'Document', false);
        postNative('exportReady', { format: 'html', data: html, title });
      } else if (format === 'richText') {
        const payload = await buildRichClipboardPayload(previewContent);
        postNative('exportReady', { format: 'richText', html: payload.html, plain: payload.plain });
      } else if (format === 'pdf') {
        const html = exportStandaloneHTML(previewContent, title || 'Document', false, true);
        postNative('exportReady', { format: 'pdf', data: html, title });
      }
    } finally {
      if (wasHidden) {
        previewPane.style.cssText = '';
      }
    }
  },
};

postNative('webReady', {});
