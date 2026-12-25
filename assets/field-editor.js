export const make = (tag, text) => {
  const el = document.createElement(tag);
  if (text !== undefined) el.textContent = text;
  return el;
};

export async function request(url, options = {}) {
  const response = await fetch(url, { credentials: "same-origin", cache: "no-store", redirect: "error", ...options });
  if (!response.ok) {
    const error = new Error((await response.text()).trim() || response.statusText);
    error.status = response.status;
    throw error;
  }
  return response.json();
}

export function loadMarkdown(bundle) {
  for (const url of bundle.css) {
    const href = new URL(url, document.baseURI).href;
    if (Array.from(document.querySelectorAll('link[rel~="stylesheet"]')).some(link => link.href === href)) continue;
    const link = make("link");
    link.rel = "stylesheet";
    link.href = url;
    document.head.append(link);
  }
  return import(bundle.module);
}

// The page editor publishes a single translation. The catalog editor applies
// changes to its bulk form. Both use the same accessible controls and editor.
export function fieldForm(panel, {
  field, locale, model, copy, input, inline = false, full = true, rich, links = [],
  hintText = copy.save_on_switch, save, cancel, switchLocale, attachmentForm
}) {
  const form = make("form");
  const header = make("div");
  header.className = "i18n-field-header";
  const title = make("div");
  title.className = "i18n-field-title";
  title.append(make("small", "i18n/" + field.catalog + ".json"), make("strong", field.key));
  header.append(title);
  const multilingual = full && model.locales.length > 1;
  if (multilingual) {
    const label = make("label", copy.language);
    label.className = "i18n-language";
    const select = make("select");
    const names = new Intl.DisplayNames(document.documentElement.lang || undefined, { type: "language" });
    for (const tag of model.locales) {
      const option = make("option", names.of(tag));
      option.value = tag;
      option.selected = tag === locale;
      select.append(option);
    }
    select.addEventListener("change", () => {
      const next = select.value;
      select.value = locale;
      if (next !== locale) switchLocale(next);
    });
    label.append(select);
    header.append(label);
  }
  const hint = make("small", multilingual ? hintText : copy.editing_locale.replace("%locale%", locale));
  if (model.displayed && model.displayed !== locale) hint.append(" · " + copy.showing_locale.replace("%locale%", model.displayed));
  hint.className = "i18n-field-hint";
  form.append(header, hint);
  input.lang = locale;
  input.setAttribute("aria-label", field.key + " · " + locale);
  if (!inline) form.append(input);
  const message = make("span");
  message.setAttribute("role", "alert");
  const actions = make("div");
  actions.className = "i18n-field-actions";
  const cancelButton = make("button", copy.cancel);
  cancelButton.type = "button";
  cancelButton.addEventListener("click", cancel);
  const saveButton = make("button", copy.save);
  saveButton.type = "submit";
  actions.append(...links, cancelButton, saveButton);
  form.append(message, actions);
  panel.replaceChildren(form);
  let dispose;
  if (rich) {
    const strings = make("span");
    strings.hidden = true;
    strings.dataset.editorCopy = "";
    Object.assign(strings.dataset, copy);
    form.prepend(strings);
    input.dataset.placeholders = JSON.stringify(model.placeholders);
    dispose = rich.setupMarkdownEditor(input, attachmentForm);
  }
  form.addEventListener("submit", event => { event.preventDefault(); save(); });
  return { form, message, dispose };
}
