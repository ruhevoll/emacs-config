// Persistent TeX-to-SVG render server for org-mode LaTeX previews.
// Started/managed by lisp/init-org-mathjax.el. Line-delimited JSON over
// stdin/stdout: one request in, one response out, never exits on a bad
// fragment (per-request errors are caught and reported, not fatal).
//
// Request:  {"id": ..., "tex": "...", "display": bool, "fg": "#rrggbb", "bg": "#rrggbb"|null, "scale": px-per-viewbox-unit|null}
// Response: {"id": ..., "svg": "..."} or {"id": ..., "error": "..."}
//
// `scale' matters: MathJax's own <svg> width/height come out in
// font-relative "ex" units, not absolute pixels, so left alone every
// preview would render at whatever librsvg's default ex-to-px guess is
// -- fixed and arbitrary, unrelated to the buffer's actual font size or
// display DPI (this is what init-org.el's `my/org-latex-preview-scale'
// computes for the dvisvgm path; the Emacs side sends the equivalent
// here). When given, the viewBox's own width/height (its *content*
// size, in MathJax's internal units) are rescaled to absolute pixels,
// so taller constructs (matrices, etc.) still come out proportionally
// taller in real terms -- same as real typeset math -- rather than
// every fragment being forced to one flat size.

const readline = require('readline');
const { mathjax } = require('mathjax-full/js/mathjax.js');
const { TeX } = require('mathjax-full/js/input/tex.js');
const { SVG } = require('mathjax-full/js/output/svg.js');
const { liteAdaptor } = require('mathjax-full/js/adaptors/liteAdaptor.js');
const { RegisterHTMLHandler } = require('mathjax-full/js/handlers/html.js');
const { AllPackages } = require('mathjax-full/js/input/tex/AllPackages.js');

const adaptor = liteAdaptor();
RegisterHTMLHandler(adaptor);
const tex = new TeX({ packages: AllPackages });
const svgOutput = new SVG({ fontCache: 'none' });
const html = mathjax.document('', { InputJax: tex, OutputJax: svgOutput });

// MathJax's `outerHTML` wraps the real <svg> in a non-SVG <mjx-container>
// custom element -- Emacs's image display needs a standalone, valid SVG
// document, so pull just the <svg>...</svg> subtree out.
function extractSvg(outerHtml) {
  const start = outerHtml.indexOf('<svg');
  const end = outerHtml.lastIndexOf('</svg>');
  if (start === -1 || end === -1) return null;
  return outerHtml.slice(start, end + '</svg>'.length);
}

// MathJax's glyph paths use stroke/fill="currentColor" throughout, so
// setting `color` once on the <svg> root (via a style attribute) recolors
// every glyph -- no need to rewrite each path's fill/stroke individually.
// A background <rect> is inserted (sized to the viewBox, drawn first so
// everything else layers on top) only when BG is given, mirroring how
// `org-create-formula-image` bakes in a matching background via
// `\pagecolor{}` today rather than leaving the image transparent -- an
// inline preview sitting directly in a themed buffer needs that, or it
// reads as a mismatched rectangle rather than blending in.
function colorize(svgText, fg, bg) {
  // MathJax's own <svg> already carries a style="vertical-align: ...;"
  // attribute -- MERGE into it, don't add a second style="..." attribute.
  // Two attributes with the same name on one element is invalid XML,
  // which made librsvg refuse to parse the file at all (confirmed via a
  // real XML parser: "duplicate attribute"), and Emacs shows an empty
  // box in place of an image that failed to decode -- not a rendering
  // glitch, a hard parse failure.
  let out = /^<svg [^>]*\bstyle="/.test(svgText)
    ? svgText.replace(/(^<svg [^>]*\bstyle=")/, `$1color:${fg};`)
    : svgText.replace(/^<svg /, `<svg style="color:${fg}" `);
  if (bg) {
    const m = out.match(/viewBox="([-\d.]+) ([-\d.]+) ([-\d.]+) ([-\d.]+)"/);
    if (m) {
      const [, x, y, w, h] = m;
      const rect = `<rect x="${x}" y="${y}" width="${w}" height="${h}" fill="${bg}"/>`;
      out = out.replace(/(<svg[^>]*>)/, `$1${rect}`);
    }
  }
  return out;
}

// Replace the "Nex" width/height with absolute "Npx" sized from the
// viewBox's own content dimensions * SCALE (px per viewBox unit) --
// leaves the viewBox itself untouched (it defines internal coordinate
// space, not display size), only the outer width/height attributes
// that actually control the rendered pixel size.
function setAbsoluteSize(svgText, scale) {
  if (!scale) return svgText;
  const m = svgText.match(/viewBox="[-\d.]+ [-\d.]+ ([-\d.]+) ([-\d.]+)"/);
  if (!m) return svgText;
  const w = (parseFloat(m[1]) * scale).toFixed(2);
  const h = (parseFloat(m[2]) * scale).toFixed(2);
  return svgText
    .replace(/width="[^"]+"/, `width="${w}px"`)
    .replace(/height="[^"]+"/, `height="${h}px"`);
}

function handleRequest(req) {
  const { id, tex: source, display, fg, bg, scale } = req;
  try {
    if (typeof source !== 'string' || !source.length) {
      throw new Error('missing "tex" field');
    }
    const node = html.convert(source, { display: !!display });
    const outer = adaptor.outerHTML(node);
    const svgOnly = extractSvg(outer);
    if (!svgOnly) throw new Error('no <svg> in MathJax output');
    const sized = setAbsoluteSize(svgOnly, scale);
    return { id, svg: colorize(sized, fg || '#000000', bg || null) };
  } catch (e) {
    return { id, error: String((e && e.message) || e) };
  }
}

const rl = readline.createInterface({ input: process.stdin, terminal: false });
rl.on('line', (line) => {
  line = line.trim();
  if (!line) return;
  let req;
  try {
    req = JSON.parse(line);
  } catch (e) {
    process.stdout.write(JSON.stringify({ error: 'bad JSON request' }) + '\n');
    return;
  }
  process.stdout.write(JSON.stringify(handleRequest(req)) + '\n');
});

process.stdin.on('end', () => process.exit(0));
