# Page catalog commands and widgets

The `i18n/maker` widget accepts one of `label`, `prose` or `template` alongside `page`. A label emits escaped plain text suitable for a quoted HTML attribute. Prose emits the complete cmark-gfm HTML for one entry. A template combines multiple entries.

Include `{% include "i18n-edit.jinja" %}` in each master layout’s footer to offer **Edit this page**. On a current page, a visitor with `i18n.edit` can select ¶ beside a field to see its catalog, key, and locale. Plain text saves on blur or a second click. Formatted text opens the Markdown editor. Placement metadata is collected only for the authorized edit render.

## i18n get_edit_url page

Returns the mounted edit URL when the catalog exists and the visitor may edit it. A missing catalog or insufficient permission gives an empty string. Render an edit link only for a nonempty URL. The form displays every entry and configured locale. The POST requires the original revision, a valid CSRF token and all displayed text fields.

## i18n/maker

For every generated UI, including a single-language app, mount `ttrek-web-i18n` with `ttrek-web-user` and render all static page text through this widget. Templates ship with their owner’s catalogs. Apps override specific package translations in their own `i18n/` directory. A translation can emphasize individual words, for example `Use **bold** or *italics*.` [Mount guide](../MOUNTING.md#hosted-apps)

Each entry in `i18n/<page>.json` requires a `translations` object, for example `{"key":"headline","translations":{"en":"Welcome","fr":"Bienvenue"}}`. With `i18n_locales=en,fr`, English is the default. Reordering the setting changes the default for every entry.

Collect the widget with a page key, a trusted project template name, and an optional locale.

```tcl
set plan [widget collect {i18n/maker {page home template intro.jinja locale fr-CA} intro}]
```

| Template value | Meaning |
| --- | --- |
| `widget("headline")` | Rendered Markdown for the first available value in the requested locale, configured base language and default. An omitted locale selects the default. |
| `widget("default:headline")` | Rendered translation for the first tag in `i18n_locales`, or an empty string if the entry has no text for that tag. |
| `widget("locale:fr-CA:headline")` | The explicit French Canadian translation, or an empty string. Every configured locale has a map of all entries. |

To show both languages side by side, place the two rendered translations in the project template.

```jinja
{% include "widgets.jinja" %}
<div>{{ widget("default:headline") }}</div>
{% if widget("locale:fr-CA:headline") %}
<div lang="fr-CA">{{ widget("locale:fr-CA:headline") }}</div>
{% endif %}
```

A missing catalog produces an empty widget. An unknown template produces an error. Markdown rendering suppresses raw HTML and applies the mount's image policy. Catalog entries are data throughout rendering. The template supplies document structure and CSS. Additional Markdown headings within an entry keep their normal heading levels.
