import { fieldForm, loadMarkdown, make, request } from "./field-editor.js";

// The edit render is parsed offscreen. Each marker locates a DOM range or
// attribute even when several catalog entries have identical visible text.
function snapshot({ html, nonce, fields }) {
  if (!/^[\da-f]{24}$/.test(nonce)) throw new Error("Invalid page editor response");
  const marker = new RegExp("([\uE000\uE002])" + nonce + "\\.(\\d+)[\uE001\uE003]", "g");
  const source = new DOMParser().parseFromString(html, "text/html");
  const placements = [];
  const starts = new Map();
  const walker = source.createTreeWalker(source.documentElement, NodeFilter.SHOW_ELEMENT | NodeFilter.SHOW_TEXT);
  let node = walker.currentNode;
  do {
    if (node.nodeType === Node.ELEMENT_NODE) {
      for (const attr of Array.from(node.attributes)) {
        const ids = new Set();
        const value = attr.value.replace(marker, (_, side, id) => {
          if (side === "\uE000" && fields[id]) ids.add(id);
          return "";
        });
        if (ids.size) {
          attr.value = value;
          for (const id of ids) placements.push({ field: fields[id], element: node, attr: attr.name, value });
        }
      }
      continue;
    }
    const original = node.data;
    let removed = 0;
    node.data = original.replace(marker, (token, side, id, index) => {
      const offset = index - removed;
      removed += token.length;
      if (!fields[id]) return "";
      if (side === "\uE000") starts.set(id, [node, offset]);
      else if (starts.has(id)) {
        const range = source.createRange();
        const start = starts.get(id);
        // Set the range after stripping both markers. Assigning node.data
        // resets the offsets of already-live ranges in that text node.
        placements.push({ field: fields[id], start, end: [node, offset], range });
        starts.delete(id);
      }
      return "";
    });
  } while ((node = walker.nextNode()));
  for (const p of placements) {
    if (!p.range) continue;
    p.range.setStart(...p.start);
    p.range.setEnd(...p.end);
    p.element = p.range.commonAncestorContainer;
    if (p.element.nodeType === Node.TEXT_NODE) p.element = p.element.parentElement;
  }
  return placements;
}

function liveElement(source) {
  if (!source || source.tagName === "HTML") return document.documentElement;
  if (source.id) {
    const found = document.getElementById(source.id);
    if (found && found.tagName === source.tagName) return found;
  }
  const parent = liveElement(source.parentElement);
  if (!parent) return null;
  let index = 0;
  for (let prev = source.previousElementSibling; prev; prev = prev.previousElementSibling) {
    if (prev.tagName === source.tagName) index++;
  }
  const siblings = Array.from(parent.children).filter(el => el.tagName === source.tagName && !el.hasAttribute("data-i18n-chrome"));
  const expected = Array.from(source.parentElement.children).filter(el => el.tagName === source.tagName);
  if (siblings.length !== expected.length) {
    // A conditional or the app's own scripts changed the children. Only
    // bind a uniquely identifiable element in that case.
    const candidates = siblings.filter(el => source.attributes.length > 0 &&
      Array.from(source.attributes).every(attr => el.getAttribute(attr.name) === attr.value));
    return candidates.length === 1 ? candidates[0] : null;
  }
  return siblings[index];
}

// HTML parsing coalesces adjacent text nodes. A boundary is a character offset
// in the gap between two element children, independent of text-node splitting.
function livePoint([source, offset]) {
  const parent = liveElement(source.parentElement);
  if (!parent) return null;
  let gap = 0;
  for (let prev = source.previousSibling; prev; prev = prev.previousSibling) {
    if (prev.nodeType === Node.ELEMENT_NODE) { gap = Array.from(source.parentElement.children).indexOf(prev) + 1; break; }
    if (prev.nodeType === Node.TEXT_NODE) offset += prev.length;
  }
  let elements = 0;
  for (let i = 0; i < parent.childNodes.length; i++) {
    const node = parent.childNodes[i];
    if (node.nodeType === Node.ELEMENT_NODE) {
      if (node.hasAttribute("data-i18n-chrome")) continue;
      if (elements === gap) return offset === 0 ? [parent, i] : null;
      elements++;
    } else if (elements === gap && node.nodeType === Node.TEXT_NODE) {
      if (offset <= node.length) return [node, offset];
      offset -= node.length;
    }
  }
  return elements === gap && offset === 0 ? [parent, parent.childNodes.length] : null;
}

