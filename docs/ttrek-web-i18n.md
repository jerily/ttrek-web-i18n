# Page catalog commands and widgets

## i18n get_edit_url page

Returns the mounted edit URL when the catalog exists and the visitor may edit it. A missing catalog or insufficient permission gives an empty string. Render an edit link only for a nonempty URL. The form displays every entry and configured locale. The POST requires the original revision, a valid CSRF token and all displayed text fields.

## i18n/maker

Each entry in `i18n/<page>.json` requires a `translations` object, for example `{"key":"headline","translations":{"en":"Welcome","fr":"Bienvenue"}}`. With `i18n_locales=en,fr`, English is the default. Reordering the setting changes the default for every entry.

Collect the widget with a page key, a trusted project template name, and an optional locale.

```tcl
set plan [widget collect {i18n/maker {page home template intro.jinja locale fr-CA} intro}]
```

| Template value | Meaning |
| --- | --- |
| `widget_data.headline` | Rendered Markdown for the first available value in the requested locale, configured base language and default. An omitted locale selects the default. |
| `widget_default.headline` | Rendered translation for the first tag in `i18n_locales`, or an empty string if the entry has no text for that tag. |
| `widget_locales["fr-CA"].headline` | The explicit French Canadian translation, or an empty string. Every configured locale has a map of all entries. |

For a bilingual page, place the two fragments explicitly in the project template.

```jinja
<div>{{ widget_default.headline | safe }}</div>
{% if widget_locales["fr-CA"].headline %}
<div lang="fr-CA">{{ widget_locales["fr-CA"].headline | safe }}</div>
{% endif %}
```

A missing catalog produces an empty widget. An unknown template produces an error. Markdown rendering suppresses raw HTML and applies the mount's image policy. Catalog entries are data throughout rendering. Use the `safe` filter only for the rendered fragments. The template supplies document structure and CSS. Additional Markdown headings within an entry keep their normal heading levels.
