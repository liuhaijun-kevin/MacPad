import {
  Document,
  Packer,
  Paragraph,
  TextRun,
  HeadingLevel,
  Table,
  TableRow,
  TableCell,
  ImageRun,
  WidthType,
  BorderStyle,
  ShadingType,
  AlignmentType,
} from 'docx';

// Render SVG element to PNG Uint8Array + pixel dimensions via offscreen Canvas
async function svgElementToPng(svgEl) {
  const clone = svgEl.cloneNode(true);
  if (!clone.getAttribute('xmlns')) {
    clone.setAttribute('xmlns', 'http://www.w3.org/2000/svg');
  }
  const rect = svgEl.getBoundingClientRect();
  const vb = svgEl.viewBox?.baseVal;
  let width = Math.ceil((rect.width > 20 ? rect.width : 0) || (vb?.width > 20 ? vb.width : 0) || parseFloat(svgEl.getAttribute('width')) || 640);
  let height = Math.ceil((rect.height > 20 ? rect.height : 0) || (vb?.height > 20 ? vb.height : 0) || parseFloat(svgEl.getAttribute('height')) || 320);
  if (width < 20) width = 640;
  if (height < 20) height = 320;
  clone.setAttribute('width', String(width));
  clone.setAttribute('height', String(height));

  const xml = new XMLSerializer().serializeToString(clone);
  const svgUrl = 'data:image/svg+xml;charset=utf-8,' + encodeURIComponent(xml);

  return new Promise((resolve) => {
    const img = new Image();
    img.onload = () => {
      const scale = 2;
      const canvas = document.createElement('canvas');
      canvas.width = width * scale;
      canvas.height = height * scale;
      const ctx = canvas.getContext('2d');
      ctx.fillStyle = '#ffffff';
      ctx.fillRect(0, 0, canvas.width, canvas.height);
      ctx.scale(scale, scale);
      ctx.drawImage(img, 0, 0, width, height);
      canvas.toBlob((blob) => {
        if (!blob) return resolve(null);
        blob.arrayBuffer().then((buf) => {
          resolve({ bytes: new Uint8Array(buf), width, height, dataUrl: canvas.toDataURL('image/png') });
        });
      }, 'image/png');
    };
    img.onerror = () => resolve(null);
    img.src = svgUrl;
  });
}

function collectInlineRuns(node, style = {}) {
  const runs = [];
  for (const child of node.childNodes) {
    if (child.nodeType === Node.TEXT_NODE) {
      const text = child.textContent;
      if (text) {
        runs.push(
          new TextRun({
            text,
            bold: !!style.bold,
            italics: !!style.italics,
            strike: !!style.strike,
            font: style.code ? 'Menlo' : 'PingFang SC',
            size: style.code ? 19 : 21,
            color: style.link ? '0969DA' : style.color,
            shading: style.code ? { type: ShadingType.CLEAR, color: 'auto', fill: 'F0F2F5' } : undefined,
          })
        );
      }
    } else if (child.nodeType === Node.ELEMENT_NODE) {
      const tag = child.tagName.toLowerCase();
      if (tag === 'br') {
        runs.push(new TextRun({ break: 1 }));
      } else if (tag === 'strong' || tag === 'b') {
        runs.push(...collectInlineRuns(child, { ...style, bold: true }));
      } else if (tag === 'em' || tag === 'i') {
        runs.push(...collectInlineRuns(child, { ...style, italics: true }));
      } else if (tag === 'del' || tag === 's') {
        runs.push(...collectInlineRuns(child, { ...style, strike: true }));
      } else if (tag === 'code') {
        runs.push(...collectInlineRuns(child, { ...style, code: true }));
      } else if (tag === 'a') {
        runs.push(...collectInlineRuns(child, { ...style, link: true }));
      } else if (tag === 'input' && child.type === 'checkbox') {
        runs.push(new TextRun({ text: child.checked ? '☑ ' : '☐ ', font: 'PingFang SC', size: 21 }));
      } else {
        runs.push(...collectInlineRuns(child, style));
      }
    }
  }
  return runs;
}

