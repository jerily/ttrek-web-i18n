import { fieldForm, loadMarkdown, make, request } from "./field-editor.js";

const form = document.querySelector("[data-catalog-form]");
if (form) setupCatalog(form);

// A catalog keeps compact textareas even after its rich dialog closes.
function watchCatalogAttachments(form, { requiresSourceMode, imageSyntax }) {
  const picker = form.querySelector('[data-file-selection][name="attachment"]')?.closest("[data-files-picker]");
  const feedback = form.querySelector("[data-image-feedback]");
  const known = new Set();
  function selectedURLs() {
    const selected = new Set();
    for (const row of form.querySelectorAll("[data-attached-file]")) {
      known.add(row.dataset.url);
      if (!row.querySelector('[name="remove_attachment"]')?.checked) selected.add(row.dataset.url);
    }
    for (const file of picker?.getSelectedFiles?.() || []) {
      known.add(file.url);
      selected.add(file.url);
    }
    return selected;
  }
  selectedURLs();
  form.addEventListener("change", () => { selectedURLs(); feedback.hidden = true; });
  form.addEventListener("submit", event => {
    const selected = selectedURLs();
    if (selected.size === known.size) return;
    for (const field of form.querySelectorAll("textarea[data-format]")) {
      if (requiresSourceMode(field.value, known)) continue;
      for (const match of field.value.matchAll(new RegExp(imageSyntax, "g"))) {
        if (known.has(match[2]) && !selected.has(match[2])) {
          event.preventDefault();
          feedback.hidden = false;
          feedback.focus();
          return;
        }
      }
    }
  });
}

function setupCatalog(form) {
  const markdown = form.dataset.markdownBundle ? JSON.parse(form.dataset.markdownBundle) : null;
  const copy = form.querySelector("[data-editor-copy]").dataset;
  const error = form.querySelector("[data-catalog-error]");
  const formats = new WeakMap();
  let dialog, dispose, openRequest = 0;
  const fieldSelector = "textarea[data-format]";

  for (const field of form.querySelectorAll(fieldSelector)) {
    formats.set(field, { text: field.value, plain: field.dataset.format === "plain" });
  }
  for (const button of form.querySelectorAll("[data-open-field]")) button.hidden = false;
  if (markdown && form.querySelector("[data-editor-image-picker]")) {
    loadMarkdown(markdown).then(library => watchCatalogAttachments(form, library)).catch(report);
  }

  function report(cause) { error.textContent = cause.message; }
  async function checkFormat(field) {
    const text = field.value;
    const known = formats.get(field);
    if (known.text === text) return known.plain;
    // Use the site's Markdown renderer for unpublished text as well.
    const plain = await request(form.dataset.prefix + "/_format/" + form.dataset.page, {
      method: "POST", body: new URLSearchParams({ csrf: form.elements.csrf.value, text })
    });
    formats.set(field, { text, plain });
    return plain;
  }

  form.addEventListener("focusin", async event => {
    const field = event.target;
    if (dialog || !field.matches(fieldSelector)) return;
    const text = field.value;
    try {
      if (!(await checkFormat(field)) && document.activeElement === field && field.value === text) await open(field, true);
    } catch (cause) { report(cause); }
  });

  form.addEventListener("click", event => {
    const button = event.target.closest("[data-open-field]");
    if (button) open(button.closest(".i18n-catalog-field").querySelector(fieldSelector)).catch(report);
  });

  async function open(field, fromFocus = false) {
    if (dialog) return;
    const ticket = ++openRequest;
    const library = markdown ? await loadMarkdown(markdown) : null;
    if (ticket !== openRequest || (fromFocus && document.activeElement !== field)) return;
    try {
      const entry = field.closest("[data-key]");
      const fields = Array.from(entry.querySelectorAll(fieldSelector));
      dialog = make("dialog");
      dialog.className = "i18n-field-dialog";
      dialog.setAttribute("aria-label", "i18n/" + form.dataset.page + ".json · " + entry.dataset.key);
      document.body.append(dialog);
      dialog.addEventListener("cancel", event => { event.preventDefault(); close(); });
      function close() {
        dispose?.();
        dispose = undefined;
        dialog.close();
        dialog.remove();
        field.closest(".i18n-catalog-field").querySelector("[data-open-field]").focus({ preventScroll: true });
        dialog = undefined;
      }
      function show(target) {
        dispose?.();
        field = target;
        const input = make("textarea");
        input.rows = 8;
        input.value = field.value;
        function apply() {
          field.value = input.value;
          field.dispatchEvent(new Event("input", { bubbles: true }));
        }
        ({ dispose } = fieldForm(dialog, {
          field: { catalog: form.dataset.page, key: entry.dataset.key }, locale: field.lang,
          model: { locales: fields.map(f => f.lang), placeholders: JSON.parse(field.dataset.placeholders) },
          hintText: copy.catalog_switch_hint, rich: library, input, copy, attachmentForm: form,
          cancel: close, save: () => { apply(); close(); },
          switchLocale: next => {
            apply();
            show(fields.find(f => f.lang === next));
            dialog.querySelector(".i18n-language select").focus();
          }
        }));
      }
      error.textContent = "";
      dialog.showModal();
      show(field);
      (dialog.querySelector("textarea:not([hidden])") || dialog.querySelector("[contenteditable=true]")).focus();
    } catch (cause) {
      dispose?.();
      dispose = undefined;
      dialog?.remove();
      dialog = undefined;
      throw cause;
    }
  }
}
