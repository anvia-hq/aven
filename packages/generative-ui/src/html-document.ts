import type { HtmlPreviewDocumentOptions } from "./types";

export const HTML_PREVIEW_CSP =
  "default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'; img-src data: blob:; font-src data:; media-src data:; connect-src 'none'; frame-src 'none'; form-action 'none'";

export const HTML_PREVIEW_THEME_VAR_KEYS = [
  "background",
  "foreground",
  "card",
  "card-foreground",
  "muted",
  "muted-foreground",
  "border",
  "primary",
  "primary-foreground",
  "accent",
  "accent-foreground",
  "radius",
] as const;

const SAFE_CSS_VALUE = /^[A-Za-z0-9#(),.%\s/_-]+$/;
const UNSAFE_CSS_FN = /(?:url|expression)\s*\(/i;

function sanitizeCssValue(value: string): string | null {
  const trimmed = value.trim();

  if (
    !trimmed ||
    trimmed.length > 160 ||
    !SAFE_CSS_VALUE.test(trimmed) ||
    UNSAFE_CSS_FN.test(trimmed)
  ) {
    return null;
  }

  return trimmed;
}

function buildThemeCss(dark: boolean, themeVars: Record<string, string> | undefined): string {
  const lines = [`color-scheme:${dark ? "dark" : "light"};`];

  if (themeVars) {
    for (const key of HTML_PREVIEW_THEME_VAR_KEYS) {
      const raw = themeVars[key];

      if (!raw) continue;

      const safe = sanitizeCssValue(raw);

      if (safe) lines.push(`--aven-${key}:${safe};`);
    }
  }

  return `:root{${lines.join("")}}*,*::before,*::after{box-sizing:border-box}html{margin:0;padding:0;height:auto;background:transparent}body{margin:0;padding:0;display:flow-root;width:100%;height:fit-content;min-height:0;background:transparent;color:var(--aven-foreground,inherit);font-family:system-ui,-apple-system,BlinkMacSystemFont,"Segoe UI",sans-serif;-webkit-font-smoothing:antialiased}`;
}

function buildBridgeScript(token: string): string {
  const encodedToken = JSON.stringify(token).replaceAll("<", "\\u003c");
  return `(()=>{const T=${encodedToken};let lastH=0;let lastW=0;let lastIW=0;const measure=()=>{const de=document.documentElement;const b=document.body;const rectH=b?Math.ceil(b.getBoundingClientRect().height):0;const h=Math.ceil(Math.max(rectH,b?b.scrollHeight:0));const sw=Math.ceil(Math.max(de?de.scrollWidth:0,b?b.scrollWidth:0));const iw=Math.ceil(window.innerWidth||0);if(h>0&&(h!==lastH||sw!==lastW||iw!==lastIW)){lastH=h;lastW=sw;lastIW=iw;parent.postMessage({type:"aven:resize",token:T,height:h,scrollWidth:sw,innerWidth:iw},"*")}};window.aven=Object.freeze({sendMessage(prompt){if(typeof prompt==="string"&&prompt.trim())parent.postMessage({type:"aven:send_message",token:T,prompt:prompt.trim()},"*")}});window.addEventListener("message",(e)=>{const d=e.data;if(!d||d.token!==T||d.type!=="aven:theme")return;const r=document.documentElement;r.classList.toggle("dark",Boolean(d.dark));r.style.colorScheme=d.dark?"dark":"light";if(d.vars&&typeof d.vars==="object"){for(const[k,v]of Object.entries(d.vars)){if(typeof v==="string")r.style.setProperty("--aven-"+k,v)}}measure()});const start=()=>{measure();if(typeof ResizeObserver==="function"){const ro=new ResizeObserver(measure);if(document.documentElement)ro.observe(document.documentElement);if(document.body)ro.observe(document.body)}if(typeof MutationObserver==="function"&&document.body){new MutationObserver(measure).observe(document.body,{subtree:true,childList:true,attributes:true,characterData:true})}setTimeout(measure,60);setTimeout(measure,250)};if(document.readyState==="loading"){document.addEventListener("DOMContentLoaded",start)}else{start()}window.addEventListener("load",measure);window.addEventListener("resize",measure)})();`;
}

function stripDisallowedHeadTags(html: string): string {
  return html
    .replace(/<meta\b[^>]*http-equiv\s*=\s*["']?content-security-policy["']?[^>]*>/gi, "")
    .replace(/<meta\b[^>]*http-equiv\s*=\s*["']?refresh["']?[^>]*>/gi, "")
    .replace(/<base\b[^>]*>/gi, "");
}

function applyDarkClass(htmlOpenTag: string, dark: boolean): string {
  if (!dark) return htmlOpenTag;

  if (/\bclass\s*=\s*"([^"]*)"/i.test(htmlOpenTag)) {
    return htmlOpenTag.replace(/\bclass\s*=\s*"([^"]*)"/i, (match, classes: string) =>
      /\bdark\b/.test(classes) ? match : `class="${classes ? `${classes} ` : ""}dark"`,
    );
  }

  if (/\bclass\s*=\s*'([^']*)'/i.test(htmlOpenTag)) {
    return htmlOpenTag.replace(/\bclass\s*=\s*'([^']*)'/i, (match, classes: string) =>
      /\bdark\b/.test(classes) ? match : `class='${classes ? `${classes} ` : ""}dark'`,
    );
  }

  return htmlOpenTag.replace(/^<html\b/i, '<html class="dark"');
}

const HEAD_PROLOG = /^((?:<!doctype\b[^>]*>\s*)?)(<html\b[^>]*>)(\s*<head\b[^>]*>)/i;
const HTML_PROLOG = /^((?:<!doctype\b[^>]*>\s*)?)(<html\b[^>]*>)/i;

export function prepareHtmlPreviewDocument(options: HtmlPreviewDocumentOptions): string {
  const dark = Boolean(options.dark);
  const cleaned = stripDisallowedHeadTags(options.html).trim();
  const injectedHead = `<meta charset="utf-8"><meta http-equiv="Content-Security-Policy" content="${HTML_PREVIEW_CSP}"><style id="aven-preview-theme">${buildThemeCss(dark, options.themeVars)}</style><script>${buildBridgeScript(options.token)}</script>`;

  const headMatch = HEAD_PROLOG.exec(cleaned);

  if (headMatch) {
    const [full, doctype, htmlTag, headTag] = headMatch;
    return `${doctype}${applyDarkClass(htmlTag!, dark)}${headTag}${injectedHead}${cleaned.slice(full.length)}`;
  }

  const htmlMatch = HTML_PROLOG.exec(cleaned);

  if (htmlMatch) {
    const [full, doctype, htmlTag] = htmlMatch;
    return `${doctype}${applyDarkClass(htmlTag!, dark)}<head>${injectedHead}</head>${cleaned.slice(full.length)}`;
  }

  return `<!doctype html><html${dark ? ' class="dark"' : ""}><head>${injectedHead}</head><body>${cleaned}</body></html>`;
}