const HEADING_LEVELS = {
  h1: HeadingLevel.HEADING_1,
  h2: HeadingLevel.HEADING_2,
  h3: HeadingLevel.HEADING_3,
  h4: HeadingLevel.HEADING_4,
  h5: HeadingLevel.HEADING_5,
  h6: HeadingLevel.HEADING_6,
};

async function domNodesToDocxBlocks(container) {
  const blocks = [];

  for (const el of container.children) {
    const tag = el.tagName.toLowerCase();

    if (HEADING_LEVELS[tag]) {
      blocks.push(
        new Paragraph({
          heading: HEADING_LEVELS[tag],
          spacing: { before: 240, after: 120 },
          children: collectInlineRuns(el, { bold: true }),
        })
      );
    } else if (tag === 'p') {
      blocks.push(
        new Paragraph({
          spacing: { after: 140 },
          children: collectInlineRuns(el),
        })
      );
    } else if (tag === 'ul' || tag === 'ol') {
      let num = 1;
      for (const li of el.children) {
        if (li.tagName.toLowerCase() !== 'li') continue;
        const prefix = tag === 'ol' ? `${num++}. ` : '• ';
        const hasCheckbox = !!li.querySelector('input[type="checkbox"]');
        const runs = hasCheckbox
          ? collectInlineRuns(li)
          : [new TextRun({ text: prefix, font: 'PingFang SC', size: 21 }), ...collectInlineRuns(li)];
        blocks.push(
          new Paragraph({
            indent: { left: 360 },
            spacing: { after: 80 },
            children: runs,
          })
        );
      }
    } else if (tag === 'blockquote' || el.classList.contains('markdown-alert')) {
      const text = el.innerText.trim();
      blocks.push(
        new Paragraph({
          indent: { left: 240 },
          spacing: { before: 100, after: 140 },
          shading: { type: ShadingType.CLEAR, color: 'auto', fill: 'F6F8FA' },
          border: {
            left: { style: BorderStyle.SINGLE, size: 18, color: '0969DA', space: 8 },
          },
          children: text.split('\n').flatMap((line, idx) =>
            idx === 0
              ? [new TextRun({ text: line, font: 'PingFang SC', size: 20, color: '444C56' })]
              : [new TextRun({ break: 1 }), new TextRun({ text: line, font: 'PingFang SC', size: 20, color: '444C56' })]
          ),
        })
      );
    } else if (el.classList.contains('code-block-wrap') || tag === 'pre') {
      const codeEl = el.querySelector('code') || el;
      const codeLines = (codeEl.textContent || '').replace(/\n$/, '').split('\n');
      blocks.push(
        new Paragraph({
          spacing: { before: 100, after: 140 },
          shading: { type: ShadingType.CLEAR, color: 'auto', fill: 'F4F6F8' },
          border: {
            top: { style: BorderStyle.SINGLE, size: 4, color: 'D8DEE4', space: 4 },
            bottom: { style: BorderStyle.SINGLE, size: 4, color: 'D8DEE4', space: 4 },
            left: { style: BorderStyle.SINGLE, size: 4, color: 'D8DEE4', space: 6 },
            right: { style: BorderStyle.SINGLE, size: 4, color: 'D8DEE4', space: 6 },
          },
          children: codeLines.flatMap((line, idx) =>
            idx === 0
              ? [new TextRun({ text: line || ' ', font: 'Menlo', size: 18, color: '24292F' })]
              : [new TextRun({ break: 1 }), new TextRun({ text: line || ' ', font: 'Menlo', size: 18, color: '24292F' })]
          ),
        })
      );
    } else if (el.classList.contains('mermaid-container')) {
      const svg = el.querySelector('svg');
      if (svg) {
        const png = await svgElementToPng(svg);
        if (png) {
          const maxW = 560;
          const ratio = png.width > maxW ? maxW / png.width : 1;
          blocks.push(
            new Paragraph({
              alignment: AlignmentType.CENTER,
              spacing: { before: 120, after: 160 },
              children: [
                new ImageRun({
                  data: png.bytes,
                  transformation: {
                    width: Math.round(png.width * ratio),
                    height: Math.round(png.height * ratio),
                  },
                  type: 'png',
                }),
              ],
            })
          );
          continue;
        }
      }
      blocks.push(new Paragraph({ children: [new TextRun({ text: el.innerText.trim(), font: 'Menlo', size: 18 })] }));
    } else if (tag === 'table' || el.classList.contains('csv-table-wrap') || el.classList.contains('frontmatter-card')) {
      const tbl = tag === 'table' ? el : el.querySelector('table');
      if (!tbl) continue;
      const trNodes = tbl.querySelectorAll('tr');
      const rows = [];
      for (const tr of trNodes) {
        const cells = [];
        for (const td of tr.children) {
          const isHeader = td.tagName.toLowerCase() === 'th';
          cells.push(
            new TableCell({
              shading: isHeader ? { type: ShadingType.CLEAR, color: 'auto', fill: 'EEF2F6' } : undefined,
              margins: { top: 80, bottom: 80, left: 120, right: 120 },
              children: [
                new Paragraph({
                  children: collectInlineRuns(td, { bold: isHeader }),
                }),
              ],
            })
          );
        }
        if (cells.length) rows.push(new TableRow({ children: cells }));
      }
      if (rows.length) {
        blocks.push(
          new Table({
            width: { size: 100, type: WidthType.PERCENTAGE },
            rows,
          })
        );
        blocks.push(new Paragraph({ spacing: { after: 100 }, children: [] }));
      }
    } else if (tag === 'hr') {
      blocks.push(
        new Paragraph({
          border: { bottom: { style: BorderStyle.SINGLE, size: 6, color: 'D0D7DE', space: 4 } },
          spacing: { before: 120, after: 120 },
          children: [],
        })
      );
    } else {
      const txt = el.innerText?.trim();
      if (txt) {
        blocks.push(new Paragraph({ spacing: { after: 120 }, children: [new TextRun({ text: txt, font: 'PingFang SC', size: 21 })] }));
      }
    }
  }

  return blocks.length ? blocks : [new Paragraph({ children: [new TextRun({ text: ' ' })] })];
}