function bind(p) {
  const element = liveElement(p.element);
  if (!element || element.closest("script, style, template, [data-i18n-toggle]")) return null;
  if (p.attr) {
    if (element.getAttribute(p.attr) !== p.value) return null;
    return { ...p, source: p, element };
  }
  const start = livePoint(p.start), end = livePoint(p.end);
  if (!start || !end) return null;
  const range = document.createRange();
  range.setStart(...start);
  range.setEnd(...end);
  if (range.toString() !== p.range.toString()) return null;
  return { ...p, source: p, element, range };
}

const keyOf = f => [f.catalog, f.key, f.locale].join("/");
const fieldLabel = f => "i18n/" + f.catalog + ".json · " + f.key;
function sourceFor(field, model) {
  if (field.exact && model.displayed !== field.locale) {
    return { ...model, text: "", plain: true, displayed: "" };
  }
  if (field.fallback && !model.displayed) return { ...model, ...field.fallback, displayed: field.displayed };
  return model;
}
export async function openEditor(toggle) {
  const prefix = toggle.dataset.prefix;
  const inspect = () => request(location.href, { headers: { "X-Ttrek-I18n-Edit": "placements" } });
  const first = await inspect();
  let references = snapshot(first);
  let placements = references.map(bind).filter(Boolean);
  const toggleLabel = toggle.querySelector("span") || toggle;
  const icon = toggle.querySelector("img");
  const oldLabel = toggleLabel.textContent;
  const copy = first.copy;
  const listeners = new AbortController();
  const layer = make("div");
  layer.dataset.i18nChrome = "";
  layer.className = "i18n-page-tools";
  const status = make("span");
  status.setAttribute("role", "status");
  const other = make("details");
  const catalogs = make("details");
  const controls = make("div");
  controls.dataset.i18nChrome = "";
  controls.className = "i18n-page-controls";
  controls.append(catalogs, other, status);
  toggle.after(controls);
  document.body.append(layer);
  const style = make("link");
  style.rel = "stylesheet";
  style.href = new URL("./page-editor.css", import.meta.url).href;
  style.dataset.i18nChrome = "";
  document.head.append(style);
  let active, refreshing, opening = false, frame;
  document.documentElement.dataset.i18nEditing = "";
  toggle.setAttribute("aria-pressed", "true");
  toggleLabel.textContent = toggle.dataset.done;

  function rect(p) {
    if (p.other) return p.button.getBoundingClientRect();
    if (active?.p === p && active.inline) return active.input.getBoundingClientRect();
    const rects = Array.from(p.range.getClientRects()).filter(r => r.width && r.height);
    return rects.at(-1) || p.element.getBoundingClientRect();
  }

  function position() {
    frame = undefined;
    for (const p of placements) {
      if (p.other) continue;
      const r = rect(p);
      p.button.hidden = !p.element.isConnected || !r.height || r.bottom < 0 || r.top > innerHeight || r.right < 0 || r.left > innerWidth;
      p.button.style.left = Math.max(0, Math.min(innerWidth - 24, r.right + 2)) + "px";
      p.button.style.top = r.top + "px";
    }
    if (active && !active.dialog) {
      positionPanel(active);
    }
  }
  function positionPanel(a) {
    const gap = 18, edge = 8;
    const { panel } = a;
    const anchor = rect(a.p);
    const width = panel.offsetWidth;
    const height = panel.scrollHeight + 2;
    const clampX = x => Math.max(edge, Math.min(innerWidth - width - edge, x));
    let left = clampX(anchor.left + gap);
    let top, available;
    let above = anchor.top - gap - edge;
    let below = innerHeight - edge - anchor.bottom - gap;
    if (Math.max(above, below) < height && (anchor.right + gap + width + edge <= innerWidth || anchor.left >= width + gap + edge)) {
      left = anchor.right + gap + width + edge <= innerWidth ? anchor.right + gap : anchor.left - gap - width;
      available = innerHeight - 2 * edge;
      top = Math.min(anchor.top, innerHeight - edge - Math.min(height, available));
    } else {
      // A long paragraph can span the viewport. Keep the current line clear
      // when the whole field and the controls cannot fit together.
      if (a.inline && Math.max(above, below) < height) {
        const selection = getSelection();
        if (selection.rangeCount && a.input.contains(selection.focusNode)) {
          const caret = document.createRange();
          caret.setStart(selection.focusNode, selection.focusOffset);
          caret.collapse(true);
          const line = caret.getBoundingClientRect();
          if (line.height) {
            above = line.top - gap - edge;
            below = innerHeight - edge - line.bottom - gap;
          }
        }
      }
      const placeBelow = below >= height || below >= above;
      available = Math.max(1, Math.min(innerHeight - 2 * edge, placeBelow ? below : above));
      top = placeBelow ? innerHeight - edge - available : edge + above - Math.min(height, available);
    }
    panel.style.maxHeight = available + "px";
    panel.style.left = left + "px";
    panel.style.top = Math.max(edge, Math.min(innerHeight - edge - Math.min(height, available), top)) + "px";
  }
  function schedule() { if (frame === undefined) frame = requestAnimationFrame(position); }
  const observer = new ResizeObserver(schedule);
  observer.observe(document.body);
  window.addEventListener("resize", schedule, { signal: listeners.signal });
  window.addEventListener("scroll", schedule, { capture: true, signal: listeners.signal });
  document.addEventListener("toggle", schedule, { capture: true, signal: listeners.signal });

  document.addEventListener("selectionchange", () => { if (active?.inline) schedule(); }, { signal: listeners.signal });

  controls.addEventListener("pointerdown", event => {
    if (active && event.target.closest("button, a")) event.preventDefault();
  });
  controls.addEventListener("focusout", () => active?.focusOut?.());

  function catalogLink(name, label) {
    const link = make("a", label);
    link.href = prefix + "/_edit/" + name;
    link.addEventListener("click", async event => {
      if (!active) return;
      event.preventDefault();
      if (await commit()) location.assign(link.href);
    });
    return link;
  }

  function buttons() {
    catalogs.replaceChildren(make("summary", copy.page_catalogs));
    for (const name of [...new Set(references.map(p => p.field.catalog))].sort()) {
      catalogs.append(catalogLink(name, "i18n/" + name + ".json"));
    }
    catalogs.hidden = catalogs.children.length === 1;
    other.replaceChildren(make("summary", copy.other_page_text));
    layer.replaceChildren();
    for (const p of placements) {
      const label = fieldLabel(p.field) + " (" + p.field.locale + ")";
      const button = make("button");
      if (icon) button.append(icon.cloneNode(false));
      button.type = "button";
      button.title = copy.edit_translation.replace("%field%", label);
      button.setAttribute("aria-label", button.title);
      button.setAttribute("aria-pressed", "false");
      button.dataset.catalog = p.field.catalog;
      button.dataset.key = p.field.key;
      button.dataset.locale = p.field.locale;
      button.dataset.displayed = p.field.displayed;
      button.dataset.revision = p.field.revision;
      p.button = button;
      p.other = Boolean(p.attr || p.element.closest("head, option, textarea") ||
        (p.range.collapsed && !p.element.getBoundingClientRect().height));
      if (p.other) {
        button.append(" " + label + (p.attr ? " · " + p.attr : ""));
        other.append(button);
      } else {
        button.className = "i18n-pilcrow";
        layer.append(button);
      }
      button.addEventListener("pointerdown", event => { if (active) event.preventDefault(); });
      button.addEventListener("click", () => select(p).catch(error => { status.textContent = error.message; }));
    }
    other.hidden = other.children.length === 1;
    if (!placements.length) status.textContent = copy.no_editable_text;
    position();
  }

  function dismiss() {
    if (!active) return;
    observer.unobserve(active.panel);
    active.p.button.setAttribute("aria-pressed", "false");
    active.dispose?.();
    if (active.inline) {
      active.input.replaceWith(active.originalNodes);
      // Editing split text nodes. Rebind the live offsets of adjacent fields.
      for (const p of placements) {
        const bound = bind(p.source);
        if (bound) p.range = bound.range;
      }
    }
    if (active.dialog) active.panel.close();
    active.panel.remove();
    active = undefined;
  }

  // Pull the page through its original rendering path after a save. Each
  // occurrence retains its own escaping, Markdown and placeholder substitutions.
  async function refresh(field) {
    const fresh = snapshot(await inspect());
    const matches = p => p.field.catalog === field.catalog && p.field.key === field.key;
    // Match the actual containing element and occurrence within it. A widget
    // changed by application JavaScript may have been skipped by bind().
    const queues = new Map();
    const placementKey = p => [keyOf(p.field), p.attr || ""].join("|");
    for (const p of fresh.filter(matches)) {
      const element = liveElement(p.element);
      if (!element) continue;
      const key = placementKey(p);
      if (!queues.has(element)) queues.set(element, new Map());
      const group = queues.get(element);
      if (!group.has(key)) group.set(key, []);
      group.get(key).push(p);
    }
    for (const old of placements.filter(matches)) {
      const replacement = queues.get(old.element)?.get(placementKey(old))?.shift();
      if (!replacement) continue;
      if (old.attr) old.element.setAttribute(old.attr, replacement.value);
      else {
        old.range.deleteContents();
        old.range.insertNode(document.importNode(replacement.range.cloneContents(), true));
      }
    }
    references = fresh;
    placements = fresh.map(bind).filter(Boolean);
    buttons();
  }

  const draftText = a => a.inline ? a.input.innerText : a.input.value;
  const fieldURL = (p, locale) => prefix + "/_field/" + keyOf({ ...p.field, locale });

  async function saveField(a) {
    const text = draftText(a);
    if (text === a.original) return;
    try {
      a.model = await request(fieldURL(a.p, a.locale), { method: "POST", body: new URLSearchParams({
        csrf: a.model.csrf, revision: a.model.revision, text
      }) });
    } catch (error) {
      a.failed = true;
      if (error.status === 409) {
        const latest = await readField(a.p, a.locale);
        a.model = latest;
        throw new Error(copy.edit_conflict + " " + copy.latest_translation + ": " + latest.text);
      }
      throw error;
    }
    a.original = text;
    a.failed = false;
    a.saved = true;
    a.message.textContent = "";
  }

  async function readField(p, locale) {
    return sourceFor({ ...p.field, locale }, await request(fieldURL(p, locale)));
  }

  async function finish(a, focusButton) {
    const index = placements.indexOf(a.p);
    dismiss();
    if (a.saved) {
      try { refreshing = refresh(a.p.field); await refreshing; }
      catch { status.textContent = copy.refresh_failed; }
      finally { refreshing = undefined; }
    }
    if (focusButton) {
      const replacement = placements[index];
      const button = replacement && keyOf(replacement.field) === keyOf(a.p.field) ? replacement.button : toggle;
      button.focus({ preventScroll: true });
    }
  }

  // A blur, language change and button activation can arrive together.
  // Keep the draft and revision paired until the current action completes.
  async function perform(a, action) {
    if (a.busy) return false;
    a.busy = true;
    a.panel.inert = true;
    if (a.inline) a.input.contentEditable = "false";
    try {
      await action();
      return true;
    } catch (error) {
      a.message.textContent = error.message;
      return false;
    } finally {
      a.busy = false;
      a.panel.inert = false;
      if (a.inline) a.input.contentEditable = "plaintext-only";
      schedule();
    }
  }

  async function commit(explicit = false) {
    const a = active;
    if (!a) return true;
    if (a.closing) return a.closing;
    if (a.failed && !explicit) return false;
    a.closing = perform(a, async () => {
      await saveField(a);
      await finish(a, explicit);
    });
    try { return await a.closing; } finally { a.closing = undefined; }
  }

  async function select(p) {
    if (opening) return;
    if (active?.p === p) { await commit(); return; }
    opening = true;
    try {
      const samePlacement = item => keyOf(item.field) === keyOf(p.field) && item.element === p.element && item.attr === p.attr;
      const occurrence = placements.filter(samePlacement).indexOf(p);
      if (active && !(await commit())) return;
      if (refreshing) await refreshing;
      p = placements.filter(samePlacement)[occurrence];
      if (!p) return;
      const model = await readField(p, p.field.locale);
      const rich = !model.plain && model.rich ? await loadMarkdown(model.markdown_bundle) : null;
      openField(p, model, !model.plain, rich);
    } finally { opening = false; }
  }

  function openField(p, model, dialog, rich, draft = model.text) {
    const panel = make(dialog ? "dialog" : "div");
    panel.className = dialog ? "i18n-field-dialog" : "i18n-inline-field";
    panel.dataset.i18nChrome = "";
    const a = { p, panel, dialog, inline: !dialog && !p.other };
    active = a;
    p.button.setAttribute("aria-pressed", "true");
    panel.setAttribute("aria-label", fieldLabel(p.field));
    document.body.append(panel);
    if (dialog) {
      panel.addEventListener("cancel", event => { event.preventDefault(); cancelEdit(a); });
      panel.showModal();
    } else {
      panel.setAttribute("role", "region");
      observer.observe(panel);
      // Some browsers blur contenteditable on pointerdown before a link or
      // button receives focus. Keep it alive until the click chooses an action.
      panel.addEventListener("pointerdown", event => {
        if (event.target.closest("button, a")) event.preventDefault();
      });
      const focusOut = () => queueMicrotask(() => {
        const target = document.activeElement;
        if (active === a && !a.busy && !panel.contains(target) && target !== a.input &&
            target !== p.button && !controls.contains(target)) void commit();
      });
      panel.addEventListener("focusout", focusOut);
      a.focusOut = focusOut;
    }
    renderField(a, p.field.locale, model, draft, rich);
    if (!dialog) position();
    focusField(a);
    if (a.inline) getSelection().selectAllChildren(a.input);
    else if (!dialog) a.input.select();
    return a;
  }

  function focusField(a) {
    (a.input.hidden ? a.panel.querySelector("[contenteditable=true]") : a.input)?.focus();
  }

  function cancelEdit(a) {
    if (!a.busy) void finish(a, true);
  }

  function textInput(a, draft) {
    if (!a.inline) {
      const input = make("textarea");
      input.rows = a.dialog ? 8 : 2;
      input.value = draft;
      return input;
    }
    const p = a.p;
    const range = p.range.cloneRange();
    // Keep the typography of a plain prose slot's rendered paragraph.
    const children = range.cloneContents().children;
    if (children.length === 1 && children[0].tagName === "P") {
      const paragraph = Array.from(p.element.querySelectorAll("p")).find(el => range.intersectsNode(el));
      if (paragraph) range.selectNodeContents(paragraph);
    }
    const input = make("span", draft);
    input.className = "i18n-editable";
    input.contentEditable = "plaintext-only";
    input.setAttribute("role", "textbox");
    input.setAttribute("aria-multiline", "true");
    input.addEventListener("input", schedule);
    input.addEventListener("click", event => { event.preventDefault(); event.stopPropagation(); });
    input.addEventListener("focusout", a.focusOut);
    a.originalNodes = range.extractContents();
    range.insertNode(input);
    return input;
  }

  function renderField(a, locale, model, draft, rich) {
    a.dispose?.();
    const { p, panel, dialog } = a;
    a.locale = locale;
    a.model = model;
    a.original = model.text;
    a.failed = false;
    const input = textInput(a, draft);
    a.input = input;
    const links = [catalogLink(p.field.catalog, copy.open_catalog)];
    if (!dialog) {
      const full = make("button", copy.full_editor);
      full.type = "button";
      full.addEventListener("click", () => perform(a, async () => {
        const library = model.rich ? await loadMarkdown(model.markdown_bundle) : null;
        const draft = draftText(a);
        const message = a.message.textContent;
        dismiss();
        const modal = openField(p, a.model, true, library, draft);
        modal.original = a.original;
        modal.failed = a.failed;
        modal.message.textContent = message;
      }));
      links.push(full);
    }
    const { form, message, dispose } = fieldForm(panel, {
      field: p.field, locale, model, copy, input, inline: a.inline, full: dialog, rich, links,
      save: () => commit(true), cancel: () => cancelEdit(a),
      switchLocale: async next => {
        if (a.failed) return;
        const changed = await perform(a, async () => {
          await saveField(a);
          const translation = await readField(p, next);
          renderField(a, next, translation, translation.text, rich);
        });
        if (changed) panel.querySelector(".i18n-language select").focus();
      }
    });
    a.message = message;
    a.dispose = dispose;
    function escape(event) {
      if (event.key === "Escape" && !event.defaultPrevented && !event.target.closest("dialog[open] dialog")) {
        event.preventDefault();
        event.stopPropagation();
        cancelEdit(a);
      }
    }
    form.addEventListener("keydown", escape);
    if (a.inline) input.addEventListener("keydown", escape);
  }

  buttons();
  return { async close() {
    if (opening || (active && !(await commit()))) return false;
    if (refreshing) await refreshing;
    listeners.abort();
    observer.disconnect();
    cancelAnimationFrame(frame);
    layer.remove();
    controls.remove();
    style.remove();
    delete document.documentElement.dataset.i18nEditing;
    toggle.setAttribute("aria-pressed", "false");
    toggleLabel.textContent = oldLabel;
    return true;
  }};
}