export async function exportToDocxBase64(previewEl, title = 'Document') {
  const children = await domNodesToDocxBlocks(previewEl);
  const doc = new Document({
    title,
    creator: 'MacPad',
    sections: [
      {
        properties: {
          page: {
            margin: { top: 1134, right: 1134, bottom: 1134, left: 1134 },
          },
        },
        children,
      },
    ],
  });
  return Packer.toBase64String(doc);
}

export function exportStandaloneHTML(previewEl, title = 'Document', isDark = false, includeLocalKatex = false) {
  const clone = previewEl.cloneNode(true);
  clone.querySelectorAll('.code-copy-btn').forEach((b) => b.remove());
  const katexLink = includeLocalKatex ? '<link rel="stylesheet" href="katex/katex.min.css" />' : '';
  const css = `
    body { max-width: 900px; margin: 36px auto; padding: 0 24px 64px; font-family: -apple-system, BlinkMacSystemFont, "PingFang SC", sans-serif; line-height: 1.75; color: ${isDark ? '#e6edf3' : '#1f2328'}; background: ${isDark ? '#16181d' : '#ffffff'}; }
    h1, h2 { border-bottom: 1px solid ${isDark ? '#30363d' : '#d8dee4'}; padding-bottom: 0.3em; }
    table { border-collapse: separate; border-spacing: 0; width: 100%; margin: 1em 0; border: 1px solid ${isDark ? '#30363d' : '#e5e7eb'}; border-radius: 10px; overflow: hidden; }
    th, td { border-right: 1px solid ${isDark ? '#30363d' : '#e5e7eb'}; border-bottom: 1px solid ${isDark ? '#30363d' : '#e5e7eb'}; padding: 8px 12px; text-align: left; }
    th:last-child, td:last-child { border-right: none; }
    tr:last-child td { border-bottom: none; }
    th { background: ${isDark ? '#1e2128' : '#f7f8fa'}; font-weight: 600; }
    pre { background: ${isDark ? '#1e222a' : '#f6f7f9'}; padding: 12px 14px; border-radius: 8px; overflow-x: auto; font-family: "SF Mono", Menlo, monospace; font-size: 13px; }
    code { font-family: "SF Mono", Menlo, monospace; background: ${isDark ? '#1e222a' : '#f6f7f9'}; padding: 2px 5px; border-radius: 4px; }
    pre code { background: transparent; padding: 0; }
    blockquote, .markdown-alert { border-left: 3.5px solid #2563eb; background: ${isDark ? '#1e2128' : '#f7f8fa'}; padding: 10px 14px; border-radius: 10px; margin: 1em 0; }
    .mermaid-container { text-align: center; margin: 1em 0; padding: 14px; border: 1px solid ${isDark ? '#30363d' : '#e5e7eb'}; border-radius: 12px; }
    .code-block-header { font-size: 11px; color: #6e7781; padding: 6px 12px; border-bottom: 1px solid ${isDark ? '#30363d' : '#e5e7eb'}; }
    .code-block-wrap { border: 1px solid ${isDark ? '#30363d' : '#e5e7eb'}; border-radius: 10px; overflow: hidden; margin: 1em 0; }
  `;
  return `<!DOCTYPE html><html lang="zh-CN"><head><meta charset="UTF-8"><title>${title.replace(/</g, '&lt;')}</title>${katexLink}<style>${css}</style></head><body>${clone.innerHTML}</body></html>`;
}

export async function buildRichClipboardPayload(previewEl) {
  const clone = previewEl.cloneNode(true);
  clone.querySelectorAll('.code-copy-btn').forEach((b) => b.remove());

  // Convert Mermaid SVGs to inline PNG images so WeChat / Feishu / Word paste renders them
  const origMermaids = previewEl.querySelectorAll('.mermaid-container svg');
  const cloneMermaids = clone.querySelectorAll('.mermaid-container');
  for (let i = 0; i < cloneMermaids.length; i++) {
    const svg = origMermaids[i];
    if (svg) {
      const png = await svgElementToPng(svg);
      if (png?.dataUrl) {
        cloneMermaids[i].innerHTML = `<img src="${png.dataUrl}" style="max-width:100%;height:auto;" />`;
      }
    }
  }

  // Inline key visual styles for rich paste destinations (Feishu, DingTalk, WeChat, Mail, Word)
  clone.querySelectorAll('table').forEach((t) => {
    t.setAttribute('style', 'border-collapse:collapse;width:100%;margin:12px 0;font-size:14px;');
  });
  clone.querySelectorAll('th').forEach((th) => {
    th.setAttribute('style', 'border:1px solid #d0d7de;padding:6px 10px;background:#f6f8fa;font-weight:600;text-align:left;');
  });
  clone.querySelectorAll('td').forEach((td) => {
    td.setAttribute('style', 'border:1px solid #d0d7de;padding:6px 10px;text-align:left;');
  });
  clone.querySelectorAll('pre').forEach((pre) => {
    pre.setAttribute('style', 'background:#f6f8fa;padding:10px 12px;border-radius:6px;font-family:Menlo,Consolas,monospace;font-size:13px;white-space:pre-wrap;');
  });
  clone.querySelectorAll('blockquote, .markdown-alert').forEach((bq) => {
    bq.setAttribute('style', 'border-left:4px solid #0969da;background:#f6f8fa;padding:8px 12px;margin:10px 0;color:#444c56;');
  });

  const html = `<div style="font-family:-apple-system,BlinkMacSystemFont,'PingFang SC',sans-serif;font-size:15px;line-height:1.7;color:#1f2328;">${clone.innerHTML}</div>`;
  const plain = previewEl.innerText || '';
  return { html, plain };
}
